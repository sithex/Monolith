import QtQuick
import QtTest
import "../../views"

// P11-M: the mixer fader inside the real strip structure (a horizontal Flickable, like MixerView) must keep a
// vertical drag with sideways drift, track the pointer on every step and ignore stale backend echoes.
Item {
    id: host
    width: 400
    height: 300

    property var commits: []
    property int nCommits: 0
    property real backend: 20

    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: 800
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Row {
            spacing: 10
            Fader {
                id: fader
                value: host.backend
                onCommit: v => {
                    host.commits = host.commits.concat([v]); host.nCommits += 1;
                    // a late, stale backend reply: lags the drag by 8 points
                    echo.stale = v - 8;
                    echo.restart();
                }
            }
        }
    }
    Timer {
        id: echo
        property real stale: 0
        interval: 40
        onTriggered: host.backend = Math.max(0, stale)
    }

    TestCase {
        name: "Fader"
        when: windowShown

        function init() {
            host.commits = []; host.nCommits = 0;
            host.backend = 20;
            fader.draft = 20;
            flick.contentX = 0;
        }

        // slab spans y 8..152; moving the pointer up by 1.44 px raises the level by 1 point.
        function drag(steps, dyPerStep, dxPerStep, pauseAtStep, pauseMs) {
            const x0 = 26, y0 = 140;
            const grab = fader.draft;
            mousePress(fader, x0, y0);
            verify(fader.dragging, "pressed");
            let worst = 0;
            try {
            for (let i = 1; i <= steps; ++i) {
                mouseMove(fader, x0 + i * dxPerStep, y0 - i * dyPerStep);
                wait(12); // ~80 Hz pointer cadence
                if (i === pauseAtStep)
                    wait(pauseMs);
                const want = Math.max(0, Math.min(100, grab + (i * dyPerStep) / 144 * 100));
                const err = Math.abs(fader.draft - want);
                worst = Math.max(worst, err);
                verify(fader.dragging, "drag dropped at step " + i);
                verify(!flick.dragging && !flick.flicking, "flickable stole the drag at step " + i);
                verify(err <= 1.5, "step " + i + ": draft " + fader.draft + " vs pointer " + want);
            }
            } finally {
                mouseRelease(fader, x0 + steps * dxPerStep, y0 - steps * dyPerStep);
            }
            return worst;
        }

        function test_vertical_drag_with_sideways_drift() {
            drag(30, 3, 2, -1, 0); // 90 px up, 60 px sideways
            compare(flick.contentX, 0);
            verify(host.nCommits > 3, "commits while dragging");
            compare(host.commits[host.commits.length - 1], Math.round(fader.draft), "final value flushed on release");
        }

        function test_pause_mid_drag_does_not_snap_back() {
            drag(20, 3, 0.3, 10, 1400);
        }

        function test_tap_jumps_to_level() {
            mouseClick(fader, 26, 80);
            tryCompare(fader, "draft", Math.round((152 - 80) / 144 * 100), 500);
        }
    }
}
