import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

// .ai-card (ai-stats.css, with .al-live's tighter padding when `compact`).
Rectangle {
    id: root
    default property alias content: body.data
    property bool compact: false
    property string ariaLabel: ""
    implicitHeight: body.implicitHeight + (compact ? 16 : 24)
    implicitWidth: body.implicitWidth + 24
    radius: 16
    color: Theme.v_fill
    clip: true
    Accessible.role: Accessible.Grouping
    Accessible.name: ariaLabel
    ColumnLayout {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 12
        anchors.topMargin: root.compact ? 8 : 12
        spacing: 0
    }
}
