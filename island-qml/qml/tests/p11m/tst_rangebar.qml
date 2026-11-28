pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"

// P12-M / P11-S SHARED REQUEST: RangeBar hover grows track 1.428571 (120 ms ease-out) without moving
// hitbox, outline stays on track, and drag inside a Flickable never drops.
Item {
    id: host
    width: 300
    height: 120
    property real backend: 25
    property var commits: []

    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: 600
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        RangeBar {
            id: bar
            x: 20
            y: 30
            width: 200
            value: host.backend
            onCommit: (v, isFinal) => host.commits = host.commits.concat([{ v: v, final: isFinal }])
        }
    }

    function trackRect() {
        for (let i = 0; i < bar.children.length; ++i) {
            const c = bar.children[i];
            if (c.height === 14 && c.radius === 10)
                return c;
        }
        return null;
    }

    function findFocusRing() {
        for (let i = 0; i < bar.children.length; ++i) {
            const c = bar.children[i];
            if (c.border && c.border.width === 2)
                return c;
        }
        return null;
    }

    TestCase {
        name: "RangeBar"
        when: windowShown

        function init() {
            Theme.reduce_motion = false;
            Theme.animation_speed = 100;
            host.backend = 25;
            host.commits = [];
            bar.draft = 25;
            bar.shownRatio = 0.25;
            flick.contentX = 0;
            mouseMove(host, 2, 2);
            wait(180);
        }

        function cleanup() {
            Theme.reduce_motion = true;
        }

        function easeOutVal(p) {
            // cubic-bezier(0.23, 1, 0.32, 1) evaluated cleanly via Newton/bisection on x(u)=p
            if (p <= 0) return 0;
            if (p >= 1) return 1;
            let lo = 0, hi = 1;
            for (let k = 0; k < 20; ++k) {
                const u = 0.5 * (lo + hi);
                const x = 3 * (1 - u) * (1 - u) * u * 0.23 + 3 * (1 - u) * u * u * 0.32 + u * u * u;
                if (x < p) lo = u; else hi = u;
            }
            const u = 0.5 * (lo + hi);
            return 1 - Math.pow(1 - u, 3);
        }

        function test_hover_grows_track_without_moving_hitbox() {
            const tr = host.trackRect();
            verify(tr !== null, "track item exists");
            compare(bar.height, 20);
            const yBefore = bar.y;
            compare(tr.y, 3);
            compare(tr.height, 14);
            // Move into RangeBar hitbox: RangeBar stays stationary, visual track grows via Scale transform.
            const t0 = Date.now();
            mouseMove(bar, 100, 10);
            const samples = [];
            for (let f = 0; f < 14; ++f) {
                wait(16);
                samples.push({ dt: Date.now() - t0, h: tr.mapToItem(host, 0, tr.height).y - tr.mapToItem(host, 0, 0).y });
            }
            verify(bar.hovered, "RangeBar detects hover");
            compare(bar.y, yBefore, "hitbox y unchanged");
            compare(bar.height, 20, "hitbox height unchanged");
            const endH = samples[samples.length - 1].h;
            verify(Math.abs(endH - 20.0) < 0.25, "hovered track expands to 20px (got " + endH + ")");
            // Mid-curve check: first sample moved smoothly, monotonically non-decreasing, matching 120ms ease-out.
            let sq = 0;
            for (const s of samples) {
                const pred = 14 + 6 * easeOutVal(Math.max(0, Math.min(1, s.dt / 120)));
                sq += Math.pow((s.h - pred) / 6, 2);
            }
            const rmse = Math.sqrt(sq / samples.length);
            verify(rmse < 0.20, "hover growth curve matches 120ms ease-out (rmse=" + rmse + ")");
        }

        function test_drag_continuous_inside_flickable() {
            const steps = 25;
            const xStart = 40;
            mousePress(bar, xStart, 10);
            verify(bar.dragging, "pressed");
            try {
                for (let i = 1; i <= steps; ++i) {
                    const px = xStart + i * 5;
                    mouseMove(bar, px, 10 + (i % 3) - 1);
                    wait(12);
                    const want = Math.round(px / bar.width * 100);
                    verify(bar.dragging, "drag stayed active step " + i);
                    verify(!flick.dragging && !flick.flicking, "Flickable did not steal step " + i);
                    verify(Math.abs(bar.draft - want) <= 1.5, "step " + i + " draft " + bar.draft + " vs " + want);
                }
            } finally {
                mouseRelease(bar, xStart + steps * 5, 10);
            }
            compare(flick.contentX, 0);
            verify(host.commits.length >= 2, "live + final commits");
            compare(host.commits[host.commits.length - 1].final, true, "final release flag");
        }

        function test_outline_on_track_and_keyboard() {
            const ring = host.findFocusRing();
            const tr = host.trackRect();
            verify(ring !== null && tr !== null);
            bar.forceActiveFocus();
            verify(bar.activeFocus);
            verify(ring.visible);
            compare(ring.y, tr.y - 4);
            compare(ring.height, tr.height + 8);
            keyClick(Qt.Key_Right);
            compare(bar.draft, 26);
            compare(host.commits[host.commits.length - 1].final, true);
        }
    }
}
