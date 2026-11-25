pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Dropdown: a field showing the current choice; clicking unfolds the options inline below it
// (the island is one surface, so no popup window). options = [{value, label}, ...].
Item {
    id: root
    property var options: []
    property var current: null
    property string placeholder: "Choose…"
    property bool open: false
    signal picked(string value)
    readonly property string currentLabel: {
        for (const o of options) {
            if (o.value === current)
                return o.label;
        }
        return placeholder;
    }
    implicitWidth: 200
    implicitHeight: 30 + (open ? list.height + 4 : 0)

    Rectangle {
        id: field
        width: parent.width
        height: 30
        radius: 10
        color: fieldArea.containsMouse ? Theme.v_hover : Theme.v_fill
        border.width: 0.5
        border.color: root.open ? Theme.accent : Theme.v_stroke
        Text {
            anchors.left: parent.left
            anchors.leftMargin: 10
            anchors.right: chevron.left
            anchors.verticalCenter: parent.verticalCenter
            text: root.currentLabel
            elide: Text.ElideRight
            color: root.current === null ? Theme.text_hint : Theme.text
            font.family: Theme.font_family
            font.pixelSize: 12
        }
        Text {
            id: chevron
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            text: root.open ? "▴" : "▾"
            color: Theme.text_secondary
            font.pixelSize: 11
        }
        MouseArea {
            id: fieldArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.open = !root.open
        }
    }
    Rectangle {
        id: list
        visible: root.open
        y: 34
        width: parent.width
        height: opts.implicitHeight + 8
        radius: 10
        color: Theme.raised
        border.width: 0.5
        border.color: Theme.v_stroke_hi
        Column {
            id: opts
            x: 4
            y: 4
            width: parent.width - 8
            Repeater {
                model: root.options
                delegate: Rectangle {
                    id: opt
                    required property var modelData
                    width: opts.width
                    height: 28
                    radius: 6
                    color: optArea.containsMouse ? Theme.v_hover : "transparent"
                    Text {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        verticalAlignment: Text.AlignVCenter
                        text: opt.modelData.label
                        elide: Text.ElideRight
                        color: opt.modelData.value === root.current ? Theme.accent : Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 12
                    }
                    MouseArea {
                        id: optArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.open = false;
                            root.picked(opt.modelData.value);
                        }
                    }
                }
            }
        }
    }
}
