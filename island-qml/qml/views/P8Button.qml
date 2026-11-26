import QtQuick
import QtQuick.Controls.Basic
import com.monolith.island 1.0

Button {
    id: control
    property bool selected: false
    property bool primary: false
    property bool danger: false
    property bool softDanger: false
    hoverEnabled: true
    leftPadding: 11
    rightPadding: 11
    topPadding: 5
    bottomPadding: 5
    opacity: enabled ? 1 : 0.4
    scale: feedback.pressScale
    ButtonFeedback {
        id: feedback
        anchors.fill: parent
        down: control.down
        keyboardFocus: control.visualFocus
        corner: 8
    }
    Accessible.role: Accessible.Button
    contentItem: P8Text {
        text: control.text
        color: control.primary ? (Theme.is_light ? "#ffffff" : Theme.background) : (control.danger || control.softDanger) ? Theme.error : Theme.text
        font.weight: (control.selected || control.primary) ? Font.DemiBold : Font.Normal
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
    background: Rectangle {
        radius: 8
        color: control.primary
            ? (control.hovered ? Qt.lighter(Theme.accent, 1.08) : Theme.accent)
            : control.softDanger
                ? Qt.alpha(Theme.error, control.down ? 0.24 : control.hovered ? 0.2 : 0.14)
                : (control.down || control.selected ? Theme.v_fill_hi : control.hovered ? Theme.v_hover : Theme.v_fill_soft)
        Behavior on color {
            enabled: !Theme.reduce_motion
            ColorAnimation { duration: Math.round(150 / feedback.speed); easing.type: Easing.BezierSpline; easing.bezierCurve: [.25, .1, .25, 1, 1, 1] }
        }
    }
}
