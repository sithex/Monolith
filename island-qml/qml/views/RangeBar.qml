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
            yScale: root.dragging ? 1.428571 : 1
        }
        Rectangle {
            width: parent.width * root.ratio
            height: parent.height
            color: Theme.accent
            Rectangle {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 3
                height: parent.height * 0.5
                radius: 1
                color: Theme.background
                visible: root.ratio > 0
            }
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
