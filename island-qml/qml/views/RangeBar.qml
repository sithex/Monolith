pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// .pill-range: 20px hit area, rail inset 3px, accent fill, grip tick. Keeps a local draft while dragging.
// commit(value, final): throttled to ~90 ms while dragging (live), always once on release.
Item {
    id: root
    property real from: 0
    property real to: 100
    property real value: 0
    property bool live: true
    readonly property bool dragging: area.pressed
    property real draft: value
    signal commit(real value, bool final)
    implicitWidth: 160
    implicitHeight: 20
    opacity: enabled ? 1 : 0.4

    onValueChanged: if (!area.pressed)
        draft = value
    readonly property real ratio: to > from ? Math.max(0, Math.min(1, (draft - from) / (to - from))) : 0

    Rectangle {
        id: track
        x: 0
        y: 3
        width: parent.width
        height: parent.height - 6
        radius: 10
        color: Theme.v_track
        clip: true
        transform: Scale {
            origin.x: track.width / 2
            origin.y: track.height / 2
            // range.css: the rail swells 14 -> 20 px on hover / drag (--dur-press, --ease-out).
            yScale: root.dragging || area.containsMouse ? 1.428571 : 1
            Behavior on yScale {
                enabled: !Theme.reduce_motion
                NumberAnimation {
                    duration: 120
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
                }
            }
        }
        Rectangle {
            width: parent.width * root.ratio
            height: parent.height
            color: Theme.accent
        }
        // .pill-range-grip::after: 3 x 10 tick centred on 3 px + ratio * (width - 6).
        Rectangle {
            x: 3 + root.ratio * (root.width - 6) - 1.5
            anchors.verticalCenter: parent.verticalCenter
            width: 3
            height: 10
            radius: 1
            color: Theme.background
        }
    }
    Timer {
        id: throttle
        interval: 90
        onTriggered: root.commit(root.draft, false)
    }
    function setFrom(x) {
        const r = Math.max(0, Math.min(1, x / width));
        const v = Math.round(from + r * (to - from));
        if (v === draft)
            return;
        draft = v;
        if (live && !throttle.running) {
            root.commit(v, false);
            throttle.start();
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onPressed: m => root.setFrom(m.x)
        onPositionChanged: m => root.setFrom(m.x)
        onReleased: {
            throttle.stop();
            root.commit(root.draft, true);
        }
    }
}
