pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../.." as Island
import "../../views" as Views

Item {
    id: host
    width: 860
    height: 640

    Component {
        id: fixture
        Item {
            property alias pager: pager
            Views.ViewData { id: data }
            Island.ViewPager {
                id: pager
                width: 760
                height: parent.height
                outerChrome: 0
                viewData: data
            }
            Island.SideControls { viewData: data }
        }
    }

    TestCase {
        name: "SidePageEntrance"
        when: windowShown
        property Item scene
        property Item stage
        property real baseOpacity: 0.6

        function init() {
            Theme.reduce_motion = false;
            Theme.animation_speed = 100;
            Shell.mode = "large";
            Shell.animating = false;
            Shell.is_home = true;
            Shell.view = "terminal";
            Shell.side_buttons_json = JSON.stringify([
                { actionJson: '{"type":"settings"}', icon: "settings", x: 770, y: 70, opacity: 1, interactive: true },
                { actionJson: '{"type":"openApp","view":"scratchpad"}', icon: "scratchpad", x: 770, y: 120, opacity: 1, interactive: true }
            ]);
            scene = createTemporaryObject(fixture, host, { width: host.width, height: host.height });
            verify(scene);
            stage = findChild(scene, "pageStage");
            verify(stage);
            verify(waitForItemPolished(stage));
        }

        function cleanup() {
            Shell.side_buttons_json = "[]";
            Shell.view = "launcher";
            Theme.reduce_motion = true;
        }

        function slot(view) {
            return stage.children.find(child => child.viewName === view);
        }

        function click(view) {
            const button = findChild(scene, "side-" + view);
            verify(button && button.enabled);
            mouseClick(button);
            compare(Shell.view, view);
        }

        function comparePose(opacity, y) {
            compare(stage.opacity, opacity);
            compare(stage.mapToItem(stage.parent, 0, 0).y, y);
        }

        function offset() {
            return stage.mapToItem(stage.parent, 0, 0).y;
        }

        function cards() {
            return slot("settings").item.sideEntranceSections().map(group => group[group.length - 1]);
        }

        function verifyRest(items) {
            comparePose(1, 0);
            verify(!stage.entranceActive);
            for (const card of items)
                compare(card.opacity, 1);
        }

        function test_sideClick() {
            Theme.animation_speed = 50;
            click("settings");
            verify(!slot("terminal").visible && slot("settings").visible);
            comparePose(0, 12);
            const sections = cards();
            verify(sections.length >= 3);
            tryVerify(() => sections[0].opacity > 0 && sections[1].opacity === 0);
            compare(stage.opacity, 1);
            let previous = 12;
            while (stage.entranceActive) {
                const y = offset();
                verify(Number.isInteger(y) && y >= 0 && y <= previous);
                previous = y;
                wait(10);
            }
            verifyRest(sections);
        }

        function test_restoreBoundOpacity() {
            Shell.view = "settings";
            const card = cards()[0];
            baseOpacity = 0.6;
            card.opacity = Qt.binding(() => baseOpacity);
            Shell.view = "terminal";
            click("settings");
            tryVerify(() => card.opacity > 0 && card.opacity < 0.6);
            tryVerify(() => !stage.entranceActive);
            compare(card.opacity, 0.6);
            baseOpacity = 0.35;
            compare(card.opacity, 0.35);
        }

        function test_reduceMotion() {
            Theme.reduce_motion = true;
            click("settings");
            verifyRest(cards());
        }

        function test_reduceMotionDuringStagger() {
            click("settings");
            const sections = cards();
            tryVerify(() => sections[0].opacity > 0 && sections[0].opacity < 1);
            Theme.reduce_motion = true;
            verifyRest(sections);
        }

        function test_openWithPage() {
            Shell.mode = "still";
            Shell.run_side_action('{"type":"settings"}');
            compare(Shell.mode, "large");
            compare(Shell.view, "settings");
            verifyRest(cards());
        }

        function test_doesNotWaitForResizeOrHideTitle() {
            Shell.animating = true;
            const started = Date.now();
            click("settings");
            const sections = cards();
            tryVerify(() => sections[0].opacity > 0, 100);
            verify(Shell.animating);
            const title = findChild(scene, "pageTitle");
            verify(title && title.opacity >= 0.25);
            tryVerify(() => !stage.entranceActive, 400);
            verify(Date.now() - started < 400, "entrance must finish quickly");
            Shell.animating = false;
            verifyRest(sections);
        }

        function test_everyVisitAnimates() {
            for (let round = 0; round < 3; ++round) {
                click("settings");
                verify(stage.entranceActive, "settings visit " + round);
                const sections = cards();
                tryVerify(() => sections[0].opacity > 0 && sections[0].opacity < 1, 1000, "settings stagger " + round);
                tryVerify(() => !stage.entranceActive);
                verifyRest(sections);
                click("scratchpad");
                verify(stage.entranceActive, "scratchpad visit " + round);
                tryVerify(() => !stage.entranceActive);
                verifyRest([]);
            }
        }

        function test_swipeAndArrow() {
            mouseDrag(stage, 670, 270, -130, 0, Qt.LeftButton);
            compare(Shell.view, "scratchpad");
            verifyRest([]);
            Shell.view = "settings";
            verifyRest(cards());
        }

        function test_backCancelsStagger() {
            click("settings");
            const sections = cards();
            tryVerify(() => sections[0].opacity > 0 && sections[0].opacity < 1);
            Shell.is_home = false;
            const back = findChild(scene, "pageBack");
            verify(back && back.visible);
            mouseClick(back);
            compare(Shell.view, "terminal");
            verifyRest(sections);
        }

        function test_rapidSwitch() {
            click("settings");
            const sections = cards();
            tryVerify(() => sections[0].opacity > 0 && sections[0].opacity < 1);
            click("scratchpad");
            const viewHost = stage.children.find(child => child instanceof Views.ViewHost);
            verify(!slot("settings").visible && viewHost.visible && viewHost.pageReady);
            for (const card of sections)
                compare(card.opacity, 1);
            comparePose(0, 12);
            click("settings");
            verify(!viewHost.visible && slot("settings").visible);
            comparePose(0, 12);
            tryVerify(() => !stage.entranceActive);
            verifyRest(cards());
        }

        function test_asyncPageWaitsForVisibilityNotSettle() {
            const page = slot("settings");
            page.asynchronous = true;
            stage.visible = false;
            Shell.animating = true;
            click("settings");
            compare(page.status, Loader.Loading);
            comparePose(0, 12);
            tryCompare(page, "status", Loader.Ready);
            comparePose(0, 12);
            stage.visible = true;
            // Starts as soon as the page is visible, while the island is still resizing.
            tryVerify(() => stage.opacity === 1 && stage.entranceActive);
            verify(Shell.animating);
            Shell.animating = false;
            tryVerify(() => !stage.entranceActive);
            verifyRest(cards());
        }
    }
}
