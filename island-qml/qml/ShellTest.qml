import QtQuick
import com.monolith.island 1.0

Item {
    id: driver

    readonly property string mode: Backend.test_mode
    readonly property bool isRender: mode === "p4-render"
    readonly property bool isObserve: mode === "p4-kwin-observe"

    property int stage: 0
    property bool midGrabbed: false
    property var themeSamples: ["green", "catppuccin-latte", "dracula", "rose-pine-dawn", "tokyo-night"]
    property int themeIdx: 0

    // Frame/press recording is off in production; resetting arms it for this harness.
    // Deferred: the C++ WindowObserver is attached only after the root QML finishes loading.
    Component.onCompleted: Qt.callLater(function() {
        Shell.reset_press_positions();
        Shell.reset_frame_stats();
    })

    function logState(tag) {
        var cx = Math.round(Shell.panel_x + Shell.panel_w / 2);
        var cy = Math.round(Shell.panel_y + Shell.panel_h / 2);
        var rx = Math.round(Shell.panel_x + 1);
        var ry = Math.round(Shell.panel_y + 1);
        var dbg = Shell.window_debug_json(rx, ry, cx, cy);
        console.log("P4_STATE " + tag + " " + JSON.stringify({
            mode: Shell.mode,
            view: Shell.view,
            scheme: Theme.scheme_id,
            isLight: Theme.is_light,
            panelX: Shell.panel_x,
            panelY: Shell.panel_y,
            panelW: Shell.panel_w,
            panelH: Shell.panel_h,
            radius: Shell.radius,
            animating: Shell.animating,
            arrived: Shell.arrived,
            sideButtons: JSON.parse(Shell.side_buttons_json || "[]").map(function(b) {
                return { id: b.id, side: b.side, x: b.x, y: b.y, width: b.width, height: b.height, interactive: b.interactive };
            }),
            pressPositions: JSON.parse(Shell.press_positions_json() || "[]"),
            windowDebug: JSON.parse(dbg)
        }));
    }

    Connections {
        target: Shell
        function onModeChanged() {
            if (driver.isObserve) driver.logState("mode");
        }
        function onViewChanged() {
            if (driver.isObserve) driver.logState("view");
        }
        function onAnimatingChanged() {
            if (driver.isObserve && !Shell.animating) {
                driver.logState("settled");
            }
        }
    }

    Timer {
        id: observeInitTimer
        running: driver.isObserve
        interval: 250
        repeat: false
        onTriggered: driver.logState("init")
    }

    Timer {
        id: observePollTimer
        running: driver.isObserve
        interval: 200
        repeat: true
        onTriggered: {
            var presses = JSON.parse(Shell.press_positions_json() || "[]");
            if (presses.length > 0) {
                driver.logState("press");
                Shell.reset_press_positions();
            }
        }
    }

    // Automated render + timing + theme cycle verification (`--test-mode p4-render`)
    Timer {
        id: renderTimer
        running: driver.isRender
        interval: 120
        repeat: false
        onTriggered: driver.stepRender()
    }

    Connections {
        target: Theme
        function onScheme_idChanged() {
            if (driver.isRender && driver.stage === 3) {
                advanceRenderTimer.restart();
            }
        }
    }

    Connections {
        target: Shell
        function onPanel_hChanged() {
            if (driver.isRender && driver.stage === 1 && !driver.midGrabbed && Shell.panel_h > 120 && Shell.panel_h < 420) {
                driver.midGrabbed = true;
                console.log("P4_GRAB mid ok=" + Shell.grab_window_png("p4-mid.png") + " h=" + Shell.panel_h);
            }
        }
        function onAnimatingChanged() {
            if (driver.isRender && !Shell.animating) {
                advanceRenderTimer.restart();
            }
        }
    }

    Timer {
        id: advanceRenderTimer
        interval: 120
        repeat: false
        onTriggered: driver.stepRender()
    }

    function stepRender() {
        if (stage === 0) {
            Shell.grab_window_png("p4-closed.png");
            logState("render-closed");
            stage = 1;
            Shell.reset_frame_stats();
            Shell.pin_island();
            fallbackAdvance.restart();
        } else if (stage === 1) {
            if (!midGrabbed) {
                midGrabbed = true;
                Shell.grab_window_png("p4-mid.png");
            }
            Shell.grab_window_png("p4-open.png");
            logState("render-open");
            stage = 2;
            Shell.select_view("launcher");
            fallbackAdvance.restart();
        } else if (stage === 2) {
            Shell.grab_window_png("p4-side.png");
            logState("render-side");
            stage = 3;
            Shell.select_view("settings");
            Theme.select_scheme("catppuccin-latte");
            fallbackAdvance.restart();
        } else if (stage === 3) {
            Shell.grab_window_png("p4-themes.png");
            logState("render-themes");
            const fstats = Shell.frame_stats_json();
            console.log("P4_FRAME_STATS " + fstats);
            Backend.finish_test(true, "p4-render complete");
        }
    }

    Timer {
        id: fallbackAdvance
        interval: 1200
        repeat: false
        onTriggered: driver.stepRender()
    }
}
