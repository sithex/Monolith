// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "TerminalDisplay.h"
#include "Vt102Emulation.h"
#include <QHash>
#include <QUrl>

// A QMLTermWidget display without a KSession: Monolith's Rust services own the PTY.
class MonolithTerminal : public Konsole::TerminalDisplay {
    Q_OBJECT
public:
    explicit MonolithTerminal(QQuickItem *parent = nullptr);
    ~MonolithTerminal() override;
    Q_INVOKABLE void writeOutput(const QString &text);
    Q_INVOKABLE void resetTerminal();
    Q_INVOKABLE void setLook(const QString &family, double pixels, int history,
                             const QString &cursor, bool blink);
    Q_INVOKABLE void setTheme(const QColor &ink, const QColor &base, const QColor &cursor,
                              const QStringList &ansi);
    Q_INVOKABLE void setScroll(int line);
    Q_INVOKABLE QSize cellSize() { return {fontWidth(), fontHeight()}; }
    Q_INVOKABLE QString displayedLine(int row) const;
    Q_INVOKABLE QString displayedLink(int row, int column) const;
signals:
    void ptyInput(const QString &data);
    void linkActivated(const QString &uri);
    void selectionCopied();
protected:
    void keyPressEvent(QKeyEvent *event) override;
    void mousePressEvent(QMouseEvent *event) override;
    void mouseMoveEvent(QMouseEvent *event) override;
    void mouseDoubleClickEvent(QMouseEvent *event) override;
    void mouseReleaseEvent(QMouseEvent *event) override;
    QSGNode *updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *data) override;
    void releaseResources() override;
    void itemChange(ItemChange change, const ItemChangeData &value) override;
private:
    void consumeOsc();
    void setGrid();
    Konsole::Vt102Emulation emulation;
    QByteArray osc;
    QHash<quint32, QUrl> hyperlinks;
    quint32 nextHyperlink = 0;
    enum class Parser { Text, Escape, Osc, OscEscape } parser = Parser::Text;
    bool overflow = false;
    bool appSelection = false;
    QPointF pressPosition;
    int scrollback = 5000;
};
