pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import com.monolith.island 1.0

// Pill dropdown matching island-tauri/ui/island/components/Dropdown.tsx & dropdown.css
Item {
    id: root

    property string value: ""
    property string placeholder: "Choose..."
    property string iconName: ""
    property string prefix: ""
    property var options: [] // [{ value: string, label: string, hint?: string }]
    property bool controlEnabled: true
    property bool compact: false
    property real menuMinWidth: 0

    signal selected(string nextValue)

    implicitWidth: compact ? 140 : 210
    implicitHeight: compact ? 28 : 32
    opacity: controlEnabled ? 1.0 : 0.4

    readonly property var currentOption: {
        for (let i = 0; i < options.length; i++) {
            if (options[i].value === value) return options[i];
        }
        return null;
    }

    Rectangle {
        id: trigger
        anchors.fill: parent
        radius: height / 2
        color: popup.visible || triggerMouse.containsMouse ? Theme.v_fill_hi : Theme.v_fill
        border.width: 0

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: root.compact ? 10 : 14
            anchors.rightMargin: root.compact ? 8 : 10
            spacing: 6

            IslandIcon {
                visible: root.iconName !== ""
                name: root.iconName
                size: 14
                tintColor: Theme.text
                hovered: triggerMouse.containsMouse
            }

            Text {
                visible: root.prefix !== ""
                text: root.prefix
                color: Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: root.compact ? 11 : 13
            }

            Text {
                Layout.fillWidth: true
                text: root.currentOption ? root.currentOption.label : root.placeholder
                color: root.currentOption ? Theme.text : Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: root.compact ? 11 : 13
                font.weight: root.currentOption ? Font.DemiBold : Font.Normal
                elide: Text.ElideRight
            }

            Text {
                text: popup.visible ? "\u25b4" : "\u25be"
                color: Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: 11
            }
        }

        MouseArea {
            id: triggerMouse
            anchors.fill: parent
            enabled: root.controlEnabled
            hoverEnabled: true
            cursorShape: root.controlEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: {
                if (popup.visible) popup.close();
                else popup.open();
            }
        }
    }

    Popup {
        id: popup
        width: Math.max(root.width, root.menuMinWidth)
        x: root.width - width
        y: root.height + 6
        padding: 6
        modal: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent

        background: Rectangle {
            radius: 16
            color: Theme.raised
            border.width: 1
            border.color: Theme.border
        }

        contentItem: ListView {
            id: menuList
            implicitWidth: popup.availableWidth
            implicitHeight: Math.min(240, contentHeight)
            clip: true
            model: root.options
            boundsBehavior: Flickable.StopAtBounds

            delegate: Rectangle {
                id: optRow
                required property var modelData
                required property int index
                width: menuList.width
                height: 34
                radius: 10
                color: optMouse.containsMouse ? Theme.v_hover : "transparent"

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 8
                    spacing: 6

                    Text {
                        Layout.fillWidth: true
                        text: optRow.modelData.label || ""
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    Text {
                        visible: !!optRow.modelData.hint
                        text: optRow.modelData.hint || ""
                        color: Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }

                    Text {
                        visible: optRow.modelData.value === root.value
                        text: "\u2713"
                        color: Theme.accent
                        font.family: Theme.font_family
                        font.pixelSize: 13
                        font.weight: Font.Bold
                    }
                }

                MouseArea {
                    id: optMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const chosen = optRow.modelData.value;
                        popup.close();
                        if (chosen !== root.value) {
                            root.selected(chosen);
                        }
                    }
                }
            }
        }
    }
}
