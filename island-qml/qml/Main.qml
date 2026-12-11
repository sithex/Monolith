import QtQuick
import QtQuick.Window
import org.kde.layershell 1.0 as LayerShell
import com.monolith.island 1.0

Window {
    id: root

    readonly property bool isP3Test: Backend.test_mode === "p3-bridge" || Backend.test_mode === "p3-bridge-kwin"

    width: isP3Test ? 400 : Shell.viewport_w
    height: isP3Test ? 200 : Shell.viewport_h
    // Native code sets the layer-shell output and input region before the first map.
    visible: false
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

    // P12-T: root Hermes skin sync (Island.tsx:94, hermes-theme.ts:17-39). Enabled by hermesThemeSync;
    // 600 ms debounce, null (restore) for the Hermes-skin scheme and for turning sync off, identical
    // requests skipped. Not run in any test mode.
    QtObject {
        id: hermesSync
        property string sent: "\u0000"
        property bool wasEnabled: false
        readonly property bool enabled: Backend.test_mode === "" && Theme.hermes_theme_sync
        readonly property var payload: {
            if (!enabled || Theme.scheme_id === "skin")
                return null;
            const out = { name: "monolith" };
            const roles = { background: Theme.background, surface: Theme.surface, border: Theme.border,
                            dim: Theme.dim, text: Theme.text, primary: Theme.primary,
                            accent: Theme.accent, error: Theme.error };
            for (const key of Object.keys(roles)) {
                const value = String(roles[key]);
                if (!/^#[0-9a-f]{6}$/i.test(value))
                    return null;
                out[key] = value.toLowerCase();
            }
            return out;
        }
        readonly property string key: enabled ? JSON.stringify(payload) : "off"
        onKeyChanged: evaluate()
        Component.onCompleted: evaluate()
        function evaluate() {
            const turningOff = !enabled && wasEnabled;
            wasEnabled = enabled;
            if (!enabled && !turningOff)
                return;
            if (key === sent)
                return;
            timer.interval = turningOff ? 0 : 600;
            timer.restart();
        }
        property Timer timer: Timer {
            repeat: false
            onTriggered: {
                const k = hermesSync.key, p = hermesSync.payload;
                hermesSync.sent = k;
                Backend.invoke("hermes_theme_sync", JSON.stringify({ palette: p }));
            }
        }
    }

    // Native notch scheme (Tauri Island.tsx:93-94): the scheme's roles as a `Palette` (with
    // `name`), or null to follow the Hermes skin. Sent on start and on every change, including
    // custom colour edits; the native side applies the background/accent overrides itself.
    QtObject {
        id: notchSync
        property string sent: "\u0000"
        readonly property bool enabled: Backend.test_mode === ""
        readonly property var payload: {
            if (Theme.scheme_id === "skin")
                return null;
            const out = { name: "monolith" };
            const roles = { background: Theme.background, surface: Theme.surface, border: Theme.border,
                            dim: Theme.dim, text: Theme.text, primary: Theme.primary,
                            accent: Theme.accent, error: Theme.error };
            for (const key of Object.keys(roles)) {
                const value = String(roles[key]);
                if (!/^#[0-9a-f]{6}$/i.test(value))
                    return null;
                out[key] = value.toLowerCase();
            }
            return out;
        }
        readonly property string key: JSON.stringify(payload)
        onKeyChanged: send()
        Component.onCompleted: send()
        function send() {
            if (!enabled || key === sent)
                return;
            sent = key;
            Backend.invoke("notch_scheme_set", JSON.stringify({ palette: payload }));
        }
    }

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

        // Request frames only while the shell is moving. Advance at the window's
        // pre-sync boundary, including its first dirty frame: FrameAnimation's
        // first frameTime is relative to its own (later) startup, not the input.
        FrameAnimation {
            id: morphDriver
            running: !root.isP3Test && Shell.animating && !root.parityManual
        }
        Connections {
            target: root
            enabled: morphDriver.running
            function onAfterAnimating() { Shell.step(0.0); }
        }
        Connections {
            target: Shell
            enabled: Backend.test_mode === "p15f-probe"
            function onAnimatingChanged() {
                if (!Shell.animating)
                    console.log("P15F_PERF mode=" + Shell.mode + " " + Shell.perf_counters_json());
            }
        }

        SideControls {
            id: sideControls
            viewData: surface.viewData
            onFailed: error => surface.notices.fail(error)
        }

        EdgeStrip {
            id: edgeStrip
            armed: !root.isP3Test && Shell.edge_strip_active
            stripX: Shell.edge_strip_x
            stripW: Shell.edge_strip_w
            onOpened: Shell.dispatch_intent(JSON.stringify({ type: "edgeOpen" }))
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

        // ShellTest.qml / views/P7Test.qml are test screens: a release build without the
        // `test-probes` feature does not contain them, so only resolve the source when the
        // test mode asks for it (same pattern as P11SProbe/ParityCapture below).
        Loader {
            id: shellTestLoader
            active: String(Backend.test_mode).indexOf("p4-") === 0
            source: active ? "ShellTest.qml" : ""
        }

        Loader {
            id: p7TestLoader
            active: String(Backend.test_mode).indexOf("p7-") === 0
            source: active ? "views/P7Test.qml" : ""
        }
    }
}
