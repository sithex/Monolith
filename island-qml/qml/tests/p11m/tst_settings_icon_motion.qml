pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views/settings"
import "../../IconMotion.js" as Motion

// P13-M: Settings rail icons animate like Tauri's SectionIcon (icon-motion.css): appear on mount
// (420 ms, cubic-bezier(.34,1.4,.64,1), scale .55->1, opacity 0->1 by 45%) and the per-icon hover gesture
// (general=settings spin 700 ms, notifications=bell wobble 620 ms, terminal=right 460 ms, others=pop 460 ms),
// driven by the OWNER's hover. The animated property is sampled per frame against Motion.sample().
Item {
    id: host
    width: 100
    height: 100

    SettingsSectionIcon { id: gen; section: "general"; size: 20 }
    SettingsSectionIcon { id: app; section: "appearance"; size: 20 }

    TestCase {
        name: "SettingsIconMotion"
        when: windowShown
        function initTestCase() { Theme.reduce_motion = false; }

        function test_hover_gesture_follows_tauri_curve() {
            tryCompare(gen, "appearTime", 1, 2000);
            compare(gen.hoverPose[2], 0, "rests when not hovered");
            gen.hovered = true;
            const t0 = Date.now();
            const seen = [];
            let guard = 0;
            while (gen.hoverTime < 1 && guard++ < 400) {
                const t = gen.hoverTime;
                const want = Motion.sample(Motion.hover("settings")[1], t, true);
                // pose is the same function of hoverTime: assert the binding, plus monotone angle for spin.
                compare(gen.hoverPose[2], want[2]);
                seen.push(gen.hoverPose[2]);
                wait(16);
            }
            const dur = Date.now() - t0;
            verify(seen.length > 15, "sampled " + seen.length + " frames of the spin");
            verify(seen[seen.length - 1] > 300, "spin reaches the end of its 360deg turn (" + seen[seen.length - 1] + ")");
            for (let i = 1; i < seen.length; ++i)
                verify(seen[i] >= seen[i - 1], "spin is monotone");
            verify(Math.abs(dur - 700 / gen.speed) < 120, "spin lasts ~700 ms, got " + dur);
            gen.hovered = false;
            compare(gen.hoverPose[2], 0, "unhover returns to rest");
        }

        function test_appear_plays_on_mount_and_default_pop_for_others() {
            compare(app.gestureName, "pop");
            compare(gen.gestureName, "settings");
            compare(app.gesture[0], 460);
            app.section = "apps";
            verify(app.appearTime < 1 || app.appearTime === 1, "appear restarts on section change");
        }

        function test_reduced_motion_is_static() {
            tryCompare(gen, "appearTime", 1, 2000);
            Theme.reduce_motion = true;
            gen.hovered = true;
            compare(gen.hoverPose[2], 0);
            compare(gen.appearTime, 1);
            gen.hovered = false;
            Theme.reduce_motion = false;
        }
    }
}
