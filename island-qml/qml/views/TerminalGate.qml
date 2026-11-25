pragma ComponentBehavior: Bound
import QtQuick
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
    required property string notice
    required property int quickExits
    readonly property bool rapid: Backend.test_mode === "p5-terminal-rapid"
    onNoticeChanged: {
        if (rapid && quickExits === 3 && notice.includes("was not restarted")) {
            console.log("P5_CUTOFF");
            cutoff.start();
        }
    }
    Timer {
        id: cutoff
        interval: 1800
        onTriggered: Backend.finish_test(gate.pid === 0 && gate.quickExits === 3, "P5 rapid exits")
    }
    readonly property bool full: Backend.test_mode === "p5-terminal-full"
    onScrollbackChanged: {
        if (full && scrollback >= 100)
            console.log("P5_SCROLLBACK", scrollback, scrollPosition);
    }
    property int firstPid: 0
    property int startedRuns: 0
    property int openCount: 0
    property string tail: ""
    property bool capturePending: false
    property int protocolStage: 0
    property size originalGrid
    onAcknowledgedGridChanged: {
        if (protocolStage === 2 && acknowledgedGrid !== originalGrid && acknowledgedGrid === grid)
            console.log("P5_RESIZED_GRID", grid.height, grid.width);
    }
    onScrollPositionChanged: if (full && scrollback >= 100) console.log("P5_SCROLL_POS", scrollPosition, scrollback)
    Connections {
        target: gate.terminal
        function onSelectionCopied() { if (gate.full) console.log("P5_COPIED"); }
    }

    function logCells(label) {
        const origin = terminal.mapToItem(null, 0, 0);
        const cell = terminal.cellSize();
        console.log(label, Math.round(origin.x), Math.round(origin.y), cell.width, cell.height,
                    Math.round(terminal.width), Math.round(terminal.height));
    }
    Timer {
        id: protocolReady
        // Wait for Konsole's coalesced screen-window update to run before clicking cells.
        interval: 100
        property string label
        onTriggered: gate.logCells(label)
    }

    onReadyChanged: {
        if (ready && pid > 0)
            console.log("P5_OPEN", ++openCount, pid);
        else if (Shell.mode === "still")
            console.log("P5_CLOSED");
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
            if (ready && openCount === 0)
                console.log("P5_OPEN", ++openCount, pid);
        }
    }
    Timer {
        running: true
        interval: 300
        onTriggered: console.log("P5_READY", Shell.mode, Shell.view)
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
                Shell.collapse();
                reopen.start();
            }
            if (!gate.capturePending && gate.tail.includes("\np5draft\n")) {
                gate.capturePending = true;
                captures.start();
            }
            if (gate.tail.includes("\np5shutdown\n"))
                Backend.finish_test(true, "p5-terminal private compositor fixture");
            if (!gate.full)
                return;
            if (gate.protocolStage === 0 && gate.tail.includes("\nP5_LINKS_READY\n")) {
                gate.protocolStage++;
                protocolReady.label = "P5_LINK_CELLS";
                protocolReady.start();
            } else if (gate.protocolStage === 1 && gate.tail.includes("\nP5_RESIZE_BEGIN ")) {
                gate.originalGrid = gate.grid;
                gate.protocolStage++;
                Backend.invoke("settings_patch", JSON.stringify({patch: {terminalFontSize: 17}}));
            } else if (gate.protocolStage === 2 && gate.tail.includes("\nP5_HISTORY_READY\n")) {
                gate.protocolStage++;
                protocolReady.label = "P5_HISTORY_CELLS";
                protocolReady.start();
            }
        }
    }
    Timer {
        id: reopen
        interval: 800
        onTriggered: Shell.pin_island()
    }
    Timer {
        id: captures
        interval: 160
        repeat: true
        property int phase: 0
        onTriggered: {
            if (phase++ === 0) {
                if (!Shell.grab_window_png("p5-dark.png"))
                    Backend.finish_test(false, "dark capture failed");
                Theme.select_scheme("catppuccin-latte");
            } else if (Theme.scheme_id === "catppuccin-latte") {
                if (!Shell.grab_window_png("p5-light.png"))
                    Backend.finish_test(false, "light capture failed");
                console.log("P5_CAPTURES", gate.grid.height, gate.grid.width);
                stop();
            }
        }
    }
}
