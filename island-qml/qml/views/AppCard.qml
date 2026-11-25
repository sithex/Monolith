pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// .card: v-fill slab, 16px radius, 14px padding, optional h3 title (ServiceCard).
Rectangle {
    id: root
    default property alias content: body.data
    property string title
    property int padding: 14
    property int gap: 10
    implicitHeight: inner.implicitHeight + padding * 2
    radius: 16
    color: Theme.v_fill
    border.width: 0.5
    border.color: Theme.v_stroke

    Column {
        id: inner
        x: root.padding
        y: root.padding
        width: root.width - root.padding * 2
        spacing: root.gap
        Text {
            visible: root.title !== ""
            width: parent.width
            text: root.title
            color: Theme.text
            font.family: Theme.font_family
            font.pixelSize: 14
            font.weight: Font.DemiBold
            elide: Text.ElideRight
        }
        Column {
            id: body
            width: parent.width
            spacing: root.gap
        }
    }
}
