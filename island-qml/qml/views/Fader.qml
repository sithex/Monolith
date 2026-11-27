pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import com.monolith.island 1.0

// iOS Control Centre fader (range.css, AppPrimitives.tsx Fader): 52 x 160 box with 8px padding, 46px slab
// (16px radius, v-track, .5px inset border), fill from the bottom, level glyph 12px above the bottom edge.
// Dragging is relative (grab anywhere, no jump), a tap without movement jumps to the tapped level; the slab
// swells 1.03 on hover / 1.06 while pressed. Commits are throttled to ~30 Hz and always flushed on release.
Item {
    id: root
    property real value: 0
    property bool muted: false
    property real draft: value
    property bool direct: false
    property real stretch: 0
    readonly property real motionSpeed: Math.max(0.5, Math.min(2, Theme.animation_speed / 100))
    readonly property bool dragging: area.pressed
    property int holdTarget: -1
    signal commit(int value, bool final)
    implicitWidth: 52
    implicitHeight: 160
    activeFocusOnTab: true
    onValueChanged: {
        if (area.pressed)
            return;
        if (holdTarget >= 0) {
            if (Math.abs(value - holdTarget) > 1)
                return;
            holdTarget = -1;
            holdOff.stop();
        }
        direct = false;
        draft = value;
    }

    // SVG-stroke glyph on a 24 unit grid (round caps and joins), shared with the mute button.
    component StrokeGlyph: Item {
        id: glyph
        property var paths: []     // [{d, fill, opacity}]
        property color tint: Theme.text
        property real strokeWidth: 2
        width: 20
        height: 20
        Shape {
            width: 24
            height: 24
            scale: glyph.width / 24
            transformOrigin: Item.TopLeft
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                readonly property var p: glyph.paths.length > 0 ? glyph.paths[0] : null
                strokeColor: p ? Qt.alpha(glyph.tint, p.opacity === undefined ? 1 : p.opacity) : "transparent"
                strokeWidth: glyph.strokeWidth
                fillColor: p && p.fill ? glyph.tint : "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: glyph.paths.length > 0 ? glyph.paths[0].d : "" }
            }
            ShapePath {
                readonly property var p: glyph.paths.length > 1 ? glyph.paths[1] : null
                strokeColor: p ? Qt.alpha(glyph.tint, p.opacity === undefined ? 1 : p.opacity) : "transparent"
                strokeWidth: glyph.strokeWidth
                fillColor: p && p.fill ? glyph.tint : "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: glyph.paths.length > 1 ? glyph.paths[1].d : "" }
            }
            ShapePath {
                readonly property var p: glyph.paths.length > 2 ? glyph.paths[2] : null
                strokeColor: p ? Qt.alpha(glyph.tint, p.opacity === undefined ? 1 : p.opacity) : "transparent"
                strokeWidth: glyph.strokeWidth
                fillColor: p && p.fill ? glyph.tint : "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: glyph.paths.length > 2 ? glyph.paths[2].d : "" }
            }
            ShapePath {
                readonly property var p: glyph.paths.length > 3 ? glyph.paths[3] : null
                strokeColor: p ? Qt.alpha(glyph.tint, p.opacity === undefined ? 1 : p.opacity) : "transparent"
                strokeWidth: glyph.strokeWidth
                fillColor: p && p.fill ? glyph.tint : "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: glyph.paths.length > 3 ? glyph.paths[3].d : "" }
            }
        }
    }
    readonly property int waves: muted || draft <= 0 ? 0 : (draft < 34 ? 1 : (draft < 67 ? 2 : 3))
    readonly property bool covered: draft >= 16

    Rectangle {
        visible: root.activeFocus
        anchors.fill: slab
        anchors.margins: -4
        radius: slab.radius + 4
        color: "transparent"
        border.width: 2
        border.color: Theme.accent
    }
    Rectangle {
        id: slab
        anchors.horizontalCenter: parent.horizontalCenter
        y: 8
        width: 46
        height: parent.height - 16
        radius: 16
        color: Theme.v_track
        // A rounded Rectangle's clip is rectangular in Qt Quick. Mask the fill
        // and its glyph to the actual slab silhouette (range.css:52–62).
        layer.enabled: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: roundMask
            maskThresholdMin: 0.0
            maskSpreadAtMin: 1.0
        }
        border.width: 0.5
        border.color: Theme.border

        property real pressScale: Theme.reduce_motion ? 1 : root.dragging ? 1.06 : area.containsMouse ? 1.03 : 1
        property real stretchScale: Theme.reduce_motion ? 1 : 1 + Math.abs(root.stretch)
        property bool stretchDown: false
        transform: Scale {
            origin.x: slab.width / 2
            origin.y: slab.stretchDown ? 0 : slab.height
            xScale: slab.pressScale
            yScale: slab.stretchScale
        }
        Behavior on pressScale {
            enabled: !Theme.reduce_motion
            NumberAnimation {
                duration: Math.round(200 / root.motionSpeed)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
            }
        }
        Behavior on stretchScale {
            enabled: !root.dragging && !Theme.reduce_motion
            NumberAnimation {
                duration: Math.round(200 / root.motionSpeed)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
            }
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: parent.height * Math.max(0, Math.min(1, root.draft / 100))
            color: root.muted ? Theme.text_hint : Theme.accent
            Behavior on height {
                enabled: !root.dragging && !root.direct && !Theme.reduce_motion
                NumberAnimation {
                    duration: Math.round(200 / root.motionSpeed)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
                }
            }
        }
        StrokeGlyph {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 12
            tint: root.covered ? Theme.background : Theme.text_secondary
            paths: root.muted
                ? [{ d: "M3.5 9.5h3.2L11 5.5v13l-4.3-4H3.5z", fill: true }, { d: "M15.5 9.5l5 5m0-5-5 5" }]
                : [{ d: "M3.5 9.5h3.2L11 5.5v13l-4.3-4H3.5z", fill: true },
                   { d: "M14.6 9.6a3.4 3.4 0 0 1 0 4.8", opacity: root.waves >= 1 ? 1 : 0.25 },
                   { d: "M17.2 7.2a6.8 6.8 0 0 1 0 9.6", opacity: root.waves >= 2 ? 1 : 0.25 },
                   { d: "M19.8 4.8a10.2 10.2 0 0 1 0 14.4", opacity: root.waves >= 3 ? 1 : 0.25 }]
        }
    }
    Rectangle {
        id: roundMask
        visible: false
        width: slab.width
        height: slab.height
        radius: slab.radius
        layer.enabled: true
    }
    Timer {
        id: throttle
        interval: 33
        onTriggered: root.commit(Math.round(root.draft), false)
    }
    function setLevel(v, immediateFinal) {
        v = Math.max(0, Math.min(100, Math.round(v)));
        direct = true;
        holdTarget = v;
        holdOff.restart();
        if (immediateFinal) {
            throttle.stop();
            draft = v;
            root.commit(v, true);
            return;
        }
        if (v === draft)
            return;
        draft = v;
        if (!throttle.running) {
            root.commit(v, false);
            throttle.start();
        }
    }
    Keys.onUpPressed: e => { setLevel(draft + 2, true); e.accepted = true; }
    Keys.onRightPressed: e => { setLevel(draft + 2, true); e.accepted = true; }
    Keys.onDownPressed: e => { setLevel(draft - 2, true); e.accepted = true; }
    Keys.onLeftPressed: e => { setLevel(draft - 2, true); e.accepted = true; }
    Keys.onPressed: e => {
        if (e.key === Qt.Key_PageUp) { setLevel(draft + 10, true); e.accepted = true; }
        else if (e.key === Qt.Key_PageDown) { setLevel(draft - 10, true); e.accepted = true; }
        else if (e.key === Qt.Key_Home) { setLevel(0, true); e.accepted = true; }
        else if (e.key === Qt.Key_End) { setLevel(100, true); e.accepted = true; }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        // The grab lasts until release: the horizontal strip Flickable and the page swipe must never take it.
        preventStealing: true
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        property real grabY: 0
        property real grabV: 0
        property bool moved: false
        onPressed: m => {
            grabY = m.y;
            grabV = root.draft;
            moved = false;
            root.direct = true;
        }
        onPositionChanged: m => {
            if (!pressed)
                return;
            const dy = grabY - m.y;
            if (!moved && Math.abs(dy) < 3)
                return;
            moved = true;
            const slabHeight = slab.height * slab.stretchScale;
            const raw = grabV + dy / slabHeight * 100;
            const over = (raw - Math.max(0, Math.min(100, raw))) / 100 * slabHeight;
            slab.stretchDown = over < 0;
            root.stretch = Math.sign(over) * 12 * (1 - Math.exp(-Math.abs(over) / 40)) / slabHeight;
            root.setLevel(raw, false);
        }
        onReleased: m => {
            root.stretch = 0;
            if (!moved) {
                root.setLevel((slab.y + slab.height - m.y) / slab.height * 100, true);
                return;
            }
            throttle.stop();
            const finalV = Math.round(root.draft);
            root.holdTarget = finalV;
            holdOff.restart();
            root.commit(finalV, true);
        }
        onCanceled: {
            root.stretch = 0;
            throttle.stop();
            const finalV = Math.round(root.draft);
            root.holdTarget = finalV;
            holdOff.restart();
            root.commit(finalV, true);
        }
        onWheel: w => root.setLevel(root.draft + (w.angleDelta.y > 0 ? 2 : -2), true)
    }
    // Settle window: keep the local value until the backend catches up (or 1.2 s pass after release).
    Timer {
        id: holdOff
        interval: 1200
        onTriggered: {
            if (area.pressed) {
                holdOff.restart();
                return;
            }
            root.holdTarget = -1;
            root.direct = false;
            root.draft = root.value;
        }
    }
    // While held, a settled backend value must not pull the draft back.
    Connections {
        target: area
        function onPressedChanged() {
            if (!area.pressed && !holdOff.running && root.holdTarget < 0) {
                root.direct = false;
                root.draft = root.value;
            }
        }
    }
}
