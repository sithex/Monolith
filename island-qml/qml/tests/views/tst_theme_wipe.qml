pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../.." as Island
import "../../views" as Views

Item {
    id: host
    width: 860
    height: 720

    Component {
        id: fixture
        Island.IslandSurface {}
    }

    TestCase {
        id: tc
        name: "ThemeWipe"
        when: windowShown

        property Item surface: null
        property var observedStates: []
        SignalSpy { id: wipeActiveSpy; target: tc.surface; signalName: "wipeActiveChanged" }
        Connections {
            target: tc.surface
            function onWipeStateChanged() {
                if (tc.surface)
                    tc.observedStates.push(tc.surface.wipeState);
            }
        }

        function init() {
            Theme.selectSchemeHook = null;
            Theme.reduce_motion = false;
            Theme.animation_speed = 100;
            Theme.page_transition_speed = 100;
            Theme.page_transition = "iris";
            Theme.applyTestScheme("green");
            Shell.has_native_pill = false;
            Shell.is_home = false;
            Shell.mode = "large";
            Shell.animating = false;
            Shell.panel_x = 50;
            Shell.panel_y = 40;
            Shell.panel_w = 760;
            Shell.panel_h = 640;
            Shell.target_w = 760;
            Shell.target_h = 640;
            Shell.view = "settings";

            surface = createTemporaryObject(fixture, host);
            verify(surface);
            surface.captureMorphMs = 400;
            verify(waitForItemPolished(surface));
            const sv = findSettingsView();
            verify(sv);
            sv.selectTab("appearance");
            sv.syncLocalFromSettings({
                animationSpeed: 100,
                pageTransition: "iris",
                pageTransitionSpeed: 100
            });
            sv.appearance = "green";
            verify(waitForItemPolished(sv));
        }

        function cleanup() {
            Theme.selectSchemeHook = null;
            Theme.reduce_motion = true;
            Theme.animation_speed = 100;
            Theme.page_transition_speed = 100;
            Theme.page_transition = "iris";
            Theme.applyTestScheme("skin");
            Shell.mode = "still";
            Shell.animating = false;
            Shell.has_native_pill = false;
            Shell.view = "launcher";
            surface = null;
        }

        function findItem(rootItem, pred) {
            if (!rootItem)
                return null;
            if (pred(rootItem))
                return rootItem;
            const kids = rootItem.children || [];
            for (let i = 0; i < kids.length; ++i) {
                const hit = findItem(kids[i], pred);
                if (hit)
                    return hit;
            }
            return null;
        }

        function findSettingsView() {
            let sv = null;
            tryVerify(() => {
                sv = findItem(surface, it => typeof it.jumpToSetting === "function");
                return sv !== null && sv.width > 0 && sv.height > 0;
            }, 3000);
            return sv;
        }

        function findSchemePicker() {
            let picker = null;
            tryVerify(() => {
                picker = findItem(surface, it => it instanceof Views.SchemePicker);
                return picker !== null && picker.visible && picker.width > 0 && picker.height > 0;
            }, 3000);
            return picker;
        }

        function tileMouseArea(picker, schemeId) {
            const tile = findItem(picker, it => it.schemeObj !== undefined && it.schemeObj.id === schemeId);
            verify(tile, "scheme tile for " + schemeId);
            const ma = findItem(tile, it => typeof it.pressed === "boolean" && typeof it.containsMouse === "boolean");
            verify(ma, "mouse area for " + schemeId);
            return { tile, ma };
        }

        function clickScheme(picker, schemeId) {
            const target = tileMouseArea(picker, schemeId);
            verify(waitForItemPolished(target.tile));
            mouseClick(target.ma);
        }

        function verifyIdleClean() {
            tryVerify(() => surface.wipeState === "idle", 6000);
            compare(surface.wipeActive, false);
            compare(surface.wipeLayerReady, false);
            compare(surface.wipeGrabResult, null);
            compare(surface.wipePendingScheme, "");
            compare(surface.wipeProgress, 1.0);
            const live = findChild(surface, "themeWipeLiveSurface");
            verify(live);
            compare(live.layer.enabled, false);
            const loader = findChild(surface, "themeWipeResourcesLoader");
            verify(loader);
            compare(loader.active, false);
            tryVerify(() => !findChild(surface, "themeWipeEffect")
                && !findChild(surface, "themeWipeFrozenImage")
                && !findChild(surface, "themeWipeFrozenSource"));
        }

        function test_pickerClickWipesLeftToRightAndReleasesAtIdle() {
            const picker = findSchemePicker();
            verifyIdleClean();

            clickScheme(picker, "catppuccin-latte");
            tryVerify(() => surface.wipeState === "wiping", 2000);
            compare(Theme.scheme_id, "catppuccin-latte");
            compare(surface.wipeActive, true);
            const live = findChild(surface, "themeWipeLiveSurface");
            verify(live && live.layer.enabled);
            verify(findChild(surface, "themeWipeEffect"));

            const edges = [];
            let prev = -1;
            const deadline = Date.now() + 2000;
            while (surface.wipeState === "wiping" && Date.now() < deadline) {
                const e = surface.wipeEdgePx;
                verify(e >= prev - 0.001, "edge must move monotonically left->right: " + prev + " -> " + e);
                verify(e >= 0 && e <= surface.width);
                if (edges.length === 0 || Math.abs(e - edges[edges.length - 1]) > 0.5)
                    edges.push(e);
                prev = e;
                wait(16);
            }
            verify(edges.length >= 2, "expected intermediate wipe edge samples, got " + JSON.stringify(edges));
            verify(edges[edges.length - 1] > edges[0]);
            verifyIdleClean();
        }

        function test_durationFollowsPageTransitionSpeedAndIgnoresAnimationSpeed_data() {
            return [
                { tag: "100pct", pts: 100, anim: 50, expectedMs: 450 },
                { tag: "50pct", pts: 50, anim: 200, expectedMs: 900 },
                { tag: "200pct", pts: 200, anim: 50, expectedMs: 225 },
                { tag: "10pct", pts: 10, anim: 200, expectedMs: 4500 },
                { tag: "clampLow", pts: 5, anim: 200, expectedMs: 4500 },
                { tag: "clampHigh", pts: 300, anim: 50, expectedMs: 225 }
            ];
        }

        function test_durationFollowsPageTransitionSpeedAndIgnoresAnimationSpeed(data) {
            Theme.page_transition_speed = data.pts;
            Theme.animation_speed = data.anim;
            compare(surface.wipeDuration, data.expectedMs);

            const picker = findSchemePicker();
            if (data.expectedMs <= 1000) {
                const t0 = Date.now();
                clickScheme(picker, "catppuccin-latte");
                tryVerify(() => surface.wipeState === "wiping", 1500);
                tryVerify(() => surface.wipeState === "idle", 3000);
                const elapsed = Date.now() - t0;
                verify(elapsed >= data.expectedMs * 0.7,
                       "wipe finished too fast: " + elapsed + "ms vs expected " + data.expectedMs);
                verifyIdleClean();
            } else {
                // Verify 10% (4500ms) is genuinely slow without waiting the full 4.5s.
                clickScheme(picker, "catppuccin-latte");
                tryVerify(() => surface.wipeState === "wiping", 1500);
                wait(300);
                verify(surface.wipeState === "wiping" && surface.wipeProgress < 0.2,
                       "expected slow progress at 4500ms, got state=" + surface.wipeState + " p=" + surface.wipeProgress);
                Shell.mode = "still";
                verifyIdleClean();
            }
        }

        function test_playsWhenPageTransitionIsNone() {
            Theme.page_transition = "none";
            const picker = findSchemePicker();
            clickScheme(picker, "catppuccin-latte");
            tryVerify(() => surface.wipeState === "wiping", 2000);
            compare(Theme.scheme_id, "catppuccin-latte");
            verifyIdleClean();
        }

        function test_reduceMotionIsInstant() {
            Theme.reduce_motion = true;
            const picker = findSchemePicker();
            wipeActiveSpy.clear();
            clickScheme(picker, "catppuccin-latte");
            tryCompare(Theme, "scheme_id", "catppuccin-latte");
            compare(wipeActiveSpy.count, 0);
            verifyIdleClean();
        }

        function test_automaticThemeChangesDoNotWipe() {
            wipeActiveSpy.clear();
            Theme.select_scheme("catppuccin-latte");
            compare(Theme.scheme_id, "catppuccin-latte");
            Theme.set_album_seed("#ff4422");
            Theme.select_scheme("ocean");
            compare(Theme.scheme_id, "ocean");
            wait(50);
            compare(wipeActiveSpy.count, 0);
            verifyIdleClean();
        }

        function test_sameColourPickDoesNotWipe() {
            // "custom" with default seeds resolves to identical colours as "green",
            // and picking the already-selected "green" also must not wipe.
            const picker = findSchemePicker();
            observedStates = [];
            clickScheme(picker, "green");
            wait(60);
            compare(observedStates.indexOf("wiping"), -1);
            verifyIdleClean();

            observedStates = [];
            clickScheme(picker, "custom");
            tryCompare(Theme, "scheme_id", "custom");
            wait(80);
            compare(observedStates.indexOf("wiping"), -1);
            verifyIdleClean();
        }

        function test_customColorOverrideAndImportDoNotWipe() {
            const sv = findSettingsView();
            observedStates = [];
            // Simulate custom colour/override patch and settings import event.
            sv.patchSetting({ customAccent: "#ffaa00", accent: "#ffaa00" });
            Backend.event("settings-changed", JSON.stringify({ customAccent: "#ffaa00", accent: "#ffaa00" }));
            Theme.select_scheme("ocean");
            Backend.event("visual-changed", JSON.stringify({ appearance: "ocean" }));
            wait(80);
            compare(observedStates.indexOf("wiping"), -1);
            verifyIdleClean();
        }

        function test_repickMidWipeAndOverlayTakesNoInput() {
            Theme.page_transition_speed = 50; // 900 ms so we have plenty of time mid-wipe
            const picker = findSchemePicker();
            clickScheme(picker, "catppuccin-latte");
            tryVerify(() => surface.wipeState === "wiping", 2000);
            tryVerify(() => surface.wipeEdgePx > 10 && surface.wipeEdgePx < surface.width * 0.6, 2000);

            // Pick a tile on the right side (under the frozen old image) mid-wipe.
            const oceanTarget = tileMouseArea(picker, "ocean");
            const posInSurface = oceanTarget.tile.mapToItem(surface, oceanTarget.tile.width / 2, oceanTarget.tile.height / 2);
            verify(posInSurface.x > surface.wipeEdgePx,
                   "choose a target on the frozen right half (x=" + posInSurface.x + ", edge=" + surface.wipeEdgePx + ") to prove overlay takes no input");

            clickScheme(picker, "ocean");
            tryVerify(() => Theme.scheme_id === "ocean" && surface.wipeState === "wiping", 2000);
            verifyIdleClean();
            compare(Theme.scheme_id, "ocean");
        }

        function test_closingIslandDropsWipe() {
            Theme.page_transition_speed = 50;
            const picker = findSchemePicker();
            clickScheme(picker, "catppuccin-latte");
            tryVerify(() => surface.wipeState === "wiping", 2000);
            Shell.mode = "still";
            verifyIdleClean();
        }

        function test_arrivalTimeoutDropsOverlayCleanly() {
            Theme.selectSchemeHook = function(_id) {
                // Intentionally never emit theme_synced.
            };
            const picker = findSchemePicker();
            clickScheme(picker, "catppuccin-latte");
            tryVerify(() => surface.wipeState === "waiting_theme", 2000);
            verify(surface.wipeActive);
            tryVerify(() => surface.wipeState === "idle", 2000);
            verifyIdleClean();
        }
    }
}
