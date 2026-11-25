import QtQuick
import QtQuick.Controls.Basic
import com.monolith.island 1.0

TextField {
    id: field
    color: Theme.text
    placeholderTextColor: Theme.text_secondary
    selectionColor: Theme.accent
    font.family: Theme.font_family
    font.pixelSize: 13
    leftPadding: 10
    rightPadding: 10
    implicitHeight: 32
    background: Rectangle {
        radius: 8
        color: Theme.v_fill_soft
        border.width: 1
        border.color: field.activeFocus ? Theme.accent : Theme.v_stroke
    }
}
