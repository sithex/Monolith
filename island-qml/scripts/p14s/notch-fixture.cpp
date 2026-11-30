// Private compositor stand-in for PanelPill.qml: the panel owns the press and
// sends the same "pin <widget>" line to the real application panel socket.
#include <LayerShellQt/Window>
#include <QGuiApplication>
#include <QLocalSocket>
#include <QMouseEvent>
#include <QPainter>
#include <QRasterWindow>
#include <cstdio>
#include <time.h>

class Notch final : public QRasterWindow {
public:
    explicit Notch(QString socket) : path(std::move(socket)) {}

    void paintEvent(QPaintEvent *) override {
        QPainter p(this);
        p.fillRect(0, 0, width(), height(), QColor(28, 28, 32));
    }

    void mousePressEvent(QMouseEvent *event) override {
        if (event->button() != Qt::LeftButton)
            return;
        timespec stamp;
        clock_gettime(CLOCK_MONOTONIC, &stamp);
        printf("PRESS %lld\n", (long long)stamp.tv_sec * 1000000000 + stamp.tv_nsec);
        fflush(stdout);
        QLocalSocket sock;
        sock.connectToServer(path);
        if (!sock.waitForConnected(100) || sock.write("pin 42\n") != 7 ||
            (sock.bytesToWrite() && !sock.waitForBytesWritten(100)) ||
            (!sock.bytesAvailable() && !sock.waitForReadyRead(100)) ||
            !sock.readAll().contains("\"ok\":true")) {
            fputs("panel socket rejected fixture press\n", stderr);
            QCoreApplication::exit(1);
        }
    }

private:
    QString path;
};

int main(int argc, char **argv) {
    qputenv("QT_WAYLAND_SHELL_INTEGRATION", "layer-shell");
    QGuiApplication app(argc, argv);
    if (app.arguments().size() != 2)
        return 2;
    Notch win(app.arguments().at(1));
    win.resize(300, 32);
    auto *layer = LayerShellQt::Window::get(&win);
    layer->setScope(QStringLiteral("p14s-fixture-notch"));
    // The P13 recorder's green backdrop is a fullscreen toplevel. Its
    // fullscreen stack hides LayerTop, so place the fixture above it too.
    layer->setLayer(LayerShellQt::Window::LayerOverlay);
    layer->setAnchors(LayerShellQt::Window::AnchorTop);
    layer->setExclusiveZone(-1);
    layer->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
    win.show();
    return app.exec();
}
