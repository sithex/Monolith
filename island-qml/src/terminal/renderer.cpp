// SPDX-License-Identifier: GPL-3.0-or-later
#include "renderer.h"
#include "Filter.h"
#include "History.h"
#include "ScreenWindow.h"
#include "Screen.h"
#include <limits>

#include <QClipboard>
#include <QFontInfo>
#include <QGuiApplication>
#include <QKeyEvent>
#include <QMouseEvent>
#include <QStringDecoder>
#include <QUrl>
#include <QtQml/qqml.h>

using namespace Konsole;

MonolithTerminal::MonolithTerminal(QQuickItem *parent) : TerminalDisplay(parent) {
    emulation.setKeyBindings(QStringLiteral("default"));
    emulation.setHistory(HistoryTypeBuffer(scrollback));
    setScreenWindow(emulation.createWindow());
    setUsesMouse(true); // Upstream's setUsesMouse flag means local mouse selection.
    setOpacity(0); // Background only, not QQuickItem opacity.
    // The GL paint target can leave an accent-coloured diagonal in the alpha
    // texture after a live palette change. Rasterize the terminal, not the shell.
    setUseFBORendering(false);
    setMargin(0);
    setLook(QStringLiteral("DejaVu Sans Mono"), 13, scrollback, QStringLiteral("block"), true);
    filterChain()->addFilter(new UrlFilter);
    setAcceptedMouseButtons(Qt::LeftButton | Qt::MiddleButton);

    connect(this, &TerminalDisplay::keyPressedSignal, &emulation, &Emulation::sendKeyEvent);
    connect(this, &TerminalDisplay::mouseSignal, &emulation, &Emulation::sendMouseEvent);
    // A fullscreen TUI may use DECSET 1004 focus-in to restore its full frame.
    connect(this, &TerminalDisplay::termGetFocus, &emulation, &Vt102Emulation::focusGained);
    connect(this, &TerminalDisplay::termLostFocus, &emulation, &Vt102Emulation::focusLost);
    connect(&emulation, &Vt102Emulation::focusReportRequested, this, [this] {
        if (hasActiveFocus() && isVisible()) emulation.focusGained();
        else emulation.focusLost();
    });
    connect(this, &TerminalDisplay::sendStringToEmu, &emulation,
            [this](const char *text) { emulation.sendString(text); });
    connect(this, &TerminalDisplay::changedContentSizeSignal, this, &MonolithTerminal::setGrid);
    connect(&emulation, &Emulation::sendData, this,
            [this](const char *data, int length) { emit ptyInput(QString::fromUtf8(data, length)); });
    connect(&emulation, &Emulation::programUsesMouseChanged, this, [this](bool local) {
        appSelection = false;
        setUsesMouse(local);
    });
    connect(&emulation, &Emulation::programBracketedPasteModeChanged,
            this, &TerminalDisplay::setBracketedPasteMode);
}

MonolithTerminal::~MonolithTerminal() {
    setScreenWindow(nullptr); // The member emulation owns the screen window.
}

void MonolithTerminal::setGrid() {
    emulation.setImageSize(qBound(2, lines(), 200), qBound(2, columns(), 500));
}

void MonolithTerminal::resetTerminal() {
    parser = Parser::Text;
    osc.clear();
    hyperlinks.clear();
    overflow = appSelection = false;
    emulation.reset();
    emulation.clearHistory();
    auto *win = screenWindow();
    if (!win) {
        return;
    }
    win->clearSelection();
    scrollToEnd();
    setGrid();
}

void MonolithTerminal::setLook(const QString &family, double pixels, int history,
                              const QString &cursor, bool blink) {
    auto font = getVTFont();
    auto nextFont = QFont();
    nextFont.setFamilies(family.simplified().split(',', Qt::SkipEmptyParts) << QStringLiteral("DejaVu Sans Mono"));
    nextFont.setStyleHint(QFont::Monospace);
    nextFont.setPixelSize(qMax(1, qRound(pixels)));
    if (font.families() != nextFont.families() || font.pixelSize() != nextFont.pixelSize())
        setVTFont(nextFont);
    if (history != scrollback) {
        scrollback = history;
        emulation.setHistory(HistoryTypeBuffer(scrollback));
    }
    setKeyboardCursorShape(cursor == QStringLiteral("bar") ? Emulation::KeyboardCursorShape::IBeamCursor
                           : cursor == QStringLiteral("underline") ? Emulation::KeyboardCursorShape::UnderlineCursor
                           : Emulation::KeyboardCursorShape::BlockCursor);
    setBlinkingCursor(blink);
}

void MonolithTerminal::setTheme(const QColor &ink, const QColor &base, const QColor &cursor,
                                const QStringList &ansi) {
    ColorEntry table[TABLE_COLORS];
    std::copy_n(base_color_table, TABLE_COLORS, table);
    table[0].color = table[10].color = ink;
    // Opacity affects the default fill, not the RGB reported to OSC 11 or
    // drawn as foreground when the terminal application uses reverse video.
    table[1].color = table[11].color = base;
    for (int i = 0; i < 16 && ansi.size() == 16; ++i) {
        const QColor entry(ansi[i]);
        if (entry.isValid()) table[(i < 8 ? 2 : 4) + i].color = entry;
    }
    setColorTable(table);
    setKeyboardCursorColor(false, cursor);
    QQuickPaintedItem::update();
}

void MonolithTerminal::setScroll(int line) {
    auto *win = screenWindow();
    if (!win) {
        return;
    }
    win->scrollTo(line);
    win->setTrackOutput(win->atEndOfOutput());
    updateImage();
}

QString MonolithTerminal::displayedLine(int row) const {
    QString line;
    for (int column = 0; const auto *cell = displayedCell(row, column); ++column) {
        const char32_t code = cell->character;
        if (code) line += QString::fromUcs4(&code, 1);
    }
    return line;
}

QString MonolithTerminal::displayedLink(int row, int column) const {
    const auto *cell = displayedCell(row, column);
    return cell && cell->hyperlink ? hyperlinks.value(cell->hyperlink).toString() : QString();
}

void MonolithTerminal::writeOutput(const QString &text) {
    // This filter is incremental: a packet boundary can bisect any OSC, including its ST.
    // Only forward unrelated OSC to Konsole, converting ST to the upstream BEL terminator.
    QByteArray output;
    const auto input = text.toUtf8();
    output.reserve(input.size());
    for (const char c : input) {
        switch (parser) {
        case Parser::Text:
            if (c == '\x1b') parser = Parser::Escape;
            else output += c;
            break;
        case Parser::Escape:
            if (c == ']') {
                parser = Parser::Osc;
                osc.clear();
                overflow = false;
            } else {
                output += '\x1b';
                if (c != '\x1b') {
                    output += c;
                    parser = Parser::Text;
                }
            }
            break;
        case Parser::Osc:
        case Parser::OscEscape:
            if (c == '\a' || (parser == Parser::OscEscape && c == '\\')) {
                if (!output.isEmpty()) {
                    emulation.receiveData(output.constData(), output.size());
                    output.clear();
                }
                if (!overflow) consumeOsc();
                parser = Parser::Text;
            } else if (c == '\x1b') {
                parser = Parser::OscEscape;
            } else if (c == '\x18' || c == '\x1a') { // CAN and SUB cancel the string.
                parser = Parser::Text;
            } else {
                if (osc.size() < 1024 * 1024) osc += c;
                else overflow = true;
                parser = Parser::Osc;
            }
            break;
        }
    }
    if (!output.isEmpty()) emulation.receiveData(output.constData(), output.size());
}

static bool isWebLink(const QUrl &url) {
    return url.isValid() && !url.host().isEmpty() &&
           (url.scheme() == QStringLiteral("http") || url.scheme() == QStringLiteral("https"));
}

void MonolithTerminal::consumeOsc() {
    const auto separator = osc.indexOf(';');
    const auto code = osc.left(separator);
    const auto payload = separator == -1 ? QByteArray() : osc.mid(separator + 1);
    if (code == "10" || code == "11" || code == "110" || code == "111") {
        if (payload == "?" && (code == "10" || code == "11")) {
            const auto color = colorTable()[code == "10" ? 0 : 1].color;
            emit ptyInput(QStringLiteral("\x1b]%1;rgb:%2/%3/%4\x1b\\")
                .arg(QString::fromLatin1(code)).arg(color.red() * 257, 4, 16, QLatin1Char('0'))
                .arg(color.green() * 257, 4, 16, QLatin1Char('0'))
                .arg(color.blue() * 257, 4, 16, QLatin1Char('0')));
        }
        return;
    }
    if (code == "8") {
        const auto endParams = payload.indexOf(';');
        quint32 id = 0;
        if (endParams >= 0 && payload.size() <= 4096) {
            const auto url = QUrl::fromEncoded(payload.mid(endParams + 1), QUrl::StrictMode);
            if (isWebLink(url) && nextHyperlink < std::numeric_limits<quint32>::max()) {
                id = ++nextHyperlink;
                // Old cells must never acquire the URL of a newer link.
                if (id > 4096) hyperlinks.remove(id - 4096);
                hyperlinks.insert(id, url);
            }
        }
        if (auto *win = screenWindow()) {
            if (auto *scr = win->screen()) {
                scr->setHyperlink(id);
            }
        }
        return;
    }
    if (code == "52") {
        // Cap clipboard writes at 128 KiB decoded; oversized payloads are dropped before decoding.
        constexpr qsizetype maxOsc52Bytes = 128 * 1024;
        const auto data = payload.indexOf(';');
        const auto encoded = data >= 0 ? payload.mid(data + 1) : QByteArray();
        if (data >= 0 && encoded.size() <= (maxOsc52Bytes / 3 + 1) * 4) {
            auto decoded = QByteArray::fromBase64Encoding(encoded, QByteArray::AbortOnBase64DecodingErrors);
            if (decoded && !decoded.decoded.isEmpty() && decoded.decoded.size() <= maxOsc52Bytes) {
                QStringDecoder utf8(QStringDecoder::Utf8, QStringDecoder::Flag::Stateless);
                const QString value = utf8(decoded.decoded);
                if (!utf8.hasError()) {
                    if (auto *cb = QGuiApplication::clipboard()) {
                        cb->setText(value);
                    }
                }
            }
        }
        return; // Includes read requests: never disclose the clipboard to the PTY.
    }
    const auto sequence = "\x1b]" + osc + '\a';
    emulation.receiveData(sequence.constData(), sequence.size());
}

void MonolithTerminal::keyPressEvent(QKeyEvent *event) {
    const auto modifiers = event->modifiers() & (Qt::ControlModifier | Qt::ShiftModifier | Qt::AltModifier | Qt::MetaModifier);
    if (event->key() == Qt::Key_C && modifiers == Qt::ControlModifier) {
        if (!event->isAutoRepeat()) {
            auto *win = screenWindow();
            if (!win) {
                appSelection = false;
                event->accept();
                return;
            }
            if (!win->selectedText(true).isEmpty()) {
                copyClipboard();
                emit selectionCopied();
            } else if (appSelection) {
                emit ptyInput(QString(QChar(3)));
            }
            appSelection = false;
        }
    } else if (event->key() == Qt::Key_C && modifiers == (Qt::ControlModifier | Qt::ShiftModifier)) {
        if (!event->isAutoRepeat()) emit ptyInput(QString(QChar(3)));
        appSelection = false;
    } else if (event->key() == Qt::Key_V && modifiers == Qt::ControlModifier) {
        if (!event->isAutoRepeat()) pasteClipboard();
        appSelection = false;
    } else {
        if (event->key() != Qt::Key_Control && event->key() != Qt::Key_Shift &&
            event->key() != Qt::Key_Alt && event->key() != Qt::Key_Meta) appSelection = false;
        TerminalDisplay::keyPressEvent(event);
    }
    event->accept();
}

void MonolithTerminal::mousePressEvent(QMouseEvent *event) {
    forceActiveFocus(Qt::MouseFocusReason);
    if (event->button() == Qt::LeftButton) {
        pressPosition = event->position();
        appSelection = false;
    }
    TerminalDisplay::mousePressEvent(event);
}

void MonolithTerminal::mouseMoveEvent(QMouseEvent *event) {
    if (!usesMouse() && (event->buttons() & Qt::LeftButton) && !(event->modifiers() & Qt::ShiftModifier) &&
        (event->position() - pressPosition).manhattanLength() >= 4) appSelection = true;
    TerminalDisplay::mouseMoveEvent(event);
}

void MonolithTerminal::mouseDoubleClickEvent(QMouseEvent *event) {
    if (!usesMouse() && !(event->modifiers() & Qt::ShiftModifier) && event->button() == Qt::LeftButton)
        appSelection = true;
    TerminalDisplay::mouseDoubleClickEvent(event);
}

void MonolithTerminal::mouseReleaseEvent(QMouseEvent *event) {
    if (usesMouse() && event->button() == Qt::LeftButton &&
        (event->position() - pressPosition).manhattanLength() < 4) {
        int row, column;
        const auto cell = event->position() - QPointF(fontWidth() / 2, 0);
        getCharacterPosition(cell, row, column);
        // Resolve the link in the snapshot being displayed. Input/selection can
        // invalidate the ScreenWindow buffer before the next display update.
        const auto *displayed = displayedCell(row, column);
        if (displayed && displayed->hyperlink) {
            const auto url = hyperlinks.value(displayed->hyperlink);
            if (isWebLink(url)) emit linkActivated(url.toString());
        } else {
            // Refresh after the latest output/scroll; the vendored display otherwise
            // refreshes hotspots only on resize and hover updates.
            processFilters();
            if (auto *link = dynamic_cast<UrlFilter::HotSpot *>(filterChain()->hotSpotAt(row, column))) {
                const QString captured = link->capturedTexts().value(0);
                if (!captured.isEmpty()) {
                    const QUrl url(captured);
                    if (isWebLink(url)) emit linkActivated(url.toString());
                }
            }
        }
    }
    TerminalDisplay::mouseReleaseEvent(event);
}

extern "C" void monolith_register_terminal() {
    qmlRegisterType<MonolithTerminal>("Monolith.Terminal", 1, 0, "TerminalDisplay");
}
