pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// iOS-style vertical fader: 46px slab, fill from the bottom, level glyph inside; tap jumps to the level,
// drag follows the pointer. Commits are throttled to ~30 Hz and always flushed on release.
Item {
    id: root
    property real value: 0
    property bool muted: false
    property real draft: value
    readonly property bool dragging: area.pressed
    signal commit(int value)
    implicitWidth: 52
    implicitHeight: 160
    onValueChanged: if (!area.pressed)
        draft = value

    Rectangle {
        id: slab
        anchors.horizontalCenter: parent.horizontalCenter
        y: 8
        width: 46
        height: parent.height - 16
        radius: 16
        color: Theme.v_track
        clip: true
        border.width: 0.5
        border.color: Theme.border
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: parent.height * Math.max(0, Math.min(1, root.draft / 100))
            color: root.muted ? Theme.text_hint : Theme.accent
        }
        IslandIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 12
            name: root.muted || root.draft <= 0 ? "volumeOff" : "volume"
            size: 20
            tintColor: slab.height * root.draft / 100 > 32 ? Theme.background : Theme.text_secondary
        }
    }
    Timer {
        id: throttle
        interval: 33
        onTriggered: root.commit(Math.round(root.draft))
    }
    function setFrom(y) {
        const v = Math.max(0, Math.min(100, Math.round((slab.y + slab.height - y) / slab.height * 100)));
        if (v === draft)
            return;
        draft = v;
        if (!throttle.running) {
            root.commit(v);
            throttle.start();
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onPressed: m => root.setFrom(m.y)
        onPositionChanged: m => root.setFrom(m.y)
        onReleased: {
            throttle.stop();
            root.commit(Math.round(root.draft));
        }
    }
}
