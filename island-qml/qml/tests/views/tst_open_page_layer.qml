pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../.." as Island

Item {
    id: host
    width: 860
    height: 720

    Component {
        id: fixture
        Island.IslandSurface {}
    }

    TestCase {
        name: "OpenPageLayer"
        when: windowShown

        function test_sideEntranceDuringOpeningMorph_data() {
            return ["iris", "push", "slide", "fade", "zoom", "wipe", "bands", "stack",
                "flow", "chop", "subtle"].map(style => ({ tag: style, style }));
        }

        function test_sideEntranceDuringOpeningMorph(data) {
            Theme.reduce_motion = false;
            Theme.page_transition = data.style;
            Shell.mode = "still";
            Shell.animating = false;
            Shell.view = "calendar";
            const surface = createTemporaryObject(fixture, host);
            verify(surface);
            const loader = findChild(surface, "pageRevealLoader");
            verify(loader);
            Shell.mode = "large";
            Shell.animating = true;
            // The pager is fully revealed while the island's opening spring is still moving.
            surface.captureMorphMs = 400;
            compare(loader.effectiveScale, 1);
            verify(loader.layer.enabled);

            const stage = findChild(surface, "pageStage");
            verify(stage);
            Shell.run_side_action('{"type":"settings"}');
            compare(Shell.view, "settings");
            verify(stage.transitionActive, "a side selection in Large starts during the opening spring");
            if (data.style === "subtle") {
                compare(stage.mapToItem(stage.parent, 0, 0).y, 12);
                tryVerify(() => stage.entranceElapsed > 0 && stage.entranceActive);
            } else {
                compare(stage.transitionStyle, data.style);
                tryVerify(() => stage.transitionProgress > 0 && stage.transitionActive);
            }
            verify(loader.layer.enabled);
            tryVerify(() => !stage.transitionActive);
            verify(!stage.layer.enabled && !stage.transitionMask && !stage.outgoingPage);

            Shell.mode = "still";
            Shell.animating = false;
            Theme.reduce_motion = true;
            Theme.page_transition = "iris";
            Shell.view = "launcher";
        }

        function test_gate_data() {
            return [
                { tag: "settings", view: "settings", quiet: false, layered: true },
                { tag: "mixer", view: "mixer", quiet: false, layered: true },
                { tag: "calendar", view: "calendar", quiet: false, layered: true },
                { tag: "terminal", view: "terminal", quiet: false, layered: false },
                { tag: "reducedMotion", view: "mixer", quiet: true, layered: false }
            ];
        }

        function test_gate(data) {
            Theme.reduce_motion = data.quiet;
            Shell.mode = "still";
            Shell.animating = false;
            Shell.view = data.view;
            const surface = createTemporaryObject(fixture, host);
            verify(surface);
            const loader = findChild(surface, "pageRevealLoader");
            verify(loader);
            verify(waitForItemPolished(surface));
            compare(loader.layer.enabled, false);

            Shell.mode = "large";
            Shell.animating = true;
            compare(loader.layer.enabled, data.layered);
            // The scale reaches one before the spring finishes.
            surface.captureMorphMs = 400;
            compare(loader.effectiveScale, 1);
            compare(loader.layer.enabled, data.layered);
            Shell.animating = false;
            compare(loader.layer.enabled, false);

            // Content-fit resizing after the open stays on the direct page path.
            Shell.animating = true;
            compare(loader.layer.enabled, false);
            Shell.mode = "still";
            compare(loader.layer.enabled, false);
            Shell.animating = false;
            Theme.reduce_motion = true;
            Shell.view = "launcher";
        }
    }
}
