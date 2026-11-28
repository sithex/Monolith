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
    property var commitFinals: []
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
                onCommit: (v, isFinal) => {
                    host.commits = host.commits.concat([v]);
                    host.commitFinals = host.commitFinals.concat([isFinal]);
                    host.nCommits += 1;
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
            host.commits = []; host.commitFinals = []; host.nCommits = 0;
            echo.stop();
            host.backend = 20;
            fader.holdTarget = -1;
            fader.direct = false;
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
            compare(host.commitFinals[host.commitFinals.length - 1], true, "release emits final=true");
        }

        function test_pause_mid_drag_does_not_snap_back() {
            drag(20, 3, 0.3, 10, 1400);
        }

        function test_tap_jumps_to_level() {
            mouseClick(fader, 26, 80);
            const want = Math.round((152 - 80) / 144 * 100);
            tryCompare(fader, "draft", want, 500);
            // P12-M: tap must commit once with final=true and hold against stale echo.
            compare(host.nCommits, 1, "tap emits single commit");
            compare(host.commitFinals[0], true, "tap commit is final");
            host.backend = want - 10;
            wait(50);
            compare(fader.draft, want, "stale echo ignored while holdTarget active");
            host.backend = want;
            wait(50);
            compare(fader.holdTarget, -1, "matching echo clears holdTarget");
        }

        function test_slab_corners_are_rounded() {
            // range.css:52-62: the fader slab is 46px wide with 16px corners and its fill is clipped to that silhouette.
            fader.draft = 100;
            fader.direct = true;
            wait(300);
            function find(it) {
                if (it.width === 46 && it.radius === 16)
                    return it;
                for (const c of it.children) {
                    const r = find(c);
                    if (r)
                        return r;
                }
                return null;
            }
            const slab = find(fader);
            verify(slab !== null, "slab found");
            const img = grabImage(fader);
            const p = slab.mapToItem(fader, 0, 0);
            const bg = [img.red(1, 1), img.green(1, 1), img.blue(1, 1)];
            const px = (x, y) => [img.red(x, y), img.green(x, y), img.blue(x, y)];
            const same = (a, b) => Math.abs(a[0] - b[0]) + Math.abs(a[1] - b[1]) + Math.abs(a[2] - b[2]) < 80;
            const x0 = Math.round(p.x), y0 = Math.round(p.y);
            verify(same(px(x0 + 1, y0 + 1), bg), "slab top-left corner shows the backdrop, not the fill: " + px(x0 + 1, y0 + 1) + " vs " + bg);
            verify(same(px(x0 + 44, y0 + 1), bg), "slab top-right corner shows the backdrop");
            verify(!same(px(x0 + 23, y0 + 40), bg), "slab body is painted");
        }

        function test_keyboard_step_and_focus() {
            fader.forceActiveFocus();
            verify(fader.activeFocus, "fader accepts tab/focus");
            keyClick(Qt.Key_Right);
            compare(fader.draft, 22);
            compare(host.commits[host.commits.length - 1], 22);
            keyClick(Qt.Key_PageUp);
            compare(fader.draft, 32);
            keyClick(Qt.Key_End);
            compare(fader.draft, 100);
            keyClick(Qt.Key_Home);
            compare(fader.draft, 0);
        }
    }
}
