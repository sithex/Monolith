pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// .file-row.card (workshop-apps.css): padding 14, gap 12, 24px kind icon, row-content (13/600 title + 11px
// hint lines), row-actions (gap 4). wrap (the shelf): content has a 180px basis, so the actions drop to their
// own right-aligned line when they do not fit beside it. actions = [{ text, variant, id }].
Rectangle {
    id: root
    property string icon: "note"
    property string title
    property string line1
    property string line2
    property string warn
    property real progress: -1
    property var actions: []
    property bool dim: false
    property bool wrap: false
    property bool accentIcon: false
    signal action(string id)

    readonly property real inner: width - 30
    readonly property real actsW: acts.implicitWidth
    readonly property bool wrapped: wrap && 24 + 12 + 180 + 12 + actsW > inner
    readonly property real contentW: wrapped ? inner - 36 : inner - 36 - (actsW > 0 ? 12 + actsW : 0)
    readonly property real lineH: wrapped ? content.implicitHeight : Math.max(content.implicitHeight, acts.implicitHeight)

    implicitHeight: 30 + (wrapped ? content.implicitHeight + 12 + acts.implicitHeight : lineH)
    radius: 16
    color: Theme.translucent ? (Theme.is_light ? Qt.alpha(Theme.text, 0.06) : Qt.rgba(1, 1, 1, 0.06)) : Theme.v_fill
    border.width: 1 / Math.max(1, Screen.devicePixelRatio)
    border.color: Theme.translucent ? (Theme.is_light ? Qt.alpha(Theme.text, 0.08) : Qt.rgba(1, 1, 1, 0.08)) : Theme.v_stroke
    opacity: dim ? 0.75 : 1

    IslandIcon {
        x: 14
        y: 14 + (root.wrapped ? content.implicitHeight : root.lineH) / 2 - 12
        name: root.icon
        size: 24
        tintColor: root.accentIcon ? Theme.accent : Theme.accent
    }
    Column {
        id: content
        x: 14 + 36
        y: 14 + (root.wrapped ? 0 : (root.lineH - implicitHeight) / 2)
        width: root.contentW
        Text {
            width: parent.width
            text: root.title
            elide: Text.ElideMiddle
            color: Theme.text
            font.family: Theme.font_family
            font.pixelSize: 13
            font.weight: Font.DemiBold
            lineHeightMode: Text.FixedHeight
            lineHeight: 19.5
            topPadding: 0
        }
        Text {
            visible: root.line1 !== ""
            width: parent.width
            text: root.line1
            elide: Text.ElideMiddle
            color: Theme.text_hint
            font.family: Theme.font_family
            font.pixelSize: 11
            lineHeightMode: Text.FixedHeight
            lineHeight: 16.5
        }
        Text {
            visible: root.line2 !== ""
            width: parent.width
            text: root.line2
            elide: Text.ElideRight
            color: Theme.text_hint
            font.family: Theme.font_family
            font.pixelSize: 11
            lineHeightMode: Text.FixedHeight
            lineHeight: 16.5
        }
        Text {
            visible: root.warn !== ""
            width: parent.width
            text: root.warn
            color: Theme.text_hint
            font.family: Theme.font_family
            font.pixelSize: 11
            lineHeightMode: Text.FixedHeight
            lineHeight: 16.5
        }
        Item {
            visible: root.progress >= 0
            width: parent.width
            height: 10
            Rectangle {
                y: 6
                width: parent.width
                height: 4
                radius: 2
                color: Theme.border
                clip: true
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(100, root.progress)) / 100
                    height: parent.height
                    color: Theme.accent
                }
            }
        }
    }
    Row {
        id: acts
        x: root.width - 14 - width
        y: root.wrapped ? 14 + content.implicitHeight + 12 : 14 + (root.lineH - height) / 2
        spacing: 4
        Repeater {
            model: root.actions
            delegate: AppButton {
                required property var modelData
                text: modelData.text
                variant: modelData.variant
                onClicked: root.action(modelData.id)
            }
        }
    }
}
