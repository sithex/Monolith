import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

// Cards-style surface for the Live tab: darker than the plain card, 1 px hairline, 12 px radius, 16 px padding.
Rectangle {
    id: root
    default property alias content: body.data
    property int pad: 16
    property real bodySpacing: 10
    property string ariaLabel: ""
    implicitHeight: body.implicitHeight + 2 * pad
    implicitWidth: body.implicitWidth + 2 * pad
    radius: 12
    color: Theme.is_light ? Qt.alpha(Theme.text, .035) : Qt.alpha(Theme.background, .38)
    border.width: 1
    border.color: Theme.is_light ? Qt.alpha(Theme.text, .12) : Qt.alpha(Theme.text, .09)
    Accessible.role: Accessible.Grouping
    Accessible.name: ariaLabel
    ColumnLayout {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: root.pad
        spacing: root.bodySpacing
    }
}
