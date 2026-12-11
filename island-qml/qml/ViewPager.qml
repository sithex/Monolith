pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Shapes
import com.monolith.island 1.0
import "./views"
import "ThemeCache.js" as ThemeCache

Item {
    id: root
    property var viewData
    property var p8Notices: null
    property var terminalHost: null
    required property real outerChrome
    property bool rasterizeOpening: false
    // island.css:44: 10px horizontal wrap padding + the shell border on each edge.
    readonly property real outerInlineChrome: 2 * (10 + 1)
    readonly property real paneBlockPadding: 2 * 4 // island.css:56

    readonly property var schemes: ThemeCache.schemes(Theme)

    readonly property var allViews: [
        "terminal", "launcher", "settings", "monitor", "ai", "agents",
        "notifications", "clipboard", "music", "timer", "calendar",
        "scratchpad", "downloads", "brightness", "mixer", "updates",
        "quickInfo", "shelf", "controls", "autoclicker"
    ]

    readonly property var labelsMap: ThemeCache.viewLabels(Shell)

    // One writer for the current pane. Never activate a Loader just to measure it, and
    // never measure using the animated clipping rect. IslandSurface.tsx:92–115.
    readonly property real pageHeight: {
        const page = Shell.view === "monitor" ? monitorSlot.pageMeasure
            : Shell.view === "updates" ? updatesSlot.pageMeasure
            : Shell.view === "agents" ? agentsSlot.pageMeasure
            : Shell.view === "ai" ? aiSlot.pageMeasure
            : Shell.view === "quickInfo" ? quickInfoSlot.pageMeasure : 0;
        return page > 0 ? page + paneBlockPadding : viewHost.fitHeight;
    }
    readonly property real fitHeight: pageHeight > 0 ? Math.ceil(outerChrome + stageWrap.y + pageHeight) : 0
    readonly property real fitWidth: viewHost.fitWidth > 0 ? Math.ceil(viewHost.fitWidth + outerInlineChrome) : 0
    function reportFit() {
        if (Shell.mode === "large")
            Shell.report_content_size(fitWidth, fitHeight, fitHeight > 0);
    }
    onFitHeightChanged: Qt.callLater(reportFit)
    onFitWidthChanged: Qt.callLater(reportFit)
    Connections {
        target: Shell
        function onModeChanged() { Qt.callLater(root.reportFit); }
        function onViewChanged() { Qt.callLater(root.reportFit); }
    }

    property var savedSettingsState: ({ currentTab: "general", query: "", contentY: 0, recentColors: [] })
    property var savedCalendarState: ({ contentY: 0 })
    property var savedQuickInfoState: ({ contentY: 0 })

    // Keep shared paint and component caches warm across view switches. Slot
    // lifetimes are unchanged; the island surface owns the closed-idle trim.
    function scheduleCacheTrim() {}
    function cancelCacheTrim() {}

    component PageLoader: Loader {
        id: pageLoader
        anchors.fill: parent
        enabled: stage.outgoingPage !== pageLoader
        transform: Translate {
            readonly property point offset: stage.pushOffset(pageLoader)
            x: offset.x
            y: offset.y
        }
    }

    component ViewSlot: PageLoader {
        id: slot
        required property string viewName
        property real pageMeasure: item ? (item as Item).implicitHeight : 0
        property bool pinActive: false
        property bool lingering: false
        property double _t0: 0
        readonly property bool shouldShow: (Shell.mode !== "still" && Shell.view === viewName) || pinActive
        visible: Shell.view === viewName || stage.outgoingPage === slot
        asynchronous: Shell.mode === "hover" && !pinActive
        active: shouldShow || lingering
        Component.onCompleted: {
            if (shouldShow)
                lingering = true;
        }
        onShouldShowChanged: {
            if (shouldShow) {
                if (status !== Loader.Ready && Backend.test_mode !== "")
                    _t0 = Date.now();
                lingering = true;
                releaseTimer.stop();
                root.cancelCacheTrim();
            } else if (active) {
                releaseTimer.restart();
            }
        }
        onLoaded: {
            if (_t0 > 0) {
                console.log("VIEW_LOAD_MS " + viewName + " " + (Date.now() - _t0));
                _t0 = 0;
            }
        }
        Timer {
            id: releaseTimer
            interval: 4000
            repeat: false
            onTriggered: {
                slot.lingering = false;
                root.scheduleCacheTrim();
            }
        }
    }

    readonly property real titleOverhang: Shell.has_native_pill ? titleRow.Layout.preferredHeight : 0

    Item {
        id: pageContent
        objectName: "pageContent"
        readonly property real rasterPad: {
            const dpr = Screen.devicePixelRatio;
            return layer.enabled ? Math.ceil(root.titleOverhang * dpr) / dpr : 0;
        }
        anchors.fill: parent
        // Include the header above the pager in the texture without shifting
        // the page layout. Round the extra height up to a physical pixel.
        anchors.topMargin: -rasterPad
        // Filter the glyphs through the opening spring. The default layer quad
        // expands at fractional positions, so use an exact-size pass-through.
        layer.enabled: root.rasterizeOpening
        layer.smooth: true
        layer.effect: ShaderEffect { property var source }
    }

    // IslandShell chrome: header (back/terminal icon + animated view title + spacer)
    ColumnLayout {
        parent: pageContent
        anchors.fill: parent
        anchors.topMargin: pageContent.rasterPad
        spacing: 0

        Item {
            id: titleRow
            Layout.fillWidth: true
            Layout.preferredHeight: Shell.has_native_pill ? 42 : 36
            // The wrap is already inset 10 px on both sides (island.css).
            Layout.topMargin: -root.titleOverhang
            z: 2

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Shell.has_native_pill ? 10 : 0
                anchors.rightMargin: Shell.has_native_pill ? 58 : 4
                spacing: 8

                MouseArea {
                    id: homeButton
                    objectName: "pageBack"
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 28
                    hoverEnabled: true
                    cursorShape: Shell.is_home ? Qt.ArrowCursor : Qt.PointingHandCursor
                    onClicked: {
                        if (!Shell.is_home) {
                            Shell.go_back();
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 6
                        color: homeButton.containsMouse ? Theme.v_hover : "transparent"

                        IslandIcon {
                            anchors.centerIn: parent
                            name: Shell.is_home ? "terminal" : "back"
                            size: 15 // controls.css:36–37
                            tintColor: homeButton.containsMouse ? Theme.text : Theme.text_secondary
                        }
                    }

                    InstantTooltip {
                        target: homeButton
                        text: Shell.is_home ? "" : (Shell.back_label ? "Back to " + Shell.back_label : "Back")
                        shown: !Shell.is_home && homeButton.containsMouse && !homeButton.pressed
                    }
                }

                Text {
                    objectName: "pageTitle"
                    text: Shell.view_label
                    color: Theme.text
                    font.family: Theme.font_family
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    opacity: titleFade.textOpacity
                }

                Item {
                    id: titleFade
                    property real textOpacity: 1.0
                    Connections {
                        target: Shell
                        function onViewChanged() {
                            titleRevealAnim.stop();
                            titleFade.textOpacity = 1;
                            if (!Theme.reduce_motion) {
                                titleFade.textOpacity = 0.25;
                                titleRevealAnim.start();
                            }
                        }
                    }
                    NumberAnimation {
                        id: titleRevealAnim
                        target: titleFade
                        property: "textOpacity"
                        to: 1.0
                        duration: 200
                        easing.type: Easing.OutCubic
                    }
                }

                Item { Layout.fillWidth: true }

                // Launcher.tsx:86–92: edit mode starts from the title bar.
                Rectangle {
                    visible: Shell.view === "launcher" && !!root.viewData && !root.viewData.launcher.editing
                    Layout.preferredWidth: editLabel.implicitWidth + 26
                    Layout.preferredHeight: 26
                    radius: 6
                    color: editMouse.containsMouse ? Theme.v_hover : Theme.v_fill_hi
                    Accessible.role: Accessible.Button
                    Accessible.name: "Edit apps"
                    Accessible.onPressAction: root.viewData?.op("launcher_command", { type: "begin" })

                    Text {
                        id: editLabel
                        anchors.centerIn: parent
                        text: "Edit"
                        font.family: Theme.font_family
                        font.pixelSize: 13
                        color: Theme.text
                    }
                    MouseArea {
                        id: editMouse
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        hoverEnabled: true
                        onClicked: root.viewData?.op("launcher_command", { type: "begin" })
                    }
                }
                VoiceControls {
                    active: Shell.view === "terminal" && Shell.mode === "large"
                    anchorRoot: root
                }
            }
        }

        Loader {
            Layout.fillWidth: true
            Layout.preferredHeight: implicitHeight
            active: Shell.mode === "large" && !!root.viewData && !!root.p8Notices
                && (root.viewData.shownPopups.length > 0 || !!root.p8Notices.mutedNotice)
            visible: active
            sourceComponent: HoverNotice { viewData: root.viewData; notices: root.p8Notices; open: true }
        }

        // Swipe / pager stage
        Item {
            id: stageWrap
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            Loader {
                id: irisMask
                anchors.fill: parent
                active: stage.transitionStyle === "iris"
                visible: false
                sourceComponent: Shape {
                    id: circleMask
                    objectName: "pageIrisMask"
                    layer.enabled: true
                    layer.smooth: true
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeWidth: -1
                        fillGradient: RadialGradient {
                            centerX: stage.irisOrigin.x
                            centerY: stage.irisOrigin.y
                            focalX: centerX
                            focalY: centerY
                            centerRadius: stage.irisRadius + 1
                            GradientStop {
                                position: Math.max(0, (stage.irisRadius - 1) / (stage.irisRadius + 1))
                                color: "white"
                            }
                            GradientStop { position: 1; color: "transparent" }
                        }
                        PathLine { x: circleMask.width; y: 0 }
                        PathLine { x: circleMask.width; y: circleMask.height }
                        PathLine { x: 0; y: circleMask.height }
                        PathLine { x: 0; y: 0 }
                    }
                }
            }

            QtObject {
                id: swipeState
                property bool canTakeOver: true
                property bool dragging: false

                function containsInteractiveAt(node: Item, sceneX: real, sceneY: real): bool {
                    if (!node || !node.visible || !node.enabled || node.opacity <= 0)
                        return false;
                    const pt = node.mapFromItem(null, sceneX, sceneY);
                    const inside = pt.x >= 0 && pt.y >= 0 && pt.x < node.width && pt.y < node.height;
                    if (node.clip && !inside)
                        return false;
                    if (inside) {
                        const ma = node as MouseArea;
                        const ti = node as TextInput;
                        const te = node as TextEdit;
                        const ab = node as Controls.AbstractButton;
                        const sb = node as Controls.ScrollBar;
                        const fl = node as Flickable;
                        const hfl = fl && fl.interactive && fl.contentWidth > fl.width + 1
                            && fl.flickableDirection !== Flickable.VerticalFlick;
                        if (node.objectName === "terminalView"
                            || (ma && (ma.acceptedButtons & Qt.LeftButton))
                            || ti || te || ab || sb || hfl) {
                            return true;
                        }
                    }
                    const kids = node.children;
                    for (let i = kids.length - 1; i >= 0; --i) {
                        if (containsInteractiveAt(kids[i], sceneX, sceneY))
                            return true;
                    }
                    return false;
                }

                function canSwipeAt(sceneX: real, sceneY: real): bool {
                    if (!Shell.swipe_navigation || Shell.mode !== "large")
                        return false;
                    return !containsInteractiveAt(stage, sceneX, sceneY);
                }

                function cancel() {
                    if (dragging) {
                        dragging = false;
                        Shell.end_drag(0, 0, true);
                    }
                    canTakeOver = true;
                }
            }

            Connections {
                target: Shell
                function onModeChanged() {
                    if (Shell.mode !== "large")
                        swipeState.cancel();
                }
            }
            Connections {
                target: Shell
                enabled: Backend.test_mode === "p15f-probe"
                function onStage_offset_xChanged() {
                    console.log("P15F_OFFSET " + Number(Shell.stage_offset_x).toFixed(2));
                }
                function onViewChanged() {
                    console.log("P15F_VIEW " + Shell.view);
                }
            }

            DragHandler {
                id: swipeDrag
                target: null
                acceptedButtons: Qt.LeftButton
                xAxis.enabled: true
                yAxis.enabled: false
                dragThreshold: 10
                enabled: Shell.swipe_navigation && Shell.mode === "large"
                grabPermissions: swipeState.canTakeOver
                    ? (PointerHandler.CanTakeOverFromItems | PointerHandler.ApprovesTakeOverByHandlersOfSameType)
                    : PointerHandler.TakeOverForbidden
                onGrabChanged: function(transition, point) {
                    if (transition === PointerDevice.GrabPassive)
                        swipeState.canTakeOver = swipeState.canSwipeAt(point.scenePosition.x, point.scenePosition.y);
                }
                onActiveChanged: {
                    if (active) {
                        if (!swipeState.canTakeOver)
                            return;
                        swipeState.dragging = true;
                        Shell.begin_drag(centroid.scenePressPosition.x, centroid.scenePressPosition.y, Date.now());
                        Shell.update_drag(centroid.scenePosition.x, centroid.scenePosition.y, Date.now());
                    } else if (swipeState.dragging) {
                        swipeState.dragging = false;
                        Shell.end_drag(centroid.scenePosition.x, centroid.scenePosition.y, false);
                        swipeState.canTakeOver = true;
                    }
                }
                onCentroidChanged: {
                    if (active && swipeState.dragging)
                        Shell.update_drag(centroid.scenePosition.x, centroid.scenePosition.y, Date.now());
                }
                onCanceled: swipeState.cancel()
            }

            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                enabled: Shell.swipe_navigation && Shell.mode === "large"
                onWheel: function(event) {
                    Shell.handle_wheel_delta(event.pixelDelta.x !== 0 ? event.pixelDelta.x : event.angleDelta.x,
                                             event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y,
                                             Date.now());
                }
            }

            Item {
                id: stage
                objectName: "pageStage"
                anchors.fill: parent

                property string preparedStyle: "none"
                property string transitionStyle: "none"
                readonly property bool transitionActive: entranceActive || transitionStyle !== "none"
                property real transitionProgress: 1
                property point irisOrigin: Qt.point(0, 0)
                readonly property real irisRadius: transitionProgress * (1 + Math.hypot(
                    Math.max(Math.abs(irisOrigin.x), Math.abs(width - irisOrigin.x)),
                    Math.max(Math.abs(irisOrigin.y), Math.abs(height - irisOrigin.y))))
                readonly property Item transitionMask: irisMask.item
                property string pushSide: ""
                property Item outgoingPage: null
                readonly property bool verticalPush: pushSide === "bottom"
                readonly property int pushDistance: (pushSide === "left" ? -1 : 1)
                    * Math.round(verticalPush ? height : width)
                readonly property int incomingOffset: transitionStyle === "push"
                    ? Math.round(pushDistance * (1 - transitionProgress)) : 0

                // Filter the stage as a unit through the moving shell's pixel grid.
                // The pass-through shader avoids the default layer quad's fractional expansion.
                layer.enabled: transitionStyle === "iris" || transitionStyle === "push"
                layer.smooth: true
                layer.effect: transitionStyle === "iris" ? irisEffect : passThrough
                Component {
                    id: irisEffect
                    MultiEffect {
                        objectName: "pageIrisEffect"
                        maskEnabled: true
                        maskSource: irisMask.item
                        // Carry the gradient's full alpha ramp through MultiEffect.
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1
                    }
                }
                Component {
                    id: passThrough
                    ShaderEffect {
                        objectName: "pagePushEffect"
                        property var source
                    }
                }

                function pushOffset(page: Item): point {
                    if (transitionStyle !== "push")
                        return Qt.point(0, 0);
                    const offset = incomingOffset - (page === outgoingPage ? pushDistance : 0);
                    return verticalPush ? Qt.point(0, offset) : Qt.point(offset, 0);
                }

                function resetTransition() {
                    resetEntrance();
                    pageTransition.stop();
                    transitionStyle = "none";
                    transitionProgress = 1;
                    outgoingPage = null;
                    viewHost.releaseOutgoing();
                    preparedStyle = "none";
                    pushSide = "";
                    irisOrigin = Qt.point(0, 0);
                }

                function prepareTransition(x: real, y: real, side: string) {
                    resetTransition();
                    if (Shell.mode !== "large" || Theme.reduce_motion)
                        return;
                    preparedStyle = Theme.page_transition;
                    if (preparedStyle === "iris")
                        irisOrigin = mapFromItem(null, x, y);
                    else if (preparedStyle === "push") {
                        pushSide = side;
                        outgoingPage = currentSlot;
                    }
                }

                NumberAnimation {
                    id: pageTransition
                    target: stage
                    property: "transitionProgress"
                    from: 0
                    to: 1
                    duration: Math.round(24000 / Math.max(50, Math.min(200, Theme.animation_speed)))
                    easing.type: Easing.OutCubic
                    onFinished: stage.resetTransition()
                }

                // Noticeable but never in the way: the whole entrance ends within ~230 ms,
                // starts on the next tick (never waits for the island's resize spring), and
                // the title bar is not part of it.
                readonly property int riseDuration: 200
                readonly property int fadeDuration: 140
                readonly property int staggerInterval: 30
                readonly property int staggerCap: 90
                property real entranceElapsed: fadeDuration + staggerCap
                property int entranceDuration: riseDuration
                property bool entrancePending: false
                property var entranceGroups: []
                property var fades: []
                readonly property bool entranceActive: entrancePending || pageEntrance.running
                readonly property real leadingOpacity: entrancePending ? 0 : fadeAt(0)
                readonly property Item currentSlot: viewHost.handled ? viewHost.currentLoader
                    : children.find(child => child.viewName === Shell.view) || paneCardLoader
                readonly property Item currentPage: {
                    if (viewHost.handled)
                        return viewHost.visible ? viewHost.currentPage : null;
                    const slot = currentSlot;
                    if (slot === paneCardLoader || !slot.visible)
                        return null;
                    return slot === terminalSlot
                        ? (slot.children.length > 0 ? slot : null)
                        : (slot.status === Loader.Ready ? slot.item : null);
                }

                // Hold an unloaded page hidden, then fade either its groups or the stage.
                opacity: entrancePending ? 0 : (entranceGroups.length ? 1 : leadingOpacity)
                transform: Translate {
                    x: Shell.stage_offset_x
                    y: Math.round(12 * stage.remaining(stage.entranceElapsed / stage.riseDuration))
                }

                function remaining(progress) {
                    return Math.pow(1 - Math.max(0, Math.min(1, progress)), 3);
                }
                function fadeAt(delay) {
                    return 1 - remaining((entranceElapsed - delay) / fadeDuration);
                }
                function resetEntrance() {
                    pageEntrance.stop();
                    // Let Binding restore the original binding/value before disposing it.
                    entranceElapsed = fadeDuration + staggerCap;
                    for (const fade of fades) {
                        fade.engaged = false;
                        fade.destroy();
                    }
                    fades = [];
                    entranceGroups = [];
                    entrancePending = false;
                }
                function startEntrance() {
                    if (!entrancePending || !currentPage)
                        return;
                    const page = currentPage;
                    // Pages can expose rows explicitly. Shared AppScroll pages can use
                    // the same contract through their scrolling body.
                    const sections = page.sideEntranceSections
                        ? page : page.children.find(child => child.sideEntranceSections);
                    const groups = sections ? sections.sideEntranceSections()
                        .map(group => group.filter(item => item && item.visible))
                        .filter(group => group.length) : [];
                    const bindings = [];
                    if (groups.length > 1) {
                        entranceGroups = groups;
                        for (let index = 0; index < groups.length; ++index) {
                            for (const item of groups[index]) {
                                bindings.push(sectionFade.createObject(stage, {
                                    target: item,
                                    originalOpacity: item.opacity,
                                    delay: Math.min(staggerCap, index * staggerInterval)
                                }));
                            }
                        }
                    }
                    fades = bindings;
                    entranceDuration = Math.max(riseDuration,
                        fadeDuration + Math.min(staggerCap, (entranceGroups.length - 1) * staggerInterval));
                    entrancePending = false;
                    pageEntrance.start();
                }
                onCurrentPageChanged: if (entrancePending) Qt.callLater(startEntrance)
                Component {
                    id: sectionFade
                    Binding {
                        property bool engaged: true
                        required property real originalOpacity
                        required property int delay
                        property: "opacity"
                        value: originalOpacity * stage.fadeAt(delay)
                        when: engaged && target !== null && stage.entranceElapsed < delay + stage.fadeDuration
                        restoreMode: Binding.RestoreBindingOrValue
                    }
                }
                Connections {
                    target: Shell
                    function onPrepare_side_page(x, y, side) {
                        stage.prepareTransition(x, y, side);
                    }
                    function onViewChanged() {
                        // An open-to-page has no side marker. A side selection in Large
                        // can arrive while the island's opening spring is still moving.
                        if (Shell.mode !== "large" || !Shell.view_from_side_button || Theme.reduce_motion) {
                            stage.resetTransition();
                            return;
                        }
                        const style = stage.preparedStyle;
                        stage.preparedStyle = "none";
                        if (style === "subtle") {
                            stage.entranceElapsed = 0;
                            stage.entrancePending = true;
                            // The new page may report a new fit size on this delivery.
                            Qt.callLater(stage.startEntrance);
                        } else if (style === "iris" || style === "push") {
                            stage.transitionProgress = 0;
                            stage.transitionStyle = style;
                            pageTransition.start();
                        }
                    }
                    function onModeChanged() {
                        if (Shell.mode !== "large")
                            stage.resetTransition();
                    }
                }
                Connections {
                    target: Theme
                    function onReduce_motionChanged() {
                        if (Theme.reduce_motion)
                            stage.resetTransition();
                    }
                    function onPage_transitionChanged() { stage.resetTransition(); }
                }
                NumberAnimation {
                    id: pageEntrance
                    target: stage
                    property: "entranceElapsed"
                    from: 0
                    to: stage.entranceDuration
                    duration: Math.round(to * 100 / Math.max(50, Math.min(200, Theme.animation_speed)))
                    onFinished: stage.resetEntrance()
                }

            // The TerminalView itself is retained by IslandSurface (terminalKeeper) and adopted here.
            Item {
                id: terminalSlot
                readonly property string viewName: "terminal"
                readonly property bool shouldShow: (Shell.mode !== "still" && Shell.view === "terminal")
                    || String(Backend.test_mode).indexOf("p5-") === 0
                anchors.fill: parent
                visible: (Shell.view === "terminal" && Shell.mode === "large") || stage.outgoingPage === terminalSlot
                enabled: stage.outgoingPage !== terminalSlot
                transform: Translate {
                    readonly property point offset: stage.pushOffset(terminalSlot)
                    x: offset.x
                    y: offset.y
                }
                // island.css: padding inside the terminal pane, in addition to the wrap.
                anchors.leftMargin: 6
                anchors.rightMargin: 6
                anchors.bottomMargin: 8
                onShouldShowChanged: if (shouldShow) root.terminalHost?.demand()
                Component.onCompleted: {
                    if (shouldShow)
                        root.terminalHost?.demand();
                    root.terminalHost?.attach(terminalSlot);
                }
            }

            ViewSlot {
                id: monitorSlot
                viewName: "monitor"
                sourceComponent: Component {
                    MonitorView {
                        active: Shell.view === "monitor" && Shell.mode !== "still" && !Shell.game_mode && (Backend.test_mode === "" || Backend.test_mode === "p8-render")
                    }
                }
            }

            ViewSlot {
                id: updatesSlot
                viewName: "updates"
                sourceComponent: Component {
                    UpdatesView {
                        active: Shell.view === "updates" && Shell.mode !== "still" && (Backend.test_mode === "" || Backend.test_mode === "p8-render")
                    }
                }
            }

            ViewSlot {
                id: aiSlot
                viewName: "ai"
                pageMeasure: 0
                onItemChanged: if (!item) pageMeasure = 0
                sourceComponent: Component {
                    P8AiStats {
                        Component.onCompleted: aiSlot.pageMeasure = naturalHeight
                        onNaturalHeightChanged: aiSlot.pageMeasure = naturalHeight
                        active: Shell.view === "ai" && Shell.mode !== "still" && !Shell.game_mode && (Backend.test_mode === "" || Backend.test_mode === "p8-render")
                        onFailure: message => root.p8Notices?.fail(message)
                    }
                }
            }

            ViewSlot {
                id: agentsSlot
                viewName: "agents"
                pageMeasure: 0
                onItemChanged: if (!item) pageMeasure = 0
                sourceComponent: Component {
                    P8AgentRuns {
                        Component.onCompleted: agentsSlot.pageMeasure = naturalHeight
                        onNaturalHeightChanged: agentsSlot.pageMeasure = naturalHeight
                        active: Shell.view === "agents" && Shell.mode !== "still" && Backend.test_mode === ""
                    }
                }
            }

            // Fallback only for unknown pages; known pages already own this pane.
            PageLoader {
                id: paneCardLoader
                active: (Shell.mode !== "still" && !root.allViews.includes(Shell.view)) || stage.outgoingPage === paneCardLoader
                visible: active
                sourceComponent: Component {
                    Rectangle {
                        id: paneCard
                        radius: 16
                        color: Theme.v_fill
                        border.width: 1
                        border.color: Theme.v_stroke

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                Rectangle {
                                    Layout.preferredWidth: 34
                                    Layout.preferredHeight: 34
                                    radius: 10
                                    color: Theme.v_fill_hi
                                    border.width: 1
                                    border.color: Theme.v_stroke

                                    IslandIcon {
                                        anchors.centerIn: parent
                                        name: Shell.view_icon || "spark"
                                        size: 18
                                        tintColor: Theme.accent
                                    }
                                }

                                ColumnLayout {
                                    spacing: 2
                                    Text {
                                        text: Shell.view_label
                                        color: Theme.text
                                        font.family: Theme.font_family
                                        font.pixelSize: 15
                                        font.weight: Font.DemiBold
                                    }
                                    Text {
                                        text: Shell.view === "terminal"
                                            ? "Terminal unavailable"
                                            : (Shell.view === "settings"
                                                ? ("Theme: " + Theme.scheme_label + " • Press Esc or − to minimize")
                                                : ("Shell pane: " + Shell.view + " • Swipe / ← → to switch views"))
                                        color: Theme.text_secondary
                                        font.family: Theme.font_family
                                        font.pixelSize: 12
                                    }
                                }

                                Item { Layout.fillWidth: true }
                            }

                            Item { Layout.fillHeight: true }
                        }
                    }
                }
            }

            // P6 (lane B): launcher, music, notifications, timer, scratchpad, clipboard pages
            ViewHost {
                id: viewHost
                anchors.fill: parent
                viewData: root.viewData
                outgoingPage: stage.outgoingPage
                pushOffset: page => stage.pushOffset(page)
            }

            Connections {
                target: root.viewData
                function onOpenNotificationSettings() {
                    settingsSlot.openRow("notificationsEnabled");
                }
                function onOpenSetting(rowId) {
                    settingsSlot.openRow(rowId);
                }
            }

            ViewSlot {
                id: settingsSlot
                viewName: "settings"
                property bool notificationJumpPending: false
                property bool notificationFocusPending: false
                property string targetRow: "notificationsEnabled"
                function openRow(rowId) {
                    targetRow = rowId || "notificationsEnabled";
                    notificationJumpPending = true;
                    Shell.select_view("settings");
                    Qt.callLater(applyNotificationJump);
                }
                function applyNotificationJump() {
                    const page = item as SettingsView;
                    if (!notificationJumpPending || !visible || !page)
                        return;
                    notificationJumpPending = false;
                    notificationFocusPending = true;
                    // This is a navigation action, not a parity driver's scroll-only jump.
                    page.scrollToSetting(targetRow, true);
                    Qt.callLater(focusNotificationRow);
                }
                function focusNotificationRow() {
                    const page = item as SettingsView;
                    if (!notificationFocusPending || !visible || !page)
                        return;
                    const row = page.findSettingItem(page, targetRow, "") as Item;
                    if (row && row.visible && row.enabled && page.highlightRowId === targetRow) {
                        notificationFocusPending = false;
                        row.forceActiveFocus(Qt.OtherFocusReason);
                    }
                }
                onVisibleChanged: {
                    if (!visible)
                        notificationFocusPending = false;
                    else
                        Qt.callLater(applyNotificationJump);
                }
                Connections {
                    target: settingsSlot
                    function onLoaded() { settingsSlot.applyNotificationJump(); }
                }
                Connections {
                    target: settingsSlot.item as SettingsView
                    function onPendingScrollRowChanged() {
                        if (settingsSlot.notificationFocusPending && !(settingsSlot.item as SettingsView)?.pendingScrollRow) {
                            settingsSlot.focusNotificationRow();
                            settingsSlot.notificationFocusPending = false;
                        }
                    }
                }
                sourceComponent: Component {
                    SettingsView {
                        active: Shell.view === "settings" && Shell.mode !== "still"
                        anchorRoot: root
                        persistedState: root.savedSettingsState
                    }
                }
            }

            ViewSlot {
                id: calendarSlot
                viewName: "calendar"
                sourceComponent: Component {
                    CalendarView {
                        active: Shell.view === "calendar" && Shell.mode !== "still"
                        viewData: root.viewData
                        persistedState: root.savedCalendarState
                    }
                }
            }

            ViewSlot {
                id: quickInfoSlot
                viewName: "quickInfo"
                sourceComponent: Component {
                    QuickInfoView {
                        active: Shell.view === "quickInfo" && Shell.mode !== "still"
                        persistedState: root.savedQuickInfoState
                        onOpenWeatherLocationSettings: {
                            Shell.select_view("settings");
                            Qt.callLater(() => {
                                const sv = settingsSlot.item as SettingsView;
                                if (sv) sv.jumpToSetting("weatherLocation");
                            });
                        }
                    }
                }
            }
            }
        }
    }
}
