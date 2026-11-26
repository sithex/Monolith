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
    implicitHeight: 33
    background: Rectangle {
        radius: 10
        color: Theme.v_fill
        border.width: field.activeFocus ? 1 : 0.5
        border.color: field.activeFocus ? Theme.accent : Theme.v_stroke
    }
}
