pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import com.monolith.island 1.0

// .pill-range: 20px hit area, rail inset 3px, accent fill, grip tick. Keeps a local draft while dragging.
// commit(value, final): throttled to ~90 ms while dragging (live), always once on release.
Item {
    id: root
    property real from: 0
    property real to: 100
    property real value: 0
    property bool live: true
    property real stepSize: 1
    property int throttleMs: 90
    signal drafted(var value)  // DraftRange onDraft: the draft while interacting, null on release
    readonly property bool dragging: area.pressed
    readonly property bool hovered: area.containsMouse
    readonly property real motionSpeed: Math.max(0.5, Math.min(2, Theme.animation_speed / 100))
    property real draft: value
    signal commit(real value, bool final)
    implicitWidth: 160
    implicitHeight: 20
    opacity: enabled ? 1 : 0.4
    activeFocusOnTab: true

    onValueChanged: if (!area.pressed)
        draft = value
    readonly property real ratio: to > from ? Math.max(0, Math.min(1, (draft - from) / (to - from))) : 0
    property real shownRatio: ratio
    Behavior on shownRatio {
        enabled: !root.dragging && !Theme.reduce_motion
        NumberAnimation {
            duration: Math.round(200 / root.motionSpeed)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
        }
    }

    // range.css:36: outline stays on the track without shifting the hitbox.
    Rectangle {
        visible: root.activeFocus
        x: track.x - 4
        y: track.y - 4
        width: track.width + 8
        height: track.height + 8
        radius: track.radius + 4
        color: "transparent"
        border.width: 2
        border.color: Theme.accent
    }
    Rectangle {
        id: track
        x: 0
        y: 3
        width: parent.width
        height: parent.height - 6
        radius: 10
        color: Theme.v_track
        // .pill-range-track is overflow:hidden over a rounded rect. A rounded Rectangle's clip is
        // rectangular in Qt Quick, so the fill is drawn already cut to the stadium (fillSvg) instead.
        transform: Scale {
            origin.x: track.width / 2
            origin.y: track.height / 2
            // range.css:76-82: the rail swells 14 -> 20 px on hover / drag (--dur-press, --ease-out) without moving the hitbox.
            yScale: Theme.reduce_motion ? 1 : (root.dragging || area.containsMouse ? 1.428571 : 1)
            Behavior on yScale {
                enabled: !Theme.reduce_motion
                NumberAnimation {
                    duration: Math.round(120 / root.motionSpeed)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
                }
            }
        }
        // .pill-range-fill: accent rect, scaleX(ratio) from the left, cut by the rounded track.
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: -1
                fillColor: Theme.accent
                PathSvg { path: root.fillSvg(root.shownRatio * track.width, track.width, track.height, Math.min(track.radius, track.height / 2)) }
            }
        }
        // .pill-range-grip::after: 3 wide, top/bottom 25% of the 14 px rail (7 px), radius 1, --ui-on-accent,
        // centred on 3 px + ratio * (width - 6). It scales with the rail.
        Rectangle {
            x: 3 + root.shownRatio * (root.width - 6) - 1.5
            anchors.verticalCenter: parent.verticalCenter
            width: 3
            height: track.height / 2
            radius: 1
            color: Theme.background
        }
    }
    // The part of a w-wide fill that lies inside a W x h stadium of radius r (h = 2r), as SVG path data.
    function fillSvg(w, W, h, r): string {
        if (w <= 0 || W < 2 * r)
            return "";
        w = Math.min(w, W);
        if (w < r) {
            const dy = Math.sqrt(r * r - (r - w) * (r - w));
            return "M " + w + " " + (r - dy) + " A " + r + " " + r + " 0 0 0 " + w + " " + (r + dy) + " Z";
        }
        if (w <= W - r)
            return "M " + r + " 0 L " + w + " 0 L " + w + " " + h + " L " + r + " " + h + " A " + r + " " + r + " 0 0 1 " + r + " 0 Z";
        const dx = w - (W - r);
        const dy = Math.sqrt(Math.max(0, r * r - dx * dx));
        return "M " + r + " 0 L " + (W - r) + " 0 A " + r + " " + r + " 0 0 1 " + w + " " + (r - dy)
            + " L " + w + " " + (r + dy) + " A " + r + " " + r + " 0 0 1 " + (W - r) + " " + h
            + " L " + r + " " + h + " A " + r + " " + r + " 0 0 1 " + r + " 0 Z";
    }
    Timer {
        id: throttle
        interval: root.throttleMs
        onTriggered: root.commit(root.draft, false)
    }
    function snap(raw) {
        const c = Math.max(from, Math.min(to, raw));
        if (stepSize <= 0)
            return c;
        // toFixed avoids drift such as 0.30000000000000004 for fractional steps
        return Number((from + Math.round((c - from) / stepSize) * stepSize).toFixed(stepSize < 1 ? 2 : 0));
    }
    function setFrom(x) {
        const r = Math.max(0, Math.min(1, x / width));
        const v = snap(from + r * (to - from));
        if (v === draft)
            return;
        draft = v;
        root.drafted(v);
        if (live && !throttle.running) {
            root.commit(v, false);
            throttle.start();
        }
    }
    function stepBy(delta) {
        const v = snap(draft + delta * stepSize);
        if (v === draft)
            return;
        draft = v;
        root.commit(v, true);
    }
    Keys.onLeftPressed: e => { stepBy(-1); e.accepted = true; }
    Keys.onDownPressed: e => { stepBy(-1); e.accepted = true; }
    Keys.onRightPressed: e => { stepBy(1); e.accepted = true; }
    Keys.onUpPressed: e => { stepBy(1); e.accepted = true; }
    Keys.onPressed: e => {
        if (e.key === Qt.Key_PageUp) { stepBy(10); e.accepted = true; }
        else if (e.key === Qt.Key_PageDown) { stepBy(-10); e.accepted = true; }
        else if (e.key === Qt.Key_Home) { stepBy(from - draft); e.accepted = true; }
        else if (e.key === Qt.Key_End) { stepBy(to - draft); e.accepted = true; }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        cursorShape: Qt.SizeHorCursor
        onPressed: m => root.setFrom(m.x)
        onPositionChanged: m => { if (pressed) root.setFrom(m.x); }
        onReleased: {
            throttle.stop();
            root.commit(root.draft, true);
            root.drafted(null);
        }
        onCanceled: {
            throttle.stop();
            root.commit(root.draft, true);
            root.drafted(null);
        }
    }
}
