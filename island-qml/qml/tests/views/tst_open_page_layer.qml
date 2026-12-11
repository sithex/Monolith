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
