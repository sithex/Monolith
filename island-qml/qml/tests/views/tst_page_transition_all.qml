pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../.." as Island
import "../../views" as Views

Item {
    id: host
    width: 860
    height: 680

    Component {
        id: fixture
        Item {
            property alias pager: pager
            property alias vd: data
            Views.ViewData { id: data }
            Island.ViewPager {
                id: pager
                x: 52
                width: 760
                height: 600
                outerChrome: 0
                viewData: data
            }
            Island.SideControls { viewData: data }
        }
    }

    TestCase {
        name: "PageTransitionAll"
        when: windowShown
        property Item scene
        property Item stage
        readonly property var entries: ["tile", "back", "side", "next", "prev", "link", "drag"]

        function init() {
            Theme.reduce_motion = false;
            Theme.animation_speed = 100;
            Theme.page_transition_speed = 100;
            Theme.page_transition = "iris";
            Shell.mode = "large";
            Shell.animating = false;
            Shell.is_home = true;
            Shell.navigateOnSelect = true;
            Shell.view = "terminal";
            Shell.stage_offset_x = 0;
            Shell.side_buttons_json = JSON.stringify([
                { actionJson: '{"type":"settings"}', icon: "settings", side: "right", x: 817, y: 70, opacity: 1, interactive: true }
            ]);
            scene = createTemporaryObject(fixture, host, { width: host.width, height: host.height });
            verify(scene);
            stage = findChild(scene, "pageStage");
            verify(stage);
            verify(waitForItemPolished(stage));
        }

        function seedLauncher() {
            scene.vd.launcher = {
                rev: 1, editing: false, items: [
                    { id: "terminal", label: "Hermes", icon: "terminal", view: "terminal", enabled: true, locked: true, known: true, order: 0 },
                    { id: "settings", label: "Settings", icon: "settings", view: "settings", enabled: true, locked: true, known: true, order: 1 },
                    { id: "monitor", label: "Monitor", icon: "monitor", view: "monitor", enabled: true, locked: false, known: true, order: 2 }
                ] };
        }

        function cleanup() {
            Shell.side_buttons_json = "[]";
            Shell.navigateOnSelect = false;
            Shell.stage_offset_x = 0;
            Shell.view = "launcher";
            Theme.reduce_motion = true;
            Theme.page_transition = "iris";
            Theme.page_transition_speed = 100;
        }

        function effectFor(item, name) {
            return item.parent.children.find(child => child.objectName === name);
        }

        function findHost() {
            return stage.children.find(child => child instanceof Views.ViewHost);
        }

        function verifyRest() {
            tryVerify(() => !stage.transitionActive, 4000);
            compare(stage.opacity, 1);
            compare(stage.mapToItem(stage.parent, 0, 0).x, 0);
            compare(stage.transitionStyle, "none");
            compare(stage.transitionProgress, 1);
            compare(stage.outgoingPage, null);
            compare(stage.transitionMask, null);
            compare(stage.releaseShift, 0);
            compare(stage.dragX, 0);
            compare(stage.layer.enabled, false);
            tryCompare(findHost(), "retainedLoader", null);
            tryVerify(() => !findChild(scene, "pageIrisMask")
                      && !effectFor(stage, "pageIrisEffect") && !effectFor(stage, "pagePushEffect")
                      && !effectFor(stage, "pageFadeEffect") && !effectFor(stage, "pageFlowEffect")
                      && !findChild(scene, "pageTransitionRaster")
                      && findHost().children.length === (findHost().currentLoader ? 1 : 0));
        }

        function launcherTile() {
            tryVerify(() => findHost().currentPage !== null && findHost().currentPage !== undefined);
            const view = findHost().currentPage;
            verify(view && view.tileById, "launcher page loaded");
            const id = Object.keys(view.byId).find(key => view.byId[key].known && view.tileById(key));
            verify(id, "a launcher tile");
            return { view, id, tile: view.tileById(id) };
        }

        // Performs one entry point and returns the expected origin/side.
        function perform(entry) {
            if (entry === "tile") {
                Shell.view = "launcher";
                seedLauncher();
                verify(waitForItemPolished(stage));
                const t = launcherTile();
                const c = t.tile.mapToItem(stage, t.tile.width / 2, t.tile.height / 2);
                t.view.navigate(t.id);
                return { side: "right", origin: c };
            }
            if (entry === "back") {
                Shell.view = "settings";
                Shell.is_home = false;
                const back = findChild(scene, "pageBack");
                verify(back && back.visible);
                const c = back.mapToItem(stage, back.width / 2, back.height / 2);
                mouseClick(back);
                return { side: "left", origin: c };
            }
            if (entry === "side") {
                const button = findChild(scene, "side-settings");
                const c = button.mapToItem(stage, button.width / 2, button.height / 2);
                mouseClick(button);
                return { side: "right", origin: c };
            }
            if (entry === "next") {
                Shell.next_view(1);
                return { side: "right", origin: Qt.point(stage.width, stage.height / 2) };
            }
            if (entry === "prev") {
                Shell.next_view(-1);
                return { side: "left", origin: Qt.point(0, stage.height / 2) };
            }
            if (entry === "link") {
                Shell.select_view("settings");
                return { side: "right", origin: Qt.point(stage.width, stage.height / 2) };
            }
            mouseDrag(stage, 670, 270, -130, 0, Qt.LeftButton);
            return { side: "right", origin: Qt.point(stage.width, stage.height / 2), dragged: true };
        }

        function test_everyEntryStartsAndSettles_data() {
            const rows = [];
            for (const style of ["iris", "push", "wipe"])
                for (const entry of entries)
                    rows.push({ tag: style + "/" + entry, style, entry });
            return rows;
        }

        function test_everyEntryStartsAndSettles(data) {
            Theme.page_transition = data.style;
            const expected = perform(data.entry);
            compare(stage.transitionStyle, data.style);
            verify(stage.transitionActive);
            if (data.style !== "iris")
                compare(stage.pushSide, expected.side);
            if (data.style === "iris" && !expected.dragged)
                compare(stage.irisOrigin, expected.origin);
            if (data.style !== "iris")
                verify(stage.outgoingPage);
            verifyRest();
        }

        function test_backReversesDirection() {
            Theme.page_transition = "push";
            perform("tile");
            const forward = stage.pushDistance;
            verifyRest();
            perform("back");
            compare(Math.sign(stage.pushDistance), -Math.sign(forward));
            verifyRest();
        }

        function test_dragPushFollowsFingerAndFinishesFromOffset() {
            Theme.page_transition = "push";
            mousePress(stage, 670, 270);
            mouseMove(stage, 640, 270);
            mouseMove(stage, 600, 270);
            mouseMove(stage, 560, 270);
            verify(Shell.stage_offset_x < -50);
            compare(stage.dragX, Shell.stage_offset_x);
            const held = stage.dragX;
            mouseRelease(stage, 540, 270);
            compare(Shell.view, "scratchpad");
            compare(stage.transitionStyle, "push");
            const first = stage.dragX;
            verify(Math.abs(first - Math.round(held)) <= Math.abs(held) * 0.2 + 2, "no jump at release: " + held + " -> " + first);
            let last = Math.abs(first);
            for (let i = 0; i < 6; ++i) {
                wait(40);
                verify(Math.abs(stage.dragX) <= last + 0.001, "offset never grows again");
                last = Math.abs(stage.dragX);
            }
            verifyRest();
        }

        function test_dragIrisRubberBandThenTransition() {
            Theme.page_transition = "iris";
            mousePress(stage, 670, 270);
            for (const x of [650, 600, 520, 420, 300])
                mouseMove(stage, x, 270);
            verify(Shell.stage_offset_x < -100, "raw drag " + Shell.stage_offset_x);
            verify(Math.abs(stage.dragX) <= 24 && Math.abs(stage.dragX) > 0, "band " + stage.dragX);
            compare(stage.dragX, Math.round(stage.dragX));
            mouseRelease(stage, 280, 270);
            compare(Shell.view, "scratchpad");
            compare(stage.transitionStyle, "iris");
            verify(stage.releaseShift !== 0);
            verify(Math.abs(stage.dragX) <= 24);
            verifyRest();
        }

        function test_dragCancelSpringsBackWithoutTransition() {
            Theme.page_transition = "wipe";
            mousePress(stage, 670, 270);
            for (const x of [650, 640])
                mouseMove(stage, x, 270);
            verify(stage.dragX !== 0 && Math.abs(stage.dragX) <= 24);
            mouseRelease(stage, 640, 270);
            compare(Shell.view, "terminal");
            compare(Shell.stage_offset_x, 0);
            verifyRest();
        }

        function test_noneAndReduceMotionAreInstant_data() {
            const rows = [];
            for (const mode of ["none", "reduce"])
                for (const entry of entries)
                    rows.push({ tag: mode + "/" + entry, mode, entry });
            return rows;
        }

        function test_noneAndReduceMotionAreInstant(data) {
            if (data.mode === "none")
                Theme.page_transition = "push";
            Theme.page_transition = data.mode === "none" ? "none" : "wipe";
            Theme.reduce_motion = data.mode === "reduce";
            perform(data.entry);
            compare(stage.transitionStyle, "none");
            verify(!stage.transitionActive);
            compare(stage.outgoingPage, null);
            compare(stage.dragX, 0);
            verifyRest();
        }

        function test_openToPageAndNotLargeAreUnaffected() {
            Theme.page_transition = "push";
            Shell.mode = "still";
            Shell.navigate_to("settings"); // open-to-page: arrives from not-Large
            compare(Shell.mode, "large");
            compare(stage.transitionStyle, "none");
            verify(!stage.transitionActive);
            verifyRest();
            Shell.mode = "compact";
            Shell.view = "terminal";
            Shell.view = "settings";
            compare(stage.transitionStyle, "none");
            verifyRest();
        }

        function test_rapidMixedNavigationEndsClean() {
            failOnWarning(/Binding loop detected for property "currentSlot"/);
            Theme.page_transition_speed = 50;
            for (const style of ["iris", "push", "wipe"]) {
                Theme.page_transition = style;
                for (const entry of ["tile", "back", "next", "side", "prev", "link", "drag", "back"]) {
                    perform(entry);
                    wait(30);
                }
                verifyRest();
            }
        }
    }
}
