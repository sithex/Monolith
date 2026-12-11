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

        function test_openingLayerIncludesHeader_data() {
            return [
                { tag: "nativeAgents", pill: true, view: "agents" },
                { tag: "nativeLauncher", pill: true, view: "launcher" },
                { tag: "standaloneLauncher", pill: false, view: "launcher" }
            ];
        }

        function test_openingLayerIncludesHeader(data) {
            Shell.has_native_pill = data.pill;
            Shell.is_home = false;
            Theme.reduce_motion = false;
            Shell.mode = "still";
            Shell.animating = false;
            Shell.view = data.view;
            const surface = createTemporaryObject(fixture, host);
            verify(surface);
            const loader = findChild(surface, "pageRevealLoader");
            verify(loader);

            Shell.mode = "large";
            Shell.animating = true;
            surface.captureMorphMs = 200;
            const title = findChild(loader, "pageTitle");
            const back = findChild(loader, "pageBack");
            const stage = findChild(loader, "pageStage");
            verify(title && back && stage);
            const row = back.parent.parent;
            const raster = loader.layer.enabled ? loader : findChild(loader, "pageContent");
            verify(raster && raster.layer.enabled, "the opening page must be layered");
            verify(raster.layer.smooth, "the opening layer must filter the scaled page");
            verify(raster.layer.effect, "the opening layer must use the exact-size quad");
            verify(loader.opacity > 0 && loader.opacity < 1);
            verify(loader.effectiveScale > 0.94 && loader.effectiveScale < 1);
            verify(waitForItemPolished(row));
            const rect = row.mapToItem(raster, Qt.rect(0, 0, row.width, row.height));
            const source = raster.layer.sourceRect;
            const bounds = source.width > 0 ? source : Qt.rect(0, 0, raster.width, raster.height);
            const tolerance = 0.0001;
            verify(rect.y >= bounds.y - tolerance, "the opening texture must include the entire title row");
            verify(rect.y + rect.height <= bounds.y + bounds.height + tolerance);
            fuzzyCompare(rect.x, bounds.x, tolerance);
            fuzzyCompare(rect.width, bounds.width, tolerance);
            verify(title.visible && back.visible);
            if (data.view === "launcher") {
                verify(title.parent.children.some(item =>
                    item.children.some(child => child.text === "Edit" && child.visible)));
            }

            const rowInPage = row.mapToItem(loader, 0, 0);
            const stageInPage = stage.mapToItem(loader, 0, 0);
            fuzzyCompare(rowInPage.y, data.pill ? -42 : 0, tolerance);
            surface.captureMorphMs = 400;
            verify(raster.layer.enabled, "the opening layer must outlast the scale animation");
            Shell.animating = false;
            verify(!raster.layer.enabled);
            verify(waitForItemPolished(row));
            compare(row.mapToItem(loader, 0, 0), rowInPage);
            compare(stage.mapToItem(loader, 0, 0), stageInPage);
        }

        function cleanup() {
            Shell.mode = "still";
            Shell.animating = false;
            Shell.has_native_pill = false;
            Shell.is_home = true;
            Theme.reduce_motion = true;
            Shell.view = "launcher";
        }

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
            const raster = findChild(loader, "pageContent");
            verify(raster && raster.layer.enabled);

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
            verify(raster.layer.enabled);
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
            verify(!findChild(loader, "pageContent")?.layer.enabled);

            Shell.mode = "large";
            Shell.animating = true;
            const raster = findChild(loader, "pageContent");
            verify(raster);
            compare(raster.layer.enabled, data.layered);
            // The scale reaches one before the spring finishes.
            surface.captureMorphMs = 400;
            compare(loader.effectiveScale, 1);
            compare(raster.layer.enabled, data.layered);
            Shell.animating = false;
            compare(raster.layer.enabled, false);

            // Content-fit resizing after the open stays on the direct page path.
            Shell.animating = true;
            compare(raster.layer.enabled, false);
            Shell.mode = "still";
            compare(raster.layer.enabled, false);
            Shell.animating = false;
            Theme.reduce_motion = true;
            Shell.view = "launcher";
        }

        function test_terminalMaskAlignment_data() {
            return [
                { tag: "animated", quiet: false },
                { tag: "reducedMotion", quiet: true }
            ];
        }

        function test_terminalMaskAlignment(data) {
            Theme.reduce_motion = data.quiet;
            Shell.mode = "still";
            Shell.animating = false;
            Shell.view = "terminal";
            const surface = createTemporaryObject(fixture, host, { x: 80.25, y: 10.5, width: 500.25, height: 400.25 });
            verify(surface);
            verify(waitForItemPolished(surface));
            const loader = findChild(surface, "pageRevealLoader");
            verify(loader);
            verify(!surface.alignBody);

            Shell.mode = "large";
            Shell.animating = true;
            surface.captureMorphMs = 0;
            compare(loader.effectiveScale, data.quiet ? 1 : 0.94);
            compare(surface.alignBody, !data.quiet);
            const raster = findChild(loader, "pageContent");
            verify(raster && !raster.layer.enabled);
            if (!data.quiet) {
                const dpr = surface.dpr;
                compare(surface.x - surface.leftPad, Math.floor(surface.x * dpr) / dpr);
                compare(surface.y - surface.topPad, Math.floor(surface.y * dpr) / dpr);
                compare(surface.x - surface.leftPad + surface.maskWidth, Math.ceil((surface.x + surface.width) * dpr) / dpr);
                compare(surface.y - surface.topPad + surface.maskHeight, Math.ceil((surface.y + surface.height) * dpr) / dpr);
            }

            // Keep the mask aligned after scaling ends, until the spring rests.
            surface.captureMorphMs = 400;
            compare(loader.effectiveScale, 1);
            compare(surface.alignBody, !data.quiet);
            Shell.animating = false;
            verify(!surface.alignBody);
            compare(surface.maskWidth, surface.width);
            compare(surface.maskHeight, surface.height);

            Shell.animating = true;
            verify(!surface.alignBody); // Ordinary resize.
            Shell.mode = "still";
            verify(!surface.alignBody); // Close.
            Shell.animating = false;
            Theme.reduce_motion = true;
            Shell.view = "launcher";
        }
    }
}
