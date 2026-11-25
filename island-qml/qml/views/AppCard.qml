pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// .card (surface.css:101,106): 6 % glass slab (text 6 % on light tones), 16px radius, 14px padding, 13px/600
// h3 title with a 19.5px line, 10px gap. WebKit paints the .5px border as one device pixel.
Rectangle {
    id: root
    default property alias content: body.data
    property string title
    property int padding: 14
    property int gap: 10
    property int padY: padding
    readonly property real hairline: 1 / Math.max(1, Screen.devicePixelRatio)
    implicitHeight: inner.implicitHeight + padY * 2
    radius: 16
    color: Theme.translucent ? (Theme.is_light ? Qt.alpha(Theme.text, 0.06) : Qt.rgba(1, 1, 1, 0.06)) : Theme.v_fill
    border.width: hairline
    border.color: Theme.translucent ? (Theme.is_light ? Qt.alpha(Theme.text, 0.08) : Qt.rgba(1, 1, 1, 0.08)) : Theme.v_stroke

    Column {
        id: inner
        x: root.padding
        y: root.padY
        width: root.width - root.padding * 2
        spacing: root.gap
        Text {
            visible: root.title !== ""
            width: parent.width
            text: root.title
            color: Theme.text
            font.family: Theme.font_family
            font.pixelSize: 13
            font.weight: Font.DemiBold
            lineHeightMode: Text.FixedHeight
            lineHeight: 19.5
            elide: Text.ElideRight
        }
        Column {
            id: body
            width: parent.width
            spacing: root.gap
        }
    }
}
