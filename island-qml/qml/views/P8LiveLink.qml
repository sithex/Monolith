import QtQuick
import QtQuick.Controls.Basic
import com.monolith.island 1.0

// Flat text button: .al-link, .al-copy, .al-top-row, .al-agent-line. `hint` tints it like the CSS hint colour.
AbstractButton {
    id: root
    property bool hint: true
    property bool strong: false
    property string tip: ""
    property int horizontalAlignment: Text.AlignLeft
    hoverEnabled: true
    padding: 0
    Accessible.role: Accessible.Button
    Accessible.name: tip !== "" ? tip : text
    implicitWidth: label.implicitWidth
    implicitHeight: label.implicitHeight + 2
    contentItem: P8LiveText {
        id: label
        text: root.text
        color: root.hovered ? Theme.text : root.hint ? Theme.text_hint : Theme.text
        font.weight: root.strong ? Font.DemiBold : Font.Normal
        horizontalAlignment: root.horizontalAlignment
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
    background: Rectangle {
        color: "transparent"
        radius: 4
        border.width: root.visualFocus ? 1 : 0
        border.color: Theme.accent
    }
    ToolTip.visible: hovered && tip !== ""
    ToolTip.text: tip
    ToolTip.delay: 400
}
