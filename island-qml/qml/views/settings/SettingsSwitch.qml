pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Pill toggle switch matching Tauri UI v5.4.1 (removed)
Item {
    id: root

    property bool checked: false
    property bool small: false
    property bool controlEnabled: true
    property bool clickSound: true
    signal toggled(bool nextChecked)

    implicitWidth: small ? 34 : 44
    implicitHeight: small ? 20 : 24
    opacity: controlEnabled ? 1.0 : 0.4

    Rectangle {
        id: track
        anchors.fill: parent
        radius: height / 2
        color: root.checked ? Theme.accent : Theme.v_track
        border.width: 1
        border.color: root.checked ? Theme.accent : Theme.v_stroke_hi

        Behavior on color {
            enabled: !Theme.reduce_motion
            ColorAnimation { duration: Math.round(200 / Math.max(0.5, Theme.animation_speed / 100.0)) }
        }

        Rectangle {
            id: knob
            readonly property real pad: 2
            readonly property real knobSize: root.small ? 16 : 20
            width: mouse.pressed && root.controlEnabled ? knobSize * 1.1 : knobSize
            height: knobSize
            radius: knobSize / 2
            y: (parent.height - height) / 2
            x: root.checked ? (parent.width - width - pad) : pad
            color: "#ffffff"

            Behavior on x {
                enabled: !Theme.reduce_motion
                NumberAnimation { duration: Math.round(150 / Math.max(0.5, Theme.animation_speed / 100.0)); easing.type: Easing.OutCubic }
            }
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.controlEnabled
        cursorShape: root.controlEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPressed: if (root.clickSound) Shell.play_click(false)
        onClicked: root.toggled(!root.checked)
    }
}
