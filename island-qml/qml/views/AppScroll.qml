pragma ComponentBehavior: Bound
import QtQuick

// Scrolling page body shared by the app sub-views: children stack in a column with the 14px app gap
// (.app-stack); implicitHeight follows the content up to maxHeight, beyond that the page scrolls.
Item {
    id: root
    default property alias content: col.data
    property int maxHeight: 440
    property alias spacing: col.spacing
    implicitHeight: Math.min(maxHeight, col.implicitHeight + 8)

    Flickable {
        anchors.fill: parent
        contentWidth: width
        contentHeight: col.implicitHeight + 8
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: col
            x: 4
            y: 4
            width: parent.width - 8
            spacing: 14
        }
    }
}
