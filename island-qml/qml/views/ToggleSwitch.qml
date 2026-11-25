pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// .switch-track: 44x24 capsule, accent when on, neutral knob.
Rectangle {
    id: root
    property bool checked: false
    signal toggled(bool on)
    implicitWidth: 44
    implicitHeight: 24
    radius: 12
    color: checked ? Theme.accent : Theme.v_track
    border.width: 1
    border.color: Theme.v_stroke_hi
    opacity: enabled ? 1 : 0.4
    Rectangle {
        y: 2
        x: root.checked ? parent.width - width - 4 : 2
        width: 18
        height: 18
        radius: 9
        color: "#ffffff"
        Behavior on x {
            NumberAnimation {
                duration: Theme.reduce_motion ? 0 : 160
                easing.type: Easing.OutCubic
            }
        }
    }
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggled(!root.checked)
    }
}
