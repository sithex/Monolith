pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Window
import com.monolith.island 1.0
import Monolith.Terminal 1.0 as NativeTerminal

// Instantiated only in the isolated --test-instance --test-mode p5-terminal fixture.
Item {
    id: gate
    required property bool ready
    required property int pid
    required property size grid
    required property size acknowledgedGrid
    required property int scrollback
    required property int scrollPosition
    required property NativeTerminal.TerminalDisplay terminal
    required property ScrollBar scrollControl
    required property string notice
    required property int quickExits
    property int ansiCount: 0
    property int p12tGrabCount: 0
    readonly property bool rapid: Backend.test_mode === "p5-terminal-rapid"
    readonly property bool full: Backend.test_mode === "p5-terminal-full"
    readonly property bool p12t: Backend.test_mode === "p12t-repro"
    property int firstPid: 0
    property int startedRuns: 0
    property int openCount: 0
    property string tail: ""
    property bool reopenPending: false
    property bool reopening: false
    property int captureStage: 0
    property int protocolStage: 0
    property size originalGrid
    readonly property bool closed: Shell.mode === "still" && !Shell.animating
    readonly property bool inputReady: ready && pid > 0 && terminal.activeFocus && gate.Window.active

    Component.onCompleted: Qt.callLater(announceReady)
    function announceReady() {
        console.log("P5_READY", Shell.mode, Shell.view);
    }
    onInputReadyChanged: {
        if (inputReady && (openCount === 0 || (openCount === 1 && reopening)))
            console.log("P5_OPEN", ++openCount, pid);
    }
    onClosedChanged: if (closed && reopenPending) Qt.callLater(reopenWhenSettled)
    function reopenWhenSettled() {
        // Shell mode and animation are published separately in the same step.
        if (!closed || !reopenPending)
            return;
        reopenPending = false;
        reopening = true;
        console.log("P5_CLOSED");
        Shell.pin_island();
    }
    onPidChanged: {
        if (pid > 0) {
            console.log("P5_PID", pid);
            if (++startedRuns === 3 && rapid)
                console.log("P5_THIRD_RUN", pid);
            if (firstPid === 0)
                firstPid = pid;
            else if (firstPid !== pid)
                console.log("P5_RESPAWN", pid);
        }
    }
    onNoticeChanged: {
        if (rapid && quickExits === 3 && notice.includes("was not restarted")) {
            console.log("P5_CUTOFF");
            cutoff.start();
        }
    }
    Timer {
        id: cutoff
        // Negative assertion: no fourth launch over more than two respawn intervals.
        interval: 1800
        onTriggered: Backend.finish_test(gate.pid === 0 && gate.quickExits === 3, "P5 rapid exits")
    }
    onAcknowledgedGridChanged: {
        if (protocolStage === 2 && acknowledgedGrid !== originalGrid && acknowledgedGrid === grid)
            console.log("P5_RESIZED_GRID", grid.height, grid.width);
    }
    Connections {
        target: gate.terminal
        function onSelectionCopied() { if (gate.full) console.log("P5_COPIED"); }
        function onLinkActivated(uri) { if (gate.full) console.log("P5_ACTIVATED", uri); }
        function onImageUpdated() {
            if (gate.full) gate.checkProtocolImage();
            if (gate.p12t) p12tPoll.restart();
        }
    }
    Timer {
        id: p12tPoll
        interval: 250
        repeat: false
        onTriggered: {
            if (!gate.p12t)
                return;
            if (!gate.ready || gate.grid.width < 10) {
                console.log("P12T_NOT_READY", gate.ready, gate.grid.width, Theme.scheme_id);
                p12tPoll.restart();
                return;
            }
            let lines = [];
            for (let r = 0; r < gate.grid.height; ++r) {
                const s = gate.terminal.displayedLine(r).replace(/\s+$/, "");
                if (s.length > 0) lines.push(r + ":" + s);
            }
            const seq = ++gate.p12tGrabCount;
            const tag = "P12T_" + seq + "_" + Theme.scheme_id + "_" + Math.round(gate.grid.width) + "x" + Math.round(gate.grid.height);
            Shell.grab_window_png("p12t-" + seq + "-" + Theme.scheme_id + ".png");
            console.log("P12T_STATE " + JSON.stringify({
                seq: seq, tag: tag, scheme: Theme.scheme_id, cols: gate.grid.width, rows: gate.grid.height,
                ansiLen: gate.ansiCount, lines: lines
            }));
            if (seq === 1 && Theme.scheme_id !== "catppuccin-latte") {
                Theme.select_scheme("catppuccin-latte");
                Shell.select_view("settings");
            } else if (Theme.scheme_id === "catppuccin-latte" && seq === 2) {
                console.log("P12T_REOPEN_DONE");
            }
        }
    }
    Connections {
        target: gate.scrollControl
        function onPressedChanged() {
            if (gate.protocolStage === 4)
                console.log(gate.scrollControl.pressed ? "P5_SCROLL_PRESSED" : "P5_SCROLL_RELEASED");
        }
    }

    function logCells(label) {
        const origin = terminal.mapToItem(null, 0, 0);
        const cell = terminal.cellSize();
        console.log(label, Math.round(origin.x), Math.round(origin.y), cell.width, cell.height);
    }
    function startsWith(row, text) {
        return terminal.displayedLine(row).startsWith(text);
    }
    function hasLine(text) {
        for (let row = 0; row < grid.height; ++row) {
            if (terminal.displayedLine(row).trim() === text)
                return true;
        }
        return false;
    }
    function checkProtocolImage() {
        // PTY delivery and the display's coalesced update are different events.
        // Check both so neither ordering of those events can lose readiness.
        if (protocolStage === 0 && tail.includes("\nP5_LINKS_READY\n") &&
            startsWith(0, "LABEL") && terminal.displayedLink(0, 2) === "https://example.invalid/labelled" &&
            startsWith(1, "https://example.invalid/plain") && startsWith(2, "REJECT") &&
            startsWith(3, "COPYME") && startsWith(5, "P5_LINKS_READY")) {
            protocolStage = 1;
            logCells("P5_LINK_CELLS");
        } else if (protocolStage === 2 && tail.includes("\nP5_HISTORY_READY\n") &&
                   scrollback >= 100 && scrollPosition === scrollback && hasLine("P5_HISTORY_READY")) {
            // Let the ScrollBar's position/size bindings finish before sampling its thumb.
            protocolStage = 3;
            Qt.callLater(logThumb);
        } else if (protocolStage === 4 && scrollControl.pressed && scrollback >= 100 && scrollPosition === 0 &&
                   startsWith(0, "OLDHISTORY") && terminal.displayedLink(0, 3) === "https://example.invalid/history") {
            console.log("P5_SCROLL_POS", scrollPosition, scrollback);
        }
    }
    function logThumb() {
        const thumb = scrollControl.contentItem;
        const center = thumb.mapToItem(null, thumb.width / 2, thumb.height / 2);
        // Move above the track so fractional positions/rounding cannot stop short of line 0.
        const top = scrollControl.mapToItem(null, 0, 0).y;
        protocolStage = 4;
        console.log("P5_SCROLLBACK", scrollback, scrollPosition);
        console.log("P5_SCROLL_THUMB", Math.round(center.x), Math.round(center.y), Math.round(top - 1));
        logCells("P5_HISTORY_CELLS");
    }
    Connections {
        target: Shell
        function onModeChanged() { console.log("P5_MODE", Shell.mode, Shell.view); }
    }
    Connections {
        target: Backend
        function onEvent(name, payload) {
            if (name !== "terminal-event")
                return;
            const event = JSON.parse(payload);
            if (event.type !== "data" && !(gate.full && event.type === "snapshot"))
                return;
            console.log("P5_OUT " + JSON.stringify(event.data));
            gate.tail = (gate.tail + event.data).replace(/\x1b\[\?2004[hl]|\r/g, "").slice(-2048);
            if (gate.openCount === 1 && gate.tail.endsWith("echo p5draft")) {
                gate.tail = "";
                gate.reopenPending = true;
                Shell.collapse();
            }
            if (gate.captureStage === 0 && gate.tail.includes("\np5draft\n"))
                gate.captureStage = 1;
            if (gate.tail.includes("\np5shutdown\n"))
                Backend.finish_test(true, "p5-terminal private compositor fixture");
            if (!gate.full)
                return;
            if (gate.protocolStage === 1 && gate.tail.includes("\nP5_RESIZE_BEGIN ")) {
                gate.originalGrid = gate.grid;
                gate.protocolStage = 2;
                Backend.invoke("settings_patch", JSON.stringify({patch: {terminalFontSize: 17}}));
            }
            gate.checkProtocolImage();
        }
    }
    FrameAnimation {
        running: gate.captureStage === 1 || gate.captureStage === 2
        onTriggered: {
            if (!gate.inputReady || (gate.full && gate.acknowledgedGrid !== gate.grid))
                return;
            if (gate.captureStage === 1 && gate.hasLine("p5draft")) {
                if (!Shell.grab_window_png("p5-dark.png"))
                    Backend.finish_test(false, "dark capture failed");
                gate.captureStage = 2;
                Theme.select_scheme("catppuccin-latte");
            } else if (gate.captureStage === 2 && Theme.scheme_id === "catppuccin-latte") {
                if (!Shell.grab_window_png("p5-light.png"))
                    Backend.finish_test(false, "light capture failed");
                gate.captureStage = 3;
                console.log("P5_CAPTURES", gate.grid.height, gate.grid.width);
            }
        }
    }
}
