pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import com.monolith.island 1.0
import Monolith.Terminal 1.0 as NativeTerminal
import "../ThemeCache.js" as ThemeCache

Item {
    id: root
    objectName: "terminalView"
    // Retained across pager releases and reparented by IslandSurface (P12-T).
    anchors.fill: parent
    property int attachRequest: 0
    property int restartRequest: 0
    property int settingsRequest: 0
    property bool settingsKnown: false
    property int resizeRequest: 0
    property int inputRequest: 0
    property int pid: 0
    property int snapshots: 0
    property int resizes: 0
    // Last grid the PTY was told about; unchanged grids are not re-sent (TerminalView.tsx:98-111).
    property size sentGrid: Qt.size(0, 0)
    property bool running: false
    property bool attached: false
    property double startedAt: 0
    property int quickExits: 0
    property string notice: ""
    property var look: ({})
    property var pendingInput: []
    property size settledSize: Qt.size(800, 550)
    readonly property bool readyGeometry: visible && !Shell.animating && width > 40 && height > 40
    readonly property var ansi: {
        const entry = ThemeCache.schemes(Theme).find(s => s.id === Theme.scheme_id);
        return entry?.ansi16 ?? [];
    }

    function applyLook() {
        display.setLook(look.terminalFontFamily ?? "", look.terminalFontSize ?? 13,
                        look.terminalScrollback ?? 5000, look.terminalCursorStyle ?? "block",
                        look.terminalCursorBlink ?? true);
    }
    readonly property bool lightGlass: Theme.is_light && Theme.translucent
    readonly property color terminalInk: lightGlass ? Qt.darker(Theme.text, 1.5) : Qt.color(Theme.text)
    readonly property color terminalBase: Qt.color(Theme.background)
    readonly property color terminalCursor: Qt.color(Theme.accent)
    function applyTheme() {
        display.setTheme(terminalInk, terminalBase, terminalCursor, ansi);
    }
    function settle() {
        if (readyGeometry) {
            settledSize = Qt.size(width, height);
            if (!settingsKnown && settingsRequest === 0)
                settingsRequest = Backend.invoke("settings_get", "{}");
            if (!attached && attachRequest === 0 && notice === "")
                attachRequest = Backend.invoke("terminal_attach", "{}");
            if (running)
                resizeDebounce.restart();
        }
    }
    function pumpInput() {
        if (!running || inputRequest !== 0 || pendingInput.length === 0)
            return;
        inputRequest = Backend.invoke("terminal_input", JSON.stringify({data: pendingInput.shift()}));
    }
    function send(data) {
        if (!running)
            return;
        // Serialize key/paste writes across the asynchronous invoke bridge. Chunk on code point
        // boundaries, below the backend's UTF-8 byte limit even for four-byte characters.
        const points = Array.from(data);
        for (let i = 0; i < points.length; i += 4096)
            pendingInput.push(points.slice(i, i + 4096).join(""));
        pumpInput();
    }
    function exited() {
        running = false;
        pid = 0;
        pendingInput = [];
        if (respawn.running || restartRequest !== 0)
            return;
        quickExits = Date.now() - startedAt < 10000 ? quickExits + 1 : 0;
        if (quickExits >= 3) {
            notice = "Hermes keeps exiting right after starting, so it was not restarted again. Reopen Monolith to retry.";
        } else {
            notice = "Starting a new Hermes chat…";
            respawn.start();
        }
    }
    function focusTerminalIfVisible() {
        if (visible)
            display.forceActiveFocus(Qt.OtherFocusReason);
    }
    onReadyGeometryChanged: {
        settle();
        if (readyGeometry)
            Qt.callLater(root.focusTerminalIfVisible);
    }
    onWidthChanged: settle()
    onHeightChanged: settle()
    onVisibleChanged: {
        if (visible) {
            display.forceActiveFocus(Qt.OtherFocusReason);
        } else if (display.activeFocus) {
            // A hidden terminal must not consume Escape or other shell navigation.
            display.focus = false;
            if (Shell.mode === "large")
                parent.forceActiveFocus(Qt.OtherFocusReason);
        }
    }
    onAnsiChanged: applyTheme()
    onTerminalInkChanged: applyTheme()
    onTerminalBaseChanged: applyTheme()
    onTerminalCursorChanged: applyTheme()
    Component.onCompleted: {
        applyLook();
        applyTheme();
        if (visible)
            display.forceActiveFocus(Qt.OtherFocusReason);
        settle();
    }

    Connections {
        target: Backend
        function onEvent(name, payload) {
            if (name === "settings-changed") {
                let parsed;
                try { parsed = JSON.parse(payload); } catch (e) { return; }
                root.settingsRequest = 0; // A late initial read must not undo a newer event.
                root.settingsKnown = true;
                root.look = parsed;
                root.applyLook();
            } else if (name === "terminal-event") {
                let event;
                try { event = JSON.parse(payload); } catch (e) { return; }
                if (event.type === "snapshot") {
                    root.attached = true;
                    root.snapshots++;
                    root.sentGrid = Qt.size(0, 0);
                    display.resetTerminal();
                    root.pid = event.pid ?? 0;
                    root.running = event.running;
                    root.startedAt = Date.now();
                    root.notice = "";
                    display.writeOutput(event.data);
                    Backend.invoke("terminal_ack", JSON.stringify({seq: event.seq}));
                    if (root.running)
                        resizeDebounce.restart();
                    else
                        root.exited();
                } else if (event.type === "data" && root.attached) {
                    display.writeOutput(event.data);
                    Backend.invoke("terminal_ack", JSON.stringify({seq: event.seq}));
                } else if (event.type === "exit" && root.attached) {
                    root.exited();
                }
            }
        }
        function onResult(requestId, ok, payload) {
            if (requestId === root.settingsRequest) {
                root.settingsRequest = 0;
                if (ok) {
                    try {
                        root.look = JSON.parse(payload);
                        root.settingsKnown = true;
                        root.applyLook();
                    } catch (e) {}
                }
            } else if (requestId === root.attachRequest || requestId === root.restartRequest) {
                if (requestId === root.restartRequest) {
                    root.restartRequest = 0;
                    if (ok)
                        root.attachRequest = Backend.invoke("terminal_attach", "{}");
                } else {
                    root.attachRequest = 0;
                }
                if (!ok) {
                    let msg = "Terminal error";
                    try { msg = JSON.parse(payload).message || msg; } catch (e) {}
                    root.notice = msg;
                    if (root.fullGate)
                        Backend.finish_test(false, "P5 launch: " + root.notice);
                }
            } else if (requestId === root.inputRequest) {
                root.inputRequest = 0;
                if (ok)
                    root.pumpInput();
                else
                    root.pendingInput = [];
            } else if (requestId === root.resizeRequest) {
                root.resizeRequest = 0;
                if (ok && root.fullGate)
                    root.acknowledgedGrid = Qt.size(resizeDebounce.lastColumns, resizeDebounce.lastLines);
                if (root.running && (resizeDebounce.lastColumns !== display.columns ||
                                     resizeDebounce.lastLines !== display.lines))
                    resizeDebounce.restart();
            }
        }
    }

    readonly property bool fullGate: Backend.test_mode === "p5-terminal-full"
    property size acknowledgedGrid
    Loader {
        id: terminalGateLoader
        active: Backend.test_mode === "p5-terminal" || root.fullGate || Backend.test_mode === "p5-terminal-rapid" || Backend.test_mode === "p12t-repro" || Backend.test_mode === "p13t-reopen"
        source: active ? "TerminalGate.qml" : ""
    }
    Binding { target: terminalGateLoader.item; property: "ready"; value: root.readyGeometry; when: !!terminalGateLoader.item }
    Binding { target: terminalGateLoader.item; property: "pid"; value: root.pid; when: !!terminalGateLoader.item }
    Binding { target: terminalGateLoader.item; property: "grid"; value: Qt.size(display.columns, display.lines); when: !!terminalGateLoader.item }
    Binding { target: terminalGateLoader.item; property: "acknowledgedGrid"; value: root.acknowledgedGrid; when: !!terminalGateLoader.item }
    Binding { target: terminalGateLoader.item; property: "scrollback"; value: display.scrollbarMaximum; when: !!terminalGateLoader.item }
    Binding { target: terminalGateLoader.item; property: "scrollPosition"; value: display.scrollbarCurrentValue; when: !!terminalGateLoader.item }
    Binding { target: terminalGateLoader.item; property: "terminal"; value: display; when: !!terminalGateLoader.item }
    Binding { target: terminalGateLoader.item; property: "scrollControl"; value: scrollbar; when: !!terminalGateLoader.item }
    Binding { target: terminalGateLoader.item; property: "notice"; value: root.notice; when: !!terminalGateLoader.item }
    Binding { target: terminalGateLoader.item; property: "quickExits"; value: root.quickExits; when: !!terminalGateLoader.item }
    Binding { target: terminalGateLoader.item; property: "ansiCount"; value: root.ansi.length; when: !!terminalGateLoader.item }
    Binding { target: terminalGateLoader.item; property: "snapshots"; value: root.snapshots; when: !!terminalGateLoader.item }
    Binding { target: terminalGateLoader.item; property: "resizes"; value: root.resizes; when: !!terminalGateLoader.item }
    Binding { target: terminalGateLoader.item; property: "detached"; value: root.parent?.objectName === "terminalKeeperLoader"; when: !!terminalGateLoader.item }

    Timer {
        id: respawn
        interval: 700
        onTriggered: {
            root.attached = false;
            root.restartRequest = Backend.invoke("terminal_restart", "{}");
        }
    }
    Timer {
        id: resizeDebounce
        interval: 45
        property int lastColumns: 0
        property int lastLines: 0
        onTriggered: {
            if (!root.running || root.resizeRequest !== 0)
                return;
            lastColumns = Math.max(2, Math.min(500, display.columns));
            lastLines = Math.max(2, Math.min(200, display.lines));
            if (root.sentGrid.width === lastColumns && root.sentGrid.height === lastLines) {
                if (root.fullGate)
                    root.acknowledgedGrid = Qt.size(lastColumns, lastLines);
                return;
            }
            root.sentGrid = Qt.size(lastColumns, lastLines);
            root.resizes++;
            root.resizeRequest = Backend.invoke("terminal_resize", JSON.stringify({cols: lastColumns, rows: lastLines}));
        }
    }
    NativeTerminal.TerminalDisplay {
        id: display
        width: Math.max(1, root.settledSize.width - 8)
        height: root.settledSize.height
        onChangedContentSizeSignal: if (root.running && root.readyGeometry) resizeDebounce.restart()
        onPtyInput: data => root.send(data)
        onLinkActivated: uri => Backend.invoke("terminal_open_link", JSON.stringify({uri: uri}))
    }
    ScrollBar {
        id: scrollbar
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        width: 8
        policy: display.scrollbarMaximum > 0 ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
        active: hovered || pressed
        size: display.lines / Math.max(1, display.lines + display.scrollbarMaximum)
        position: display.scrollbarCurrentValue / Math.max(1, display.lines + display.scrollbarMaximum)
        onPositionChanged: {
            if (pressed)
                display.setScroll(Math.round(position * (display.lines + display.scrollbarMaximum)));
        }
        background: Item {}
        contentItem: Rectangle {
            implicitWidth: 5
            radius: 3
            color: root.visible ? Theme.text_hint : "transparent"
            opacity: scrollbar.hovered || scrollbar.pressed ? 0.85 : 0.45
        }
    }
    Text {
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        text: root.notice
        visible: text.length > 0
        color: Theme.text_secondary
        font.family: Theme.font_family
        font.pixelSize: 12
        wrapMode: Text.Wrap
    }
}
