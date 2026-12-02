#include "qt_app.h"

#include <KWindowEffects>
#include <LayerShellQt/Window>

#include <QAction>
#include <QApplication>
#include <QByteArray>
#include <QClipboard>
#include <QCoreApplication>
#include <QEvent>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QIcon>
#include <QImage>
#include <QMenu>
#include <QMouseEvent>
#include <QObject>
#include <QPixmap>
#include <QPixmapCache>
#include <QPointer>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickWindow>
#include <QRegion>
#include <QScreen>
#include <QString>
#include <QSystemTrayIcon>
#include <QThread>
#include <QTimer>

#include <atomic>
#include <chrono>
#include <malloc.h>
#include <memory>
#include <mutex>
#include <utility>
#include <vector>

namespace monolith {
void on_tray_action(rust::Str id);
void on_window_pointer_left();
} // namespace monolith

namespace {

int g_argc = 1;
char g_prog_name[] = "hermes-island";
char *g_argv[] = {g_prog_name, nullptr};
std::unique_ptr<QApplication> g_app;

QPointer<QQuickWindow> g_window;
QRegion g_last_input_region;
QRegion g_last_blur_region;
bool g_last_transparent_input = true;
bool g_mask_initialized = false;
int32_t g_focus_mode = 0;
uint64_t g_focus_generation = 0;

std::unique_ptr<QSystemTrayIcon> g_tray;
std::unique_ptr<QMenu> g_tray_menu;
QPointer<QAction> g_tray_dnd;
QPointer<QAction> g_tray_game_mode;
QPointer<QAction> g_tray_autostart;

QRegion build_region(rust::Slice<const int32_t> flat_rects) {
    QRegion region;
    const size_t count = flat_rects.size() / 4;
    if (count == 0) {
        return region;
    }
    QVector<QRect> rects;
    rects.reserve(static_cast<int>(count));
    for (size_t i = 0; i < count; ++i) {
        const size_t base = i * 4;
        rects.append(QRect(flat_rects[base], flat_rects[base + 1], flat_rects[base + 2],
                           flat_rects[base + 3]));
    }
    region.setRects(rects.constData(), rects.size());
    return region;
}

void apply_regions_to_window(QQuickWindow *win, bool input = true, bool blur = true) {
    if (!win) {
        return;
    }
    if (input) {
        win->setFlag(Qt::WindowTransparentForInput, g_last_transparent_input);
        win->setMask(g_last_input_region);
    }
    if (!blur) {
        return;
    }
    if (g_last_blur_region.isEmpty()) {
        KWindowEffects::enableBlurBehind(win, false);
    } else {
        KWindowEffects::enableBlurBehind(win, true, g_last_blur_region);
    }
}

class WindowObserver final : public QObject {
public:
    explicit WindowObserver(QQuickWindow *win) : QObject(win), m_win(win) {
        m_remap.setInterval(30);
        connect(&m_remap, &QTimer::timeout, this, [this] {
            const auto now = Clock::now();
            using namespace std::chrono_literals;
            if (now - m_release < 1500ms &&
                (now - m_release < 150ms || now - m_lastPaint < 120ms))
                return;
            m_remap.stop();
            if (!m_win || !m_still || g_focus_mode != 0)
                return; // Keep the debt through a hover preview.
            m_pending = false;
            m_win->hide();
            m_win->show();
            if (g_mask_initialized)
                apply_regions_to_window(m_win);
            m_win->update();
        });
    }

    void cancelRemap() {
        m_pending = false;
        m_remap.stop();
    }

    void oweRemap() {
        m_pending = true;
        if (!m_remap.isActive() && m_still) {
            m_release = m_lastPaint = Clock::now();
            m_remap.start();
        }
    }

    void noteStill(bool still) {
        m_still = still;
        if (still && m_pending && !m_remap.isActive())
            oweRemap();
    }

    bool eventFilter(QObject *watched, QEvent *event) override {
        if (watched == m_win) {
            if (event->type() == QEvent::MouseButtonPress) {
                if (m_record_presses.load(std::memory_order_acquire)) {
                    auto *me = static_cast<QMouseEvent *>(event);
                    const QPointF pt = me->position();
                    std::lock_guard<std::mutex> lock(m_mutex);
                    m_presses.push_back(
                        {static_cast<int32_t>(pt.x()), static_cast<int32_t>(pt.y())});
                }
            } else if (event->type() == QEvent::Expose) {
                if (m_win && m_win->isExposed() && g_mask_initialized) {
                    apply_regions_to_window(m_win);
                }
            } else if (event->type() == QEvent::Leave) {
                monolith::on_window_pointer_left();
            }
        }
        return QObject::eventFilter(watched, event);
    }

    void recordFrame() {
        m_lastPaint = Clock::now();
        if (!m_record_frames.load(std::memory_order_acquire)) {
            return;
        }
        const auto now = m_lastPaint.time_since_epoch();
        const int64_t ns = std::chrono::duration_cast<std::chrono::nanoseconds>(now).count();
        std::lock_guard<std::mutex> lock(m_mutex);
        m_frames_ns.push_back(ns);
    }

    std::vector<int64_t> frames() const {
        std::lock_guard<std::mutex> lock(m_mutex);
        return m_frames_ns;
    }

    void clearFrames() {
        std::lock_guard<std::mutex> lock(m_mutex);
        m_frames_ns.clear();
        m_record_frames.store(true, std::memory_order_release);
    }

    std::vector<std::pair<int32_t, int32_t>> presses() const {
        std::lock_guard<std::mutex> lock(m_mutex);
        return m_presses;
    }

    void clearPresses() {
        std::lock_guard<std::mutex> lock(m_mutex);
        m_presses.clear();
        m_record_presses.store(true, std::memory_order_release);
    }

private:
    using Clock = std::chrono::steady_clock;
    Clock::time_point m_release{}, m_lastPaint{};
    QTimer m_remap;
    bool m_still = true, m_pending = false;
    QPointer<QQuickWindow> m_win;
    mutable std::mutex m_mutex;
    std::atomic<bool> m_record_frames{false};
    std::atomic<bool> m_record_presses{false};
    std::vector<int64_t> m_frames_ns;
    std::vector<std::pair<int32_t, int32_t>> m_presses;
};

QPointer<WindowObserver> g_observer;

QScreen *screen_at_point(int32_t x, int32_t y) {
    const auto screens = QGuiApplication::screens();
    for (QScreen *s : screens) {
        if (s && s->geometry().contains(x, y)) {
            return s;
        }
    }
    return QGuiApplication::primaryScreen();
}

} // namespace

namespace monolith {

bool create_qapplication() {
    if (QCoreApplication::instance() != nullptr) {
        return true;
    }
    g_app = std::make_unique<QApplication>(g_argc, g_argv);
    if (!g_app) {
        return false;
    }
    QApplication::setApplicationName(QStringLiteral("hermes-island"));
    QApplication::setDesktopFileName(QStringLiteral("hermes-island"));
    QGuiApplication::setQuitOnLastWindowClosed(false);
    QPixmapCache::setCacheLimit(1024);
    return true;
}

int32_t exec_qapplication() {
    return QApplication::exec();
}

void exit_qapplication(int32_t code) {
    QCoreApplication::exit(code);
}

void destroy_qapplication() {
    destroy_system_tray();
    g_observer.clear();
    g_window.clear();
    g_app.reset();
}

bool register_font_bytes(rust::Slice<const uint8_t> data) {
    if (data.empty()) {
        return false;
    }
    const QByteArray bytes = QByteArray::fromRawData(
        reinterpret_cast<const char *>(data.data()), static_cast<qsizetype>(data.size()));
    return QFontDatabase::addApplicationFontFromData(bytes) >= 0;
}

bool set_clipboard_text(rust::Str text) {
    auto *cb = QApplication::clipboard();
    if (!cb) {
        return false;
    }
    cb->setText(QString::fromUtf8(text.data(), static_cast<qsizetype>(text.size())));
    return true;
}

bool is_gui_thread() {
    auto *app = QCoreApplication::instance();
    return app != nullptr && QThread::currentThread() == app->thread();
}

rust::String current_thread_id_str() {
    const QString s = QString::number(reinterpret_cast<quintptr>(QThread::currentThreadId()), 16);
    const QByteArray utf8 = s.toUtf8();
    return rust::String(utf8.constData(), static_cast<size_t>(utf8.size()));
}

bool attach_root_window(QQmlApplicationEngine &engine) {
    const auto objs = engine.rootObjects();
    for (QObject *obj : objs) {
        if (auto *win = qobject_cast<QQuickWindow *>(obj)) {
            g_window = win;
            g_observer = new WindowObserver(win);
            win->installEventFilter(g_observer);
            QObject::connect(win, &QQuickWindow::frameSwapped, g_observer, []() {
                if (g_observer) {
                    g_observer->recordFrame();
                }
            });

            if (auto *ls = LayerShellQt::Window::get(win)) {
                ls->setScope(QStringLiteral("hermes-island"));
                ls->setLayer(LayerShellQt::Window::LayerOverlay);
                ls->setAnchors(LayerShellQt::Window::AnchorTop);
                ls->setExclusiveZone(-1);
                ls->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
                ls->setActivateOnShow(false);
            }
            return true;
        }
    }
    return false;
}

rust::String primary_screen_geometry(int32_t x, int32_t y) {
    QScreen *s = (x == 0 && y == 0) ? QGuiApplication::primaryScreen() : screen_at_point(x, y);
    if (!s) {
        s = QGuiApplication::primaryScreen();
    }
    QRect g(0, 0, 1280, 800);
    qreal dpr = 1.0;
    if (s) {
        g = s->geometry();
        dpr = s->devicePixelRatio();
    }
    const QString json = QStringLiteral("{\"x\":%1,\"y\":%2,\"width\":%3,\"height\":%4,\"dpr\":%5}")
                             .arg(g.x())
                             .arg(g.y())
                             .arg(g.width())
                             .arg(g.height())
                             .arg(dpr, 0, 'f', 4);
    const QByteArray utf8 = json.toUtf8();
    return rust::String(utf8.constData(), static_cast<size_t>(utf8.size()));
}

bool multiple_screens() {
    return QGuiApplication::screens().size() > 1;
}

void show_root_window() {
    if (g_window && !g_window->isVisible())
        g_window->show();
}

void configure_window_placement(int32_t x, int32_t y, int32_t w, int32_t h, bool centered_top,
                                rust::Str output) {
    if (!g_window) {
        return;
    }
    g_window->resize(w, h);
    if (auto *ls = LayerShellQt::Window::get(g_window)) {
        const QString name = QString::fromUtf8(output.data(), output.size());
        QScreen *s = nullptr;
        for (auto *screen : QGuiApplication::screens()) {
            if (!name.isEmpty() && screen->name() == name) {
                s = screen;
                break;
            }
        }
        if (!s)
            s = screen_at_point(x + 1, y + 1);
        if (s && ls->screen() != s) {
            // The output argument belongs to the layer-surface role, not its margins.
            // Drop the role before switching outputs; the caller shows after shell sync.
            g_window->hide();
            g_window->setScreen(s);
            ls->setScreen(s);
        }
        ls->setDesiredSize(QSize(w, h));
        if (centered_top) {
            ls->setAnchors(LayerShellQt::Window::AnchorTop);
            ls->setMargins(QMargins(0, 0, 0, 0));
        } else {
            const QRect area = s ? s->geometry() : QRect(0, 0, 1280, 800);
            ls->setAnchors(LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop) |
                           LayerShellQt::Window::AnchorLeft);
            ls->setMargins(QMargins(x - area.x(), y - area.y(), 0, 0));
        }
    }
    g_window->update();
}

void apply_mask_and_blur(rust::Slice<const int32_t> input_flat,
                         rust::Slice<const int32_t> blur_flat) {
    if (!g_window) {
        return;
    }
    const QRegion next_input = build_region(input_flat);
    const QRegion next_blur = build_region(blur_flat);
    const bool next_transparent = next_input.isEmpty();

    const bool input_changed = !g_mask_initialized || next_input != g_last_input_region;
    const bool blur_changed = !g_mask_initialized || next_blur != g_last_blur_region;

    g_last_input_region = next_input;
    g_last_blur_region = next_blur;
    g_last_transparent_input = next_transparent;
    g_mask_initialized = true;

    // Expose/remap can recreate a native surface even with the same regions;
    // those lifecycle paths still reapply both. Geometry updates don't.
    apply_regions_to_window(g_window, input_changed, blur_changed);
    if (input_changed || blur_changed) {
        // Wayland double-buffers wl_surface.set_input_region until the next surface commit.
        g_window->update();
    }
}

void note_shell_still(bool still) {
    if (g_observer)
        g_observer->noteStill(still);
}

void set_focus_mode(int32_t mode) {
    if (!g_window) {
        return;
    }
    const uint64_t gen = ++g_focus_generation;
    auto *ls = LayerShellQt::Window::get(g_window);
    if (mode == 1) {
        g_focus_mode = 1;
        if (g_observer)
            g_observer->cancelRemap();
        if (ls) {
            // Commit a None frame before OnDemand so KWin honours explicit user activation.
            ls->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
            ls->setActivateOnShow(true);
        }
        g_window->update();
        QTimer::singleShot(16, g_window, [gen]() {
            if (!g_window || g_focus_generation != gen || g_focus_mode != 1) {
                return;
            }
            if (auto *ls_inner = LayerShellQt::Window::get(g_window)) {
                ls_inner->setKeyboardInteractivity(
                    LayerShellQt::Window::KeyboardInteractivityOnDemand);
            }
            g_window->requestActivate();
            g_window->update();
        });
    } else {
        const bool was_active = g_focus_mode == 1 || g_window->isActive();
        g_focus_mode = 0;
        if (ls) {
            ls->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
            ls->setActivateOnShow(false);
        }
        g_window->update();
        if (was_active) {
            // Never destroy the painted surface in the middle of its withdrawal.
            if (g_observer)
                g_observer->oweRemap();
        }
    }
}

void create_system_tray(rust::Slice<const uint8_t> icon_png, bool autostart_on) {
    if (g_tray || !QCoreApplication::instance()) {
        return;
    }
    QPixmap pix;
    pix.loadFromData(icon_png.data(), static_cast<uint>(icon_png.size()), "PNG");
    QIcon icon(pix);

    g_tray_menu = std::make_unique<QMenu>();
    auto add_item = [&](const QString &label, const char *id, bool checkable, bool checked) {
        QAction *act = g_tray_menu->addAction(label);
        act->setCheckable(checkable);
        if (checkable) {
            act->setChecked(checked);
        }
        const QByteArray id_bytes(id);
        QObject::connect(act, &QAction::triggered, g_tray_menu.get(), [id_bytes]() {
            on_tray_action(rust::Str(id_bytes.constData(), static_cast<size_t>(id_bytes.size())));
        });
        return act;
    };

    add_item(QStringLiteral("Show/Hide island"), "toggle", false, false);
    g_tray_dnd = add_item(QStringLiteral("Do Not Disturb"), "dnd", true, false);
    g_tray_game_mode = add_item(QStringLiteral("Game mode"), "game-mode", true, false);
    g_tray_menu->addSeparator();
    add_item(QStringLiteral("Restart Monolith"), "restart-app", false, false);
    add_item(QStringLiteral("Restart terminal"), "restart", false, false);
    add_item(QStringLiteral("Restart Plasma panel"), "restart-plasma", false, false);
    g_tray_menu->addSeparator();
    add_item(QStringLiteral("Open Monolith folder"), "open-folder", false, false);
    add_item(QStringLiteral("Open data folder"), "open-data", false, false);
    add_item(QStringLiteral("View log"), "view-log", false, false);
    g_tray_menu->addSeparator();
    g_tray_autostart = add_item(QStringLiteral("Start at login"), "autostart", true, autostart_on);
    add_item(QStringLiteral("Quit"), "quit", false, false);

    g_tray = std::make_unique<QSystemTrayIcon>(icon);
    g_tray->setContextMenu(g_tray_menu.get());
    g_tray->setToolTip(QStringLiteral("Monolith — 0 unread"));
    g_tray->show();
}

void update_system_tray(bool dnd, bool game_mode, bool autostart_on, rust::Str tooltip) {
    if (g_tray_dnd) {
        g_tray_dnd->setChecked(dnd);
    }
    if (g_tray_game_mode) {
        g_tray_game_mode->setChecked(game_mode);
    }
    if (g_tray_autostart) {
        g_tray_autostart->setChecked(autostart_on);
    }
    if (g_tray) {
        g_tray->setToolTip(
            QString::fromUtf8(tooltip.data(), static_cast<qsizetype>(tooltip.size())));
    }
}

void destroy_system_tray() {
    if (g_tray) {
        g_tray->hide();
        g_tray.reset();
    }
    g_tray_dnd.clear();
    g_tray_game_mode.clear();
    g_tray_autostart.clear();
    g_tray_menu.reset();
}

rust::String read_window_debug_info(int32_t corner_x, int32_t corner_y, int32_t center_x,
                                    int32_t center_y) {
    if (!g_window) {
        return rust::String("{\"error\":\"no-window\"}");
    }
    const QRegion mask = g_window->mask();
    const QRect br = mask.boundingRect();
    const bool actual_transparent = g_window->flags().testFlag(Qt::WindowTransparentForInput);
    const bool corner_in = !actual_transparent && mask.contains(QPoint(corner_x, corner_y));
    const bool center_in = !actual_transparent && mask.contains(QPoint(center_x, center_y));
    const bool blur_avail = KWindowEffects::isEffectAvailable(KWindowEffects::BlurBehind);
    int kbd_mode = -1;
    int layer = -1;
    int anchors = -1;
    int exclusion = -1;
    if (auto *ls = LayerShellQt::Window::get(g_window)) {
        kbd_mode = static_cast<int>(ls->keyboardInteractivity());
        layer = static_cast<int>(ls->layer());
        anchors = static_cast<int>(ls->anchors());
        exclusion = ls->exclusionZone();
    }
    QStringList blur_list;
    for (const QRect &r : g_last_blur_region)
        blur_list << QStringLiteral("[%1,%2,%3,%4]").arg(r.x()).arg(r.y()).arg(r.width()).arg(r.height());
    const QString blur_rects = blur_list.join(QLatin1Char(','));
    const QString out = QStringLiteral(
        "{\"visible\":%1,\"active\":%2,\"transparentForInput\":%3,\"maskEmpty\":%4,"
        "\"maskRectCount\":%5,\"maskBbox\":[%6,%7,%8,%9],\"cornerIn\":%10,\"centerIn\":%11,"
        "\"blurRectCount\":%12,\"blurAvailable\":%13,\"kbdMode\":%14,\"layer\":%15,"
        "\"anchors\":%16,\"exclusion\":%17,\"width\":%18,\"height\":%19,\"blurRects\":[%20]}")
                            .arg(g_window->isVisible() ? QStringLiteral("true")
                                                       : QStringLiteral("false"))
                            .arg(g_window->isActive() ? QStringLiteral("true")
                                                      : QStringLiteral("false"))
                            .arg(actual_transparent ? QStringLiteral("true")
                                                    : QStringLiteral("false"))
                            .arg(mask.isEmpty() ? QStringLiteral("true") : QStringLiteral("false"))
                            .arg(mask.rectCount())
                            .arg(br.x())
                            .arg(br.y())
                            .arg(br.width())
                            .arg(br.height())
                            .arg(corner_in ? QStringLiteral("true") : QStringLiteral("false"))
                            .arg(center_in ? QStringLiteral("true") : QStringLiteral("false"))
                            .arg(g_last_blur_region.rectCount())
                            .arg(blur_avail ? QStringLiteral("true") : QStringLiteral("false"))
                            .arg(kbd_mode)
                            .arg(layer)
                            .arg(anchors)
                            .arg(exclusion)
                            .arg(g_window->width())
                            .arg(g_window->height())
                            .arg(blur_rects);
    const QByteArray utf8 = out.toUtf8();
    return rust::String(utf8.constData(), static_cast<size_t>(utf8.size()));
}

bool grab_window_png(rust::Str path) {
    if (!g_window) {
        return false;
    }
    const QString qpath = QString::fromUtf8(path.data(), static_cast<qsizetype>(path.size()));
    QImage img = g_window->grabWindow();
    if (img.isNull()) {
        return false;
    }
    return img.save(qpath, "PNG");
}

rust::Vec<int64_t> get_frame_timestamps_ns() {
    rust::Vec<int64_t> out;
    if (!g_observer) {
        return out;
    }
    const auto frames = g_observer->frames();
    out.reserve(frames.size());
    for (int64_t ts : frames) {
        out.push_back(ts);
    }
    return out;
}

void clear_frame_timestamps() {
    if (g_observer) {
        g_observer->clearFrames();
    }
}

rust::String get_press_positions() {
    if (!g_observer) {
        return rust::String("[]");
    }
    const auto presses = g_observer->presses();
    QStringList parts;
    for (const auto &p : presses) {
        parts << QStringLiteral("[%1,%2]").arg(p.first).arg(p.second);
    }
    const QString json = QStringLiteral("[%1]").arg(parts.join(QLatin1Char(',')));
    const QByteArray utf8 = json.toUtf8();
    return rust::String(utf8.constData(), static_cast<size_t>(utf8.size()));
}

void clear_press_positions() {
    if (g_observer) {
        g_observer->clearPresses();
    }
}

void release_memory_caches() {
    QPixmapCache::clear();
    if (g_window) {
        if (QQmlContext *ctx = QQmlEngine::contextForObject(g_window)) {
            if (QQmlEngine *engine = ctx->engine()) {
                engine->collectGarbage();
                engine->clearComponentCache();
                engine->collectGarbage();
            }
        }
        g_window->releaseResources();
    }
    malloc_trim(0);
    QTimer::singleShot(250, []() { malloc_trim(0); });
}

} // namespace monolith
