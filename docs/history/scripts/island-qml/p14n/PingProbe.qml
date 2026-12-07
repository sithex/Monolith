import QtQuick
import QtQuick.Window
import com.monolith.island 1.0
import "views"

Window {
    id: win
    visible: true
    width: 240; height: 120
    property int pings: 0
    property int stage: 0
    property real started: 0
    ViewData { id: data }
    IslandIcon {
        id: bell
        name: "bell"
        onStateTimeChanged: if (stateTime === 0) win.pings++
    }
    function row(id, app, title, source) {
        return {notification: {id, appName: app, title, source}};
    }
    function snapshot(rev, rows) {
        Backend.event("notification-popups", JSON.stringify({rev, items: rows}));
    }
    function check(label, count) {
        console.log("P14N_PING_CASE", label, pings);
        if (pings !== count) {
            console.log("P14N_PING FAIL", label, pings, count);
            Qt.exit(1);
            return false;
        }
        return true;
    }
    FrameAnimation {
        running: win.stage < 3
        onTriggered: {
            if (!bell.initialized) return;
            const a = win.row("a", "Mail", "first", "system");
            const b = win.row("b", "Mail", "second", "system");
            if (win.stage === 0) {
                win.snapshot(1, [a]);
                if (!win.check("bootstrap seed", 0)) return;
                win.snapshot(2, [b, a]);
                if (!win.check("new top", 1)) return;
                win.started = elapsedTime;
                win.stage++;
            } else if (win.stage === 1) {
                console.log("P14N_PING_FRAME", Math.round((elapsedTime - win.started)*1000), bell.stateTime, JSON.stringify(bell.statePose));
                if (bell.stateTime !== 1) return;
                win.snapshot(3, [a]);
                if (!win.check("promotion", 1)) return;
                win.snapshot(4, [win.row("c", "Colour picker", "Copied #12AB34", "alert"), a]);
                if (!win.check("picker success", 1)) return;
                win.snapshot(3, [win.row("d", "Mail", "stale", "system")]);
                if (!win.check("stale snapshot", 1)) return;
                win.snapshot(5, [win.row("e", "Colour picker", "Couldn't pick a colour", "alert")]);
                if (!win.check("picker failure rings", 2)) return;
                Theme.reduce_motion = true;
                win.snapshot(6, [b]);
                if (!win.check("reduced motion", 2)) return;
                win.stage = 3;
                console.log("P14N_PING PASS");
                Qt.exit(0);
            }
        }
    }
}
