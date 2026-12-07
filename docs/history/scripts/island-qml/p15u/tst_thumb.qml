import QtQuick
import QtTest
import com.monolith.island 1.0
import "../views" as Views

Rectangle {
    id: root
    width: 600; height: 400
    color: Theme.is_light ? "#eff1f5" : "#394759"
    Views.AppScroll {
        id: stack
        x: 6; width: 388; height: 320
        Item { width: parent.width; height: 1600 }
    }
    TestCase {
        name: "AppScrollThumb"
        when: windowShown
        function test_thumb_data() { return [{tag: "dark", light: false}, {tag: "latte", light: true}]; }
        function test_thumb(data) {
            Theme.is_light = data.light;
            Theme.reduce_motion = false;
            const pane = stack.children.find(item => item.contentY !== undefined);
            verify(pane !== undefined);
            const bar = findChild(pane, "appScrollThumb");
            verify(bar !== null && bar !== undefined, "Missing overlay scrollbar");
            const ink = findChild(pane, "appScrollThumbInk");
            const innerWidth = pane.contentItem.children.find(item => item.implicitHeight === 1600).width;
            mouseMove(root, 100, 120);
            pane.contentY = 0;
            bar.reveal = 0;
            compare(ink.opacity, 0);
            grabImage(root).save("qml-" + data.tag + "-idle.png");
            mouseWheel(root, 100, 120, 0, -120, Qt.NoButton, Qt.NoModifier, 0);
            tryCompare(pane, "contentY", 54);
            compare(ink.width, 3);
            verify(ink.height >= 60 && ink.height <= 65, "Unexpected thumb size " + ink.height);
            compare(ink.opacity, .55);
            grabImage(root).save("qml-" + data.tag + "-wheel.png");
            mouseMove(root, 397, 40);
            tryCompare(bar, "expanded", true);
            compare(ink.width, 6);
            compare(ink.opacity, 1);
            grabImage(root).save("qml-" + data.tag + "-hover.png");
            mouseMove(root, 500, 150);
            tryCompare(bar, "expanded", false);
            const leave = Date.now();
            tryCompare(bar, "reveal", 0, 4700);
            console.log("P15U_THUMB " + data.tag + " fade=" + (Date.now() - leave) + "ms");
            grabImage(root).save("qml-" + data.tag + "-faded.png");
            compare(pane.contentItem.children.find(item => item.implicitHeight === 1600).width, innerWidth);
            pane.showThumb = false;
            tryCompare(bar, "visible", false);
            pane.showThumb = true;
        }
    }
}
