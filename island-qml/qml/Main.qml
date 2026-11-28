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

    // P9a parity capture: `--test-mode p8-render` plus `parity-plan.json` in the app's cwd (read through
    // /proc/self/cwd, needs QML_XHR_ALLOW_FILE_READ=1) selects ParityCapture instead of P8ViewTest.
    // Without the file nothing changes. While parityManual, the capture steps the shell with a fixed dt
    // instead of FrameAnimation.
    property bool parityManual: false
    readonly property var parityPlan: {
        if (Backend.test_mode !== "p8-render")
            return null;
        try {
            const xhr = new XMLHttpRequest();
            xhr.open("GET", "file:///proc/self/cwd/parity-plan.json", false);
            xhr.send();
            return xhr.responseText ? JSON.parse(xhr.responseText) : null;
        } catch (e) {
            return null;
        }
    }

    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop
    LayerShell.Window.exclusionZone: -1

    Component.onCompleted: {
        if (!isP3Test) {
            Shell.report_viewport(root.width, root.height, Screen.devicePixelRatio);
            Shell.step(0.0);
        }
    }

    Timer {
        id: startupTrimTimer
        interval: 1500
        repeat: false
        running: !root.isP3Test && Shell.mode === "still"
        onTriggered: {
            if (Shell.mode === "still")
                Shell.release_caches();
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
            running: !root.isP3Test && Shell.animating && !root.parityManual
            onTriggered: Shell.step(frameTime)
        }

        SideControls {
            id: sideControls
            viewData: surface.viewData
            onFailed: error => surface.notices.fail(error)
        }

        IslandSurface {
            id: surface
            forceViewPager: Backend.test_mode === "p8-render" && root.parityPlan === null
        }

        Loader {
            active: Backend.test_mode === "p8-render" && root.parityPlan === null
            Component.onCompleted: if (active) setSource("views/P8ViewTest.qml", {surface: surface, noticeController: surface.notices})
        }

        Loader {
            active: Backend.test_mode === "p8-render" && root.parityPlan !== null
            Component.onCompleted: if (active) setSource("ParityCapture.qml", {surface: surface, noticeController: surface.notices, win: root, plan: root.parityPlan})
        }

        // Lane S property probe; loaded only in an explicitly isolated test run.
        Loader {
            active: Backend.test_mode === "p11s-probe"
            Component.onCompleted: if (active) setSource("P11SProbe.qml", { surface: surface, sides: sideControls, win: root })
        }

        Loader {
            active: Backend.test_mode === "p12s-probe"
            Component.onCompleted: if (active) setSource("P12SProbe.qml", { sides: sideControls, win: root })
        }

        Loader {
            active: Backend.test_mode === "p12s-edge"
            Component.onCompleted: if (active) setSource("P12SEdge.qml", { win: root })
        }

        Loader {
            id: shellTestLoader
            active: String(Backend.test_mode).indexOf("p4-") === 0
            source: "ShellTest.qml"
        }

        Loader {
            id: p7TestLoader
            active: String(Backend.test_mode).indexOf("p7-") === 0
            source: "views/P7Test.qml"
        }
    }
}
