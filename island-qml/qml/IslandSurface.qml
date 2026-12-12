pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import com.monolith.island 1.0
import "notices" as N
import "views"

Item {
    id: root
    property bool forceViewPager: false
    // Only ParityCapture writes this, so both the spring and the reveal can
    // be sampled at the same fixed time instead of mixing two clocks.
    property real captureMorphMs: -1

    function revealEase(t: real): real {
        if (t <= 0 || t >= 1)
            return Math.max(0, Math.min(1, t));
        // CSS cubic-bezier(.23, 1, .32, 1): invert x before reading y.
        let low = 0, high = 1;
        for (let i = 0; i < 12; ++i) {
            const p = (low + high) / 2, q = 1 - p;
            if (3 * q * q * p * .23 + 3 * q * p * p * .32 + p * p * p < t)
                low = p;
            else
                high = p;
        }
        return 1 - Math.pow(1 - (low + high) / 2, 3);
    }
    property var savedSettingsState: ({ currentTab: "general", query: "", contentY: 0, recentColors: [] })
    property var savedCalendarState: ({ contentY: 0 })
    property var savedQuickInfoState: ({ contentY: 0 })

    // Colour-scheme wipe state ("idle" | "freezing" | "waiting_theme" | "wiping")
    property string wipeState: "idle"
    property string wipePendingScheme: ""
    property string wipeOldSignature: ""
    property color wipeOldBorder: "transparent"
    property var wipeGrabResult: null
    property real wipeGrabW: 0
    property real wipeGrabH: 0
    property real wipeProgress: 1.0
    property int wipeRequestToken: 0
    readonly property bool wipeActive: wipeState === "waiting_theme" || wipeState === "wiping"
    // Set by the loaded snapshot itself (no type cast: `item as WipeFrozenResources` came
    // back null in the live build, so the wipe layer never turned on).
    property var wipeFrozenSource: null
    readonly property bool wipeLayerReady: wipeActive && wipeFrozenSource !== null
    readonly property real wipeSpeed: Math.max(10, Math.min(200, Theme.page_transition_speed))
    readonly property int wipeDuration: Math.round(45000 / wipeSpeed)
    readonly property real wipeEdgePx: {
        if (!wipeActive)
            return width;
        const pxScale = Math.max(1, dpr);
        return Math.max(0, Math.min(width, Math.round(wipeProgress * width * pxScale) / pxScale));
    }

    function themeColorSignature(): string {
        return [
            Theme.is_light,
            String(Theme.background),
            String(Theme.surface),
            String(Theme.raised),
            String(Theme.border),
            String(Theme.dim),
            String(Theme.text),
            String(Theme.primary),
            String(Theme.accent),
            String(Theme.error),
            String(Theme.island_border),
            String(Theme.notch_text),
            String(Theme.v_fill),
            String(Theme.v_fill_hi),
            String(Theme.v_fill_soft),
            String(Theme.v_stroke),
            String(Theme.v_stroke_hi),
            String(Theme.v_hover),
            String(Theme.v_track),
            String(Theme.text_secondary),
            String(Theme.text_hint),
            Theme.translucent,
            Number(Theme.glass_strength).toFixed(4),
            String(Theme.panel_clock_color),
            Theme.notch_border_enabled,
            String(Theme.notch_border_color),
            Number(Theme.notch_border_opacity).toFixed(4),
            Number(Theme.notch_border_width).toFixed(4)
        ].join("|");
    }

    function wipeLog(what: string) {
        console.info("THEME_WIPE " + what + " state=" + wipeState + " scheme=" + Theme.scheme_id
            + " pending=" + wipePendingScheme + " frozen=" + (wipeFrozenSource !== null));
    }

    function finishWipe() {
        if (wipeState !== "idle")
            wipeLog("finish");
        themeWipeAnim.stop();
        wipeArrivalTimeout.stop();
        wipeGrabTimeout.stop();
        wipeRequestToken += 1;
        wipeState = "idle";
        wipePendingScheme = "";
        wipeOldSignature = "";
        wipeOldBorder = "transparent";
        wipeGrabResult = null;
        wipeFrozenSource = null;
        wipeGrabW = 0;
        wipeGrabH = 0;
        wipeProgress = 1.0;
    }

    function cancelWipe(applyPending: bool) {
        const pending = wipePendingScheme;
        const wasFreezing = wipeState === "freezing";
        finishWipe();
        if (applyPending && wasFreezing && pending !== "")
            Shell.notify_scheme_wipe_ready(pending);
    }

    function startSchemeWipe(schemeId: string) {
        const id = String(schemeId || "");
        if (Theme.reduce_motion || Shell.mode !== "large") {
            cancelWipe(false);
            Shell.notify_scheme_wipe_ready(id);
            return;
        }
        if (wipeState === "idle" && id === Theme.scheme_id) {
            Shell.notify_scheme_wipe_ready(id);
            return;
        }
        if (wipeState !== "idle")
            finishWipe();
        if (liveSurface.width <= 0 || liveSurface.height <= 0 || !visible) {
            Shell.notify_scheme_wipe_ready(id);
            return;
        }
        wipeRequestToken += 1;
        const token = wipeRequestToken;
        wipePendingScheme = id;
        wipeState = "freezing";
        wipeLog("start");
        wipeGrabTimeout.restart();
        const pxScale = Math.max(1, dpr);
        const grabW = Math.max(1, Math.round(liveSurface.width * pxScale));
        const grabH = Math.max(1, Math.round(liveSurface.height * pxScale));
        const started = liveSurface.grabToImage(function(result) {
            if (token !== root.wipeRequestToken || root.wipeState !== "freezing")
                return;
            wipeGrabTimeout.stop();
            if (!result || Theme.reduce_motion || Shell.mode !== "large") {
                root.cancelWipe(true);
                return;
            }
            root.wipeGrabResult = result;
            root.wipeGrabW = liveSurface.width;
            root.wipeGrabH = liveSurface.height;
            root.wipeOldSignature = root.themeColorSignature();
            root.wipeOldBorder = Theme.island_border;
            root.wipeProgress = 0;
            root.wipeState = "waiting_theme";
            root.wipeLog("grabbed");
            wipeArrivalTimeout.restart();
            Shell.notify_scheme_wipe_ready(root.wipePendingScheme);
        }, Qt.size(grabW, grabH));
        if (!started)
            cancelWipe(true);
    }

    function handleThemeSynced() {
        if (wipeState !== "waiting_theme")
            return;
        if (Theme.scheme_id !== wipePendingScheme)
            return;
        wipeArrivalTimeout.stop();
        if (Theme.reduce_motion || Shell.mode !== "large") {
            finishWipe();
            return;
        }
        if (themeColorSignature() === wipeOldSignature) {
            wipeLog("same-colours");
            finishWipe();
            return;
        }
        wipeState = "wiping";
        wipeLog("wiping");
        themeWipeAnim.restart();
    }

    Component.onCompleted: Shell.register_scheme_wipe_host(true)
    Component.onDestruction: {
        cancelWipe(false);
        Shell.register_scheme_wipe_host(false);
    }

    Connections {
        target: Shell
        function onScheme_wipe_requested(schemeId) {
            root.startSchemeWipe(schemeId);
        }
        function onModeChanged() {
            if (Shell.mode !== "large" && root.wipeState !== "idle")
                root.cancelWipe(true);
        }
    }

    Connections {
        target: Theme
        function onReduce_motionChanged() {
            if (Theme.reduce_motion && root.wipeState !== "idle")
                root.cancelWipe(true);
        }
        function onTheme_synced() {
            root.handleThemeSynced();
        }
    }

    NumberAnimation {
        id: themeWipeAnim
        target: root
        property: "wipeProgress"
        from: 0
        to: 1
        duration: root.wipeDuration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.42, 0, 0.58, 1, 1, 1]
        onFinished: root.finishWipe()
    }

    Timer {
        id: wipeArrivalTimeout
        interval: 500
        repeat: false
        onTriggered: {
            if (root.wipeState === "waiting_theme") {
                root.wipeLog("theme-timeout");
                root.finishWipe();
            }
        }
    }

    // The snapshot callback can fail to arrive (e.g. its result is collected first); never
    // leave the picked scheme waiting behind it.
    Timer {
        id: wipeGrabTimeout
        interval: 400
        repeat: false
        onTriggered: {
            if (root.wipeState === "freezing") {
                root.wipeLog("grab-timeout");
                root.cancelWipe(true);
            }
        }
    }

    component WipeFrozenResources: Item {
        property alias frozenSource: frozenSnapSource
        width: root.wipeGrabW
        height: root.wipeGrabH

        Image {
            id: frozenSnapImage
            objectName: "themeWipeFrozenImage"
            visible: false
            width: root.wipeGrabW
            height: root.wipeGrabH
            asynchronous: false
            cache: false
            smooth: false
            source: root.wipeGrabResult ? root.wipeGrabResult.url : ""
            onStatusChanged: if (status === Image.Ready) frozenSnapSource.scheduleUpdate()
        }

        ShaderEffectSource {
            id: frozenSnapSource
            objectName: "themeWipeFrozenSource"
            visible: false
            sourceItem: frozenSnapImage
            textureSize: Qt.size(
                Math.max(1, Math.round(root.wipeGrabW * root.dpr)),
                Math.max(1, Math.round(root.wipeGrabH * root.dpr))
            )
            live: false
            hideSource: false
            smooth: false
            Component.onCompleted: {
                if (frozenSnapImage.status === Image.Ready)
                    scheduleUpdate();
                root.wipeFrozenSource = frozenSnapSource;
            }
            Component.onDestruction: {
                if (root.wipeFrozenSource === frozenSnapSource)
                    root.wipeFrozenSource = null;
            }
        }
    }

    Loader {
        id: wipeResourcesLoader
        objectName: "themeWipeResourcesLoader"
        active: root.wipeActive
        visible: true
        width: 0
        height: 0
        sourceComponent: Component { WipeFrozenResources {} }
    }

    Component {
        id: themeWipeEffectComp
        ShaderEffect {
            objectName: "themeWipeEffect"
            property var source
            property var frozen: root.wipeFrozenSource
            readonly property vector2d sizeRatio: Qt.vector2d(
                liveSurface.width / Math.max(1, root.wipeGrabW),
                liveSurface.height / Math.max(1, root.wipeGrabH)
            )
            readonly property real edgeNorm: root.wipeEdgePx / Math.max(1, liveSurface.width)
            fragmentShader: "theme-wipe.frag.qsb"
        }
    }

    // P12-T: the Hermes terminal outlives the pager's release timers, like Tauri's always-mounted
    // TerminalView (TerminalView.tsx:19-20,63-81): rebuilding the emulator from raw PTY replay
    // at another grid corrupts cursor-relative TUI output. Loaded on first demand only; while
    // detached it sits invisible under this holder, and is adopted by the pager's terminal slot.
    QtObject {
        id: terminalKeeper
        property bool wanted: false
        property Item slot: null
        function demand() { wanted = true; }
        function attach(target: Item) {
            slot = target;
            if (terminalLoader.item) (terminalLoader.item as Item).parent = target;
        }
        function detach() {
            slot = null;
            if (terminalLoader.item) (terminalLoader.item as Item).parent = terminalLoader;
        }
    }
    Loader {
        id: terminalLoader
        objectName: "terminalKeeperLoader"
        visible: false
        active: terminalKeeper.wanted
        sourceComponent: Component { TerminalView {} }
        onLoaded: if (terminalKeeper.slot) (item as Item).parent = terminalKeeper.slot
    }

    // P6 (lane B): shared latest-value state for the view pages
    ViewData {
        id: p6Data
    }
    Loader {
        id: p6TestLoader
        // P6Test is a test-only screen: a release build without `test-probes` does not contain
        // it, so it must not be named as a type here (that made IslandSurface fail to load).
        // Resolve the URL only in the p6-render test mode, passing the required `viewData` as
        // an initial property.
        active: Backend.test_mode === "p6-render"
        Component.onCompleted: if (active) setSource("views/P6Test.qml", { viewData: p6Data })
    }
    // The palette loads on demand and can arrive after the driver: keep following its item.
    Binding {
        target: p6TestLoader.item
        property: "commandPalette"
        value: p6PaletteLoader.item
        when: !!p6TestLoader.item
    }

    readonly property alias viewData: p6Data
    readonly property alias notices: noticeState
    N.NoticeController {
        id: noticeState
    }

    x: Shell.panel_x
    y: Shell.panel_y
    width: Shell.panel_w
    height: Shell.panel_h
    visible: !(Shell.panel_anchor && Shell.mode === "still" && Shell.arrived)
    opacity: Shell.hand_off_fade

    // Align the mask and body render targets during the animated open.
    // Otherwise their fractional bounds make the compositor repeatedly resample
    // text edges between sharp and soft, including the terminal's painted texture.
    readonly property bool alignBody: viewPagerLoader.animatedOpening
        || (Shell.view === "settings" && viewPagerLoader.morphing)
    readonly property real dpr: Screen.devicePixelRatio
    readonly property real leftPad: alignBody ? x - Math.floor(x * dpr) / dpr : 0
    readonly property real topPad: alignBody ? y - Math.floor(y * dpr) / dpr : 0
    readonly property real maskWidth: alignBody
        ? (Math.ceil((x + width) * dpr) - Math.floor(x * dpr)) / dpr : width
    readonly property real maskHeight: alignBody
        ? (Math.ceil((y + height) * dpr) - Math.floor(y * dpr)) / dpr : height

    // Offscreen rounded rectangle mask used by MultiEffect during morph and open
    Item {
        id: surfaceMask
        width: root.maskWidth
        height: root.maskHeight
        visible: false
        layer.enabled: true
        layer.smooth: true

        Rectangle {
            x: root.leftPad
            y: root.topPad
            width: root.width
            height: root.height
            radius: Shell.radius
            color: "#ffffff"
        }
    }

    // surface.css:29,31: two outer box shadows, cut out under the glass.
    // The 1.2 blur factor compensates for Qt's shorter non-Gaussian falloff.
    Item {
        id: outerShadow
        readonly property int pad: 56
        x: -pad
        y: -pad
        width: root.width + 2 * pad
        height: root.height + 2 * pad
        z: -2
        visible: !Shell.is_notching
        layer.enabled: visible
        layer.effect: MultiEffect {
            maskEnabled: true
            maskInverted: true
            maskSource: shadowMask
        }
        RectangularShadow {
            x: outerShadow.pad
            y: outerShadow.pad
            width: root.width
            height: root.height
            radius: Shell.radius
            blur: 28.8
            color: Qt.rgba(0, 0, 0, .30)
        }
        RectangularShadow {
            x: outerShadow.pad
            y: outerShadow.pad
            width: root.width
            height: root.height
            radius: Shell.radius
            offset: Qt.vector2d(0, 10)
            blur: 43.2
            color: Qt.rgba(0, 0, 0, .42)
        }
        Item {
            id: shadowMask
            anchors.fill: parent
            visible: false
            layer.enabled: outerShadow.visible
            Rectangle {
                // Inset by the 1px hairline: cutting the shadow with the full AA silhouette left
                // un-shadowed backdrop pixels in a light dotted line just outside the edge.
                x: outerShadow.pad + 1
                y: outerShadow.pad + 1
                width: root.width - 2
                height: root.height - 2
                radius: Math.max(0, Shell.radius - 1)
                color: "white"
            }
        }
    }

    // Native notch silhouette while morphing near top panel
    Shape {
        id: notchSkin
        anchors.fill: parent
        visible: Shell.is_notching
        z: -1
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            readonly property real notchCut: Theme.translucent && Shell.mode !== "still"
                ? (1.0 - Shell.notch_progress) * Shell.glass_open * Theme.glass_strength
                : 0
            function notchShade(fraction: real): color {
                var p = Shell.notch_progress;
                var a = Qt.color(Theme.background);
                var b = Qt.color(Theme.panel_clock_color);
                return Qt.rgba(
                    a.r * (1.0 - p) + b.r * p,
                    a.g * (1.0 - p) + b.g * p,
                    a.b * (1.0 - p) + b.b * p,
                    1.0 - fraction * notchCut
                );
            }
            fillGradient: LinearGradient {
                x1: 0
                y1: 0
                x2: 0
                y2: 146
                GradientStop { position: 0.0; color: notchPath.notchShade(0.0) }
                GradientStop { position: 26 / 146; color: notchPath.notchShade(0.0) }
                GradientStop { position: 38 / 146; color: notchPath.notchShade(0.028) }
                GradientStop { position: 50 / 146; color: notchPath.notchShade(0.104) }
                GradientStop { position: 62 / 146; color: notchPath.notchShade(0.216) }
                GradientStop { position: 74 / 146; color: notchPath.notchShade(0.352) }
                GradientStop { position: 86 / 146; color: notchPath.notchShade(0.5) }
                GradientStop { position: 98 / 146; color: notchPath.notchShade(0.648) }
                GradientStop { position: 110 / 146; color: notchPath.notchShade(0.784) }
                GradientStop { position: 122 / 146; color: notchPath.notchShade(0.896) }
                GradientStop { position: 134 / 146; color: notchPath.notchShade(0.972) }
                GradientStop { position: 1.0; color: notchPath.notchShade(1.0) }
            }
            id: notchPath
            strokeColor: {
                const ink = Qt.color(Theme.notch_border_color);
                return Theme.notch_border_enabled
                    ? Qt.rgba(ink.r, ink.g, ink.b, Theme.notch_border_opacity * Shell.notch_progress)
                    : "transparent";
            }
            strokeWidth: Theme.notch_border_enabled ? Theme.notch_border_width : 0
            PathSvg {
                path: Shell.notch_path || ""
            }
        }
    }

    // Rounded-clipped body (MultiEffect guarantees pixel-exact corner clipping at all morph heights)
    Item {
        id: clippedBody
        x: -root.leftPad
        y: -root.topPad
        width: root.maskWidth
        height: root.maskHeight
        layer.enabled: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: surfaceMask
            // A hard 0.5 cut turned the AA ramp of the mask into a one-bit edge: dotted corners and
            // a stair-stepped edge while the island grows. A soft ramp around 0.6 keeps the
            // clip inside the hairline ring drawn above (measured in p12s edge tests).
            maskThresholdMin: 0.6
            maskSpreadAtMin: 0.4
        }

    }

    // Restore the original local geometry for layout, drawing and hit testing.
    Item {
        id: bodyHost
        parent: clippedBody
        x: root.leftPad
        y: root.topPad
        width: root.width
        height: root.height

        // Track containment on the common parent, not on a sibling beneath the
        // controls. In particular, moving over Mute must not count as leaving
        // the island when the final popup is replaced by its Undo row.
        HoverHandler {
            onHoveredChanged: Shell.set_pointer_inside(hovered)
        }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            propagateComposedEvents: true
            onClicked: function(mouse) {
                if (Shell.mode !== "large") {
                    Shell.pin_island();
                } else {
                    mouse.accepted = false;
                }
            }
        }

        Item {
            id: liveSurface
            objectName: "themeWipeLiveSurface"
            anchors.fill: parent
            layer.enabled: root.wipeLayerReady
            layer.smooth: false
            layer.effect: root.wipeLayerReady ? themeWipeEffectComp : null

        // surface.css: a border-box ramp from 26 to 146 px on both skins.
        // The mask crops short surfaces; never compress the gradient to fit.
        Rectangle {
            id: glassBody
            width: parent.width
            height: Math.max(146, parent.height)
            visible: !Shell.is_notching
            readonly property color base: Qt.color(Theme.background)
            readonly property real cut: Theme.translucent && Shell.mode !== "still"
                ? Shell.glass_open * Theme.glass_strength : 0
            function shade(fraction: real): color {
                return Qt.rgba(base.r, base.g, base.b, 1 - fraction * cut);
            }
            gradient: Gradient {
                GradientStop { position: 0; color: glassBody.base }
                GradientStop { position: 26 / glassBody.height; color: glassBody.base }
                GradientStop { position: 38 / glassBody.height; color: glassBody.shade(0.028) }
                GradientStop { position: 50 / glassBody.height; color: glassBody.shade(0.104) }
                GradientStop { position: 62 / glassBody.height; color: glassBody.shade(0.216) }
                GradientStop { position: 74 / glassBody.height; color: glassBody.shade(0.352) }
                GradientStop { position: 86 / glassBody.height; color: glassBody.shade(0.5) }
                GradientStop { position: 98 / glassBody.height; color: glassBody.shade(0.648) }
                GradientStop { position: 110 / glassBody.height; color: glassBody.shade(0.784) }
                GradientStop { position: 122 / glassBody.height; color: glassBody.shade(0.896) }
                GradientStop { position: 134 / glassBody.height; color: glassBody.shade(0.972) }
                GradientStop { position: 146 / glassBody.height; color: glassBody.shade(1) }
                GradientStop { position: 1; color: glassBody.shade(1) }
            }
        }

        // Content wrapper
        Item {
            id: contentWrap
            anchors.fill: parent

            Topline {
                id: topline
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.topMargin: Shell.has_native_pill ? 0 : 1
            }

            readonly property bool approvalHover: !!(p6Data.approval && (p6Data.approval.prompt || p6Data.approval.waitingUnknown))
            readonly property bool notificationHover: Shell.hover_cause !== "alert" && (p6Data.shownPopups.length > 0 || !!noticeState.mutedNotice)
            property bool noticeExiting: false
            readonly property bool hoverNoticeActive: approvalHover || notificationHover || noticeExiting
            function reportPlainHover(): void {
                // approval-model.ts: the ordinary preview is 360 × (42 + 64 + 10).
                if (!hoverNoticeActive)
                    Shell.report_hover_size(360, 116);
            }
            Component.onCompleted: Qt.callLater(reportPlainHover)
            onHoverNoticeActiveChanged: Qt.callLater(reportPlainHover)

            // P6 (lane B): approval notice / notification popup in the hover surface (lazy)
            Loader {
                id: hoverNoticeLoader
                active: (Shell.mode === "hover" && contentWrap.hoverNoticeActive) || Backend.test_mode === "p6-render"
                visible: Shell.mode === "hover" && contentWrap.hoverNoticeActive
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: contentWrap.approvalHover ? topline.bottom : parent.top
                anchors.leftMargin: contentWrap.approvalHover ? 15 : 10
                anchors.rightMargin: anchors.leftMargin
                anchors.topMargin: contentWrap.approvalHover ? 11 : 42
                onLoaded: contentWrap.noticeExiting = !!(item as HoverNotice)?.keepingPopup
                onActiveChanged: { if (!active) contentWrap.noticeExiting = false; }
                sourceComponent: Component {
                    HoverNotice {
                        viewData: p6Data
                        notices: noticeState
                        showStack: contentWrap.notificationHover && Shell.mode === "hover"
                        onKeepingPopupChanged: contentWrap.noticeExiting = keepingPopup
                    }
                }
            }

            Loader {
                active: Shell.mode === "hover" && noticeState.seeded && !contentWrap.hoverNoticeActive
                visible: active
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: topline.bottom
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                sourceComponent: Component {
                    N.PreviewNotice {
                        notices: noticeState
                    }
                }
            }
            Loader {
                anchors.fill: parent
                z: 40 // island.css: .island-error sits above the active view.
                active: noticeState.errorText !== ""
                visible: active
                sourceComponent: Component {
                    N.ErrorNotice {
                        notices: noticeState
                    }
                }
            }

            // Hover preview card (placeholder until the first island state arrives)
            Item {
                visible: Shell.mode === "hover" && !noticeState.seeded && !contentWrap.hoverNoticeActive
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: topline.bottom
                anchors.bottom: parent.bottom
                anchors.margins: 16

                Column {
                    anchors.fill: parent
                    spacing: 10

                    Text {
                        text: "Monolith"
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 18
                        font.weight: Font.DemiBold
                    }
                    Text {
                        text: Shell.unread > 0
                            ? (Shell.unread + " unread notifications")
                            : "Click to open Hermes island"
                        color: Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 13
                    }
                }
            }

            // Large open ViewPager content (loaded on open/hover, unloaded after 4s idle closed)
            // Keep page coordinates stable as the mask grows. The wrap is laid
            // out at its destination, as in island.css's morphing rule.
            Loader {
                id: viewPagerLoader
                objectName: "pageRevealLoader"
                property bool lingering: false
                property bool opening: false
                property real revealOpacity: 0
                property real openElapsed: 1
                property real closingWidth: 0
                property real closingHeight: 0
                readonly property bool opened: Shell.mode === "large"
                readonly property real speed: Math.max(50, Math.min(200, Theme.animation_speed)) / 100
                readonly property bool shouldLoad: Shell.mode !== "still" || root.forceViewPager || String(Backend.test_mode).indexOf("p5-") === 0
                readonly property real openDuration: Theme.reduce_motion ? 120 : Math.round(300 / speed)
                readonly property real elapsed: root.captureMorphMs < 0 ? openElapsed : root.captureMorphMs / openDuration
                readonly property real eased: root.revealEase(elapsed)
                // Island.tsx delegates opacity to WAAPI, which eases the effect before
                // selecting the segment. Framer's JS scale eases within the segment instead.
                readonly property real openingOpacity: Theme.reduce_motion ? eased : Math.max(0, (eased - 0.25) / 0.75)
                readonly property real effectiveScale: opened && !Theme.reduce_motion
                    ? 0.94 + 0.06 * root.revealEase((elapsed - 0.25) / 0.75) : 1
                readonly property bool morphing: effectiveScale < 1 || Shell.animating
                readonly property bool animatedOpening: opened && opening && morphing && !Theme.reduce_motion
                onMorphingChanged: if (!morphing) opening = false
                active: shouldLoad || lingering
                visible: opened || opacity > 0
                enabled: opened
                opacity: opened ? openingOpacity : root.captureMorphMs < 0 ? revealOpacity
                    : 1 - root.revealEase(root.captureMorphMs / (Theme.reduce_motion ? 120 : 140 / speed))
                // island.css:44,47 — 10px wrap padding plus the 1px shell border.
                readonly property real wrapBottom: 10 + 1
                x: (parent.width - width) / 2
                y: topline.height + 1
                width: Math.max(0, opened ? Shell.target_w - 22 : closingWidth)
                height: Math.max(0, opened ? Shell.target_h - y - wrapBottom : closingHeight)
                transform: Scale {
                    origin.x: viewPagerLoader.width / 2
                    xScale: viewPagerLoader.effectiveScale
                    yScale: viewPagerLoader.effectiveScale
                }
                onOpenedChanged: {
                    openReveal.stop();
                    closeReveal.stop();
                    if (opened) {
                        openElapsed = 0;
                        opening = true;
                        openReveal.start();
                    } else {
                        opening = false;
                        revealOpacity = openingOpacity;
                        closeReveal.start();
                    }
                }
                onWidthChanged: if (opened) closingWidth = width
                onHeightChanged: if (opened) closingHeight = height
                Component.onCompleted: {
                    if (shouldLoad) lingering = true;
                    if (opened) {
                        opening = morphing;
                        closingWidth = width;
                        closingHeight = height;
                        revealOpacity = 1;
                    }
                }
                // Island.tsx:154–158: one frame clock with a keyframe at 25%,
                // not a pause followed by a new animation group.
                NumberAnimation {
                    id: openReveal
                    target: viewPagerLoader; property: "openElapsed"; from: 0; to: 1
                    duration: viewPagerLoader.openDuration
                }
                NumberAnimation {
                    id: closeReveal
                    target: viewPagerLoader; property: "revealOpacity"; to: 0
                    duration: Theme.reduce_motion ? 120 : Math.round(140 / viewPagerLoader.speed)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
                }
                onShouldLoadChanged: {
                    if (shouldLoad) {
                        lingering = true;
                        pagerReleaseTimer.stop();
                        closedCacheTrimTimer.stop();
                    } else if (active) {
                        pagerReleaseTimer.restart();
                        closedCacheTrimTimer.restart();
                    }
                }
                Timer {
                    id: pagerReleaseTimer
                    interval: 4200
                    repeat: false
                    onTriggered: {
                        terminalKeeper.detach();
                        if (Backend.test_mode === "p12t-repro")
                            console.log("P12T_PAGER_RELEASED");
                        viewPagerLoader.lingering = false;
                    }
                }
                Timer {
                    id: closedCacheTrimTimer
                    // Retain caches, not hidden view instances, between quick reopens.
                    interval: 45000
                    repeat: false
                    onTriggered: if (!viewPagerLoader.shouldLoad) Shell.release_caches()
                }
                sourceComponent: Component {
                    ViewPager {
                        viewData: p6Data
                        outerChrome: viewPagerLoader.y + viewPagerLoader.wrapBottom
                        // The terminal already paints into its own texture.
                        rasterizeOpening: viewPagerLoader.animatedOpening && Shell.view !== "terminal"
                        p8Notices: noticeState
                        terminalHost: terminalKeeper
                        savedSettingsState: root.savedSettingsState
                        savedCalendarState: root.savedCalendarState
                        savedQuickInfoState: root.savedQuickInfoState
                    }
                }
            }

            Shortcut {
                sequence: "Ctrl+K"
                context: Qt.WindowShortcut
                enabled: Shell.mode === "large"
                onActivated: {
                    const pal = p6PaletteLoader.item as CommandPalette;
                    if (pal) {
                        if (pal.open) pal.close();
                        else pal.show();
                    } else {
                        Shell.report_palette_open(true);
                    }
                }
            }

            // P6 (lane B): command palette overlay (loaded on demand)
            Loader {
                id: p6PaletteLoader
                anchors.fill: parent
                property bool sticky: false
                readonly property bool shouldKeep: Shell.mode === "large" && (Shell.palette_open || sticky)
                active: shouldKeep || Backend.test_mode === "p6-render"
                onShouldKeepChanged: {
                    if (Shell.palette_open) {
                        sticky = true;
                        paletteReleaseTimer.stop();
                    } else if (sticky) {
                        paletteReleaseTimer.restart();
                    }
                }
                Connections {
                    target: Shell
                    function onPalette_openChanged() {
                        if (Shell.palette_open) {
                            p6PaletteLoader.sticky = true;
                            paletteReleaseTimer.stop();
                        } else if (p6PaletteLoader.sticky) {
                            paletteReleaseTimer.restart();
                        }
                    }
                }
                Timer {
                    id: paletteReleaseTimer
                    interval: 4000
                    repeat: false
                    onTriggered: p6PaletteLoader.sticky = false
                }
                sourceComponent: Component {
                    CommandPalette {
                        viewData: p6Data
                    }
                }
            }
        }
        }
    }

    // Hairline border (island.css 1px). Drawn above the masked body as its own antialiased
    // rectangle so the ring, not the mask ramp, defines the outermost pixels.
    Item {
        x: 0
        y: 0
        width: root.wipeActive ? root.wipeEdgePx : root.width
        height: root.height
        clip: root.wipeActive

        Rectangle {
            width: root.width
            height: root.height
            radius: Shell.radius
            visible: !Shell.is_notching && Theme.island_border !== "transparent"
            color: "transparent"
            border.width: 1
            border.color: Theme.island_border
        }
    }

    Item {
        visible: root.wipeActive && !Shell.is_notching && String(root.wipeOldBorder) !== "transparent"
        x: root.wipeEdgePx
        y: 0
        width: Math.max(0, root.width - root.wipeEdgePx)
        height: root.height
        clip: true

        Rectangle {
            x: -parent.x
            y: 0
            width: root.width
            height: root.height
            radius: Shell.radius
            color: "transparent"
            border.width: 1
            border.color: root.wipeOldBorder
        }
    }
}
