import QtQuick
import QtQuick.Controls.Basic
import com.monolith.island 1.0

Button {
    id: control
    property bool selected: false
    property bool danger: false
    hoverEnabled: true
    leftPadding: 11
    rightPadding: 11
    topPadding: 6
    bottomPadding: 6
    opacity: enabled ? 1 : 0.45
    Accessible.role: Accessible.Button
    contentItem: P8Text {
        text: control.text
        color: control.danger ? Theme.error : Theme.text
        font.weight: control.selected ? Font.DemiBold : Font.Normal
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
    background: Rectangle {
        radius: 8
        color: control.down || control.selected ? Theme.v_fill_hi : control.hovered ? Theme.v_hover : Theme.v_fill_soft
        border.width: 1
        border.color: control.visualFocus ? Theme.accent : Theme.v_stroke
    }
}
