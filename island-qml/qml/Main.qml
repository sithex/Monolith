import QtQuick
import QtQuick.Window
import org.kde.layershell 1.0 as LayerShell
import com.monolith.island 1.0

Window {
    id: root

    readonly property bool isP3Test: Backend.test_mode === "p3-bridge" || Backend.test_mode === "p3-bridge-kwin"

    width: isP3Test ? 400 : Shell.viewport_w
    height: isP3Test ? 200 : Shell.viewport_h
    visible: true
    color: "transparent"
    flags: Qt.FramelessWindowHint

    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop
    LayerShell.Window.exclusionZone: -1

    Component.onCompleted: {
        if (!isP3Test) {
            Shell.report_viewport(root.width, root.height, Screen.devicePixelRatio);
            Shell.step(0.0);
        }
    }

    onWidthChanged: if (!isP3Test) Shell.report_viewport(root.width, root.height, Screen.devicePixelRatio)
    onHeightChanged: if (!isP3Test) Shell.report_viewport(root.width, root.height, Screen.devicePixelRatio)

    // P3 Bridge self-test fixture
    Loader {
        id: selfTestLoader
        anchors.fill: parent
        active: root.isP3Test
        source: "BridgeSelfTest.qml"
    }

    // Island shell container (active outside P3 self-test)
    Item {
        id: shellRoot
        anchors.fill: parent
        visible: !root.isP3Test
        focus: Shell.mode === "large"

        Keys.onEscapePressed: function(event) {
            if (Shell.mode === "large") {
                Shell.collapse();
                event.accepted = true;
            }
        }
        Keys.onLeftPressed: function(event) {
            if (Shell.mode === "large") {
                Shell.next_view(-1);
                event.accepted = true;
            }
        }
        Keys.onRightPressed: function(event) {
            if (Shell.mode === "large") {
                Shell.next_view(1);
                event.accepted = true;
            }
        }

        FrameAnimation {
            running: !root.isP3Test && Shell.animating
            onTriggered: Shell.step(frameTime)
        }

        SideControls {
            id: sideControls
        }

        IslandSurface {
            id: surface
        }

        Loader {
            active: Backend.test_mode === "p8-render"
            Component.onCompleted: if (active) setSource("views/P8ViewTest.qml", {surface: surface, noticeController: surface.notices})
        }

        ShellTest {
            id: shellTest
            visible: String(Backend.test_mode).indexOf("p4-") === 0
        }

        Loader {
            id: p7TestLoader
            active: String(Backend.test_mode).indexOf("p7-") === 0
            source: "views/P7Test.qml"
        }
    }
}
