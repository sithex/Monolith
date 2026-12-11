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
            Views.ViewData { id: data }
            Island.ViewPager {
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

        function init() {
            Theme.reduce_motion = false;
            Theme.animation_speed = 100;
            Shell.mode = "large";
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

        function test_sideClick() {
            click("settings");
            verify(!slot("terminal").visible && slot("settings").visible);
            comparePose(0, 24);
            tryVerify(() => stage.opacity > 0 && stage.opacity < 1);
            const y = stage.mapToItem(stage.parent, 0, 0).y;
            verify(Number.isInteger(y) && y >= 0 && y <= 24);
            tryCompare(stage, "opacity", 1);
            comparePose(1, 0);
        }

        function test_reduceMotion() {
            Theme.reduce_motion = true;
            click("settings");
            comparePose(1, 0);
        }

        function test_openWithPage() {
            Shell.mode = "still";
            Shell.run_side_action('{"type":"settings"}');
            compare(Shell.mode, "large");
            compare(Shell.view, "settings");
            comparePose(1, 0);
        }

        function test_nonSideNavigation() {
            // Shell publishes a new view without the side-action marker on
            // swipe, arrow paging and Back.
            click("settings");
            tryVerify(() => stage.opacity > 0 && stage.opacity < 1);
            Shell.stage_offset_x = -24;
            Shell.view = "scratchpad";
            Shell.stage_offset_x = 0;
            comparePose(1, 0);
            Shell.view = "settings";
            comparePose(1, 0);
        }

        function test_swipe() {
            mouseDrag(stage, 670, 270, -130, 0, Qt.LeftButton);
            compare(Shell.view, "scratchpad");
            comparePose(1, 0);
        }

        function test_rapidSwitch() {
            click("settings");
            tryVerify(() => stage.opacity > 0 && stage.opacity < 1);
            click("scratchpad");
            const viewHost = stage.children.find(child => child instanceof Views.ViewHost);
            verify(!slot("settings").visible && viewHost.visible && viewHost.pageReady);
            comparePose(0, 24);
            click("settings");
            verify(!viewHost.visible && slot("settings").visible);
            comparePose(0, 24);
            tryCompare(stage, "opacity", 1);
            comparePose(1, 0);
        }

        function test_asyncPageWaitsForVisibility() {
            const page = slot("settings");
            page.asynchronous = true;
            stage.visible = false;
            click("settings");
            compare(page.status, Loader.Loading);
            comparePose(0, 24);
            tryCompare(page, "status", Loader.Ready);
            comparePose(0, 24);
            stage.visible = true;
            comparePose(0, 24);
            tryVerify(() => stage.opacity > 0 && stage.opacity < 1);
            tryCompare(stage, "opacity", 1);
            comparePose(1, 0);
        }
    }
}
