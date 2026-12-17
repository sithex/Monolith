pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import com.monolith.island 1.0
import "../PageTransitionStyles.js" as TransitionStyles

// In-page tab switch that plays the island's own Page transition (Settings → Appearance: style + speed),
// with the same styles as ViewPager's stage (PageTransitionStyles.js). Children go into `body`, the live
// (incoming) tab. The outgoing tab is a one-shot texture of `body`, made only for a switch and released
// after it. Nothing exists, renders offscreen or runs once a switch has finished.
//
// run(apply, side, origin): `apply` switches the tab. It runs after the outgoing texture has rendered
// (next swapped frame), or at once when motion is off, the style is None, or the stage is hidden.
Item {
    id: stage
    objectName: 'aiTabStage'
    clip: true
    default property alias contents: body.data

    // ---- the stage interface the shared styles read ----
    property string transitionStyle: 'none'
    property real transitionClock: 1
    readonly property real transitionProgress: 1 - Math.pow(1 - transitionClock, 3)
    readonly property var style: TransitionStyles.styles[transitionStyle]
    readonly property int revealMode: style?.reveal ?? 0
    property int transitionDirection: 1
    readonly property bool verticalPush: false
    readonly property int pushDistance: (transitionDirection < 0 ? -1 : 1) * Math.round(width)
    readonly property int incomingOffset: transitionStyle === 'push' ? Math.round(pushDistance * (1 - transitionProgress)) : 0
    function travel(distance: real, opacity: real): var {
        return { x: Math.round(distance) * Math.sign(transitionDirection), opacity };
    }
    // Subtle has no shared pose: the page entrance's 12 px rise with a fade.
    readonly property var incomingPose: transitionStyle === 'none' ? ({})
        : transitionStyle === 'subtle' ? ({ opacity: transitionProgress, y: Math.round(12 * Math.pow(1 - transitionClock, 3)) })
        : style?.pose ? style.pose(stage, false) : ({})
    readonly property var outgoingPose: style?.pose ? style.pose(stage, true) : ({})

    readonly property bool switching: transitionStyle !== 'none' || pending
    property bool pending: false
    property var pendingApply: null
    readonly property real speed: Math.max(10, Math.min(200, Theme.page_transition_speed))
    readonly property int duration: Math.round(24000 / speed)
    property point irisOrigin: Qt.point(0, 0)
    readonly property real irisRadius: transitionProgress * (1 + Math.hypot(
        Math.max(Math.abs(irisOrigin.x), Math.abs(width - irisOrigin.x)),
        Math.max(Math.abs(irisOrigin.y), Math.abs(height - irisOrigin.y))))

    function finish() {
        anim.stop();
        frameWait.stop();
        const go = pending ? pendingApply : null;
        pending = false;
        pendingApply = null;
        if (go) go(false);
        transitionStyle = 'none';
        transitionClock = 1;
        shot.active = false;
    }

    function run(apply, side, origin) {
        finish();
        const chosen = Theme.page_transition;
        const known = chosen === 'subtle' || TransitionStyles.styles[chosen] !== undefined;
        if (Theme.reduce_motion || !known || !visible || width <= 0 || height <= 0) {
            apply();
            return;
        }
        transitionDirection = side < 0 ? -1 : 1;
        irisOrigin = origin ? mapFromItem(null, origin.x, origin.y) : Qt.point(side < 0 ? 0 : width, height / 2);
        if (chosen === 'subtle' || !TransitionStyles.styles[chosen].outgoing) {
            apply();
            begin(chosen);
            return;
        }
        // Freeze the outgoing tab into a texture, then switch on the next swapped frame.
        shot.active = true;
        pending = true;
        pendingApply = animate => { apply(); if (animate) begin(chosen); };
        frameWait.restart();
    }
    function begin(chosen) {
        transitionClock = 0;
        transitionStyle = chosen;
        anim.restart();
    }
    function swapped() {
        if (!pending || !shot.item) return;
        const go = pendingApply;
        pending = false;
        pendingApply = null;
        frameWait.stop();
        go(true);
    }

    Connections {
        target: stage.Window.window
        enabled: stage.pending
        function onFrameSwapped() { Qt.callLater(stage.swapped); }
    }
    // No swapped frame arrives (window not exposed): switch without animating.
    Timer { id: frameWait; interval: 150; onTriggered: stage.finish() }
    Connections {
        target: Theme
        function onReduce_motionChanged() { if (Theme.reduce_motion) stage.finish(); }
        function onPage_transitionChanged() { stage.finish(); }
    }
    onVisibleChanged: if (!visible) finish()

    NumberAnimation {
        id: anim
        target: stage
        property: 'transitionClock'
        from: 0; to: 1
        duration: stage.duration
        onFinished: stage.finish()
    }

    // The outgoing tab, under or over the incoming one as the style says.
    Loader {
        id: shot
        objectName: 'aiTabShot'
        active: false
        x: 0; y: 0
        width: stage.width; height: stage.height
        z: stage.style?.incomingOnTop ? 0 : 1
        // Visible while pending too: an invisible source is never rendered, so it would capture the new tab.
        visible: stage.switching
        opacity: stage.outgoingPose.opacity ?? 1
        scale: stage.outgoingPose.scale ?? 1
        transform: Translate {
            x: stage.transitionStyle === 'push' ? stage.incomingOffset - stage.pushDistance : (stage.outgoingPose.x ?? 0)
            y: stage.outgoingPose.y ?? 0
        }
        layer.enabled: stage.revealMode > 0 && stage.transitionStyle !== 'none'
        layer.effect: RevealEffect { exiting: true }
        sourceComponent: ShaderEffectSource {
            sourceItem: body
            live: false
            hideSource: false
        }
    }

    Item {
        id: body
        objectName: 'aiTabBody'
        width: stage.width; height: stage.height
        z: stage.style?.incomingOnTop ? 1 : 0
        opacity: stage.incomingPose.opacity ?? 1
        scale: stage.incomingPose.scale ?? 1
        transform: Translate {
            x: stage.incomingOffset || (stage.incomingPose.x ?? 0)
            y: stage.incomingPose.y ?? 0
        }
        layer.enabled: stage.transitionStyle !== 'none'
            && (stage.revealMode > 0 || stage.transitionStyle === 'iris' || !!stage.incomingPose.raster)
        layer.smooth: true
        layer.effect: stage.transitionStyle === 'iris' ? irisEffect : revealEffect
    }

    component RevealEffect: ShaderEffect {
        property var source
        property bool exiting: false
        readonly property rect pageRect: Qt.rect(0, 0, stage.width, stage.height)
        readonly property vector2d stageSize: Qt.vector2d(Math.max(1, stage.width), Math.max(1, stage.height))
        readonly property real progress: stage.transitionProgress
        readonly property int mode: stage.revealMode
        readonly property int direction: stage.transitionDirection
        fragmentShader: '../page-reveal.frag.qsb'
    }
    Component { id: revealEffect; RevealEffect {} }
    Component {
        id: irisEffect
        MultiEffect {
            objectName: 'aiTabIrisEffect'
            maskEnabled: true
            maskSource: irisMask.item
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }
    }
    Loader {
        id: irisMask
        width: stage.width; height: stage.height
        active: stage.transitionStyle === 'iris'
        visible: false
        sourceComponent: Shape {
            id: circleMask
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
                    GradientStop { position: Math.max(0, (stage.irisRadius - 1) / (stage.irisRadius + 1)); color: 'white' }
                    GradientStop { position: 1; color: 'transparent' }
                }
                PathLine { x: circleMask.width; y: 0 }
                PathLine { x: circleMask.width; y: circleMask.height }
                PathLine { x: 0; y: circleMask.height }
                PathLine { x: 0; y: 0 }
            }
        }
    }
}
