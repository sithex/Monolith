pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// .file-row.card: kind icon, title + secondary lines (+ optional warning, progress bar), row actions.
// actions = [{ text, variant, id }]; action(id) fires on click.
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
    // --ui-amber: the warning tone (darker on light skins so it keeps contrast).
    readonly property color amber: Theme.is_light ? "#9a6700" : "#ffb000"
    signal action(string id)

    implicitHeight: Math.max(54, content.implicitHeight + 20)
    radius: 16
    color: Theme.v_fill
    border.width: 0.5
    border.color: Theme.v_stroke
    opacity: dim ? 0.6 : 1

    Rectangle {
        id: kind
        x: 12
        y: 12
        width: 30
        height: 30
        radius: 10
        color: Qt.alpha(Theme.accent, 0.16)
        IslandIcon {
            anchors.centerIn: parent
            name: root.icon
            size: 18
            tintColor: Theme.accent
        }
    }
    Column {
        id: content
        x: 52
        y: 10
        width: parent.width - 52 - acts.width - 20
        spacing: 2
        Text {
            width: parent.width
            text: root.title
            elide: Text.ElideMiddle
            color: Theme.text
            font.family: Theme.font_family
            font.pixelSize: 13
            font.weight: Font.DemiBold
        }
        Text {
            visible: root.line1 !== ""
            width: parent.width
            text: root.line1
            elide: Text.ElideMiddle
            color: Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 11
        }
        Text {
            visible: root.line2 !== ""
            width: parent.width
            text: root.line2
            elide: Text.ElideRight
            color: Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 11
        }
        Text {
            visible: root.warn !== ""
            width: parent.width
            text: root.warn
            color: root.amber
            font.family: Theme.font_family
            font.pixelSize: 11
        }
        Rectangle {
            visible: root.progress >= 0
            width: parent.width
            height: 4
            radius: 2
            color: Theme.v_track
            Rectangle {
                width: parent.width * Math.max(0, Math.min(100, root.progress)) / 100
                height: parent.height
                radius: 2
                color: Theme.accent
            }
        }
    }
    Row {
        id: acts
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6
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
