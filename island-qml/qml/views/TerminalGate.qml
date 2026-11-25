pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Instantiated only in the isolated --test-instance --test-mode p5-terminal fixture.
Item {
    id: gate
    required property bool ready
    required property int pid
    required property size grid
    required property int scrollback
    required property int scrollPosition
    readonly property bool full: Backend.test_mode === "p5-terminal-full"
    onScrollbackChanged: {
        if (full && scrollback >= 100)
            console.log("P5_SCROLLBACK", scrollback, scrollPosition);
    }
    property int firstPid: 0
    property int openCount: 0
    property string tail: ""
    property bool capturePending: false

    onReadyChanged: {
        if (ready && pid > 0)
            console.log("P5_OPEN", ++openCount, pid);
        else if (Shell.mode === "still")
            console.log("P5_CLOSED");
    }
    onPidChanged: {
        if (pid > 0) {
            console.log("P5_PID", pid);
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
