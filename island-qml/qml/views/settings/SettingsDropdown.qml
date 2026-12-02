pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import com.monolith.island 1.0

// Pill dropdown matching Tauri UI v5.4.1 (removed)
Item {
    id: root

    property string value: ""
    property string placeholder: "Choose..."
    property string iconName: ""
    property string prefix: ""
    property var options: [] // [{ value: string, label: string, hint?: string }]
    property bool controlEnabled: true
    property bool compact: false
    property bool keyboardNavigation: false
    property real menuMinWidth: 0

    signal selected(string nextValue)

    implicitWidth: compact ? 140 : 210
    implicitHeight: compact ? 28 : 32
    opacity: controlEnabled ? 1.0 : 0.4
    activeFocusOnTab: controlEnabled && keyboardNavigation

    Keys.enabled: controlEnabled && keyboardNavigation
    Keys.onPressed: event => {
        if ([Qt.Key_Space, Qt.Key_Return, Qt.Key_Enter, Qt.Key_Down, Qt.Key_Up].includes(event.key)) {
            popup.open();
            event.accepted = true;
        }
    }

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
        border.width: root.keyboardNavigation && root.activeFocus ? 1 : 0
        border.color: Theme.accent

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
                if (root.keyboardNavigation)
                    root.forceActiveFocus(Qt.MouseFocusReason);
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
        onOpened: {
            if (root.keyboardNavigation) {
                menuList.currentIndex = Math.max(0, root.options.findIndex(o => o.value === root.value));
                menuList.forceActiveFocus();
            }
        }
        function choose(value) {
            close();
            if (value !== root.value)
                root.selected(value);
        }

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
            Keys.enabled: root.keyboardNavigation
            Keys.onPressed: event => {
                const option = root.options[menuList.currentIndex];
                if (option && [Qt.Key_Space, Qt.Key_Return, Qt.Key_Enter].includes(event.key)) {
                    popup.choose(option.value);
                    event.accepted = true;
                }
            }

            delegate: Rectangle {
                id: optRow
                required property var modelData
                required property int index
                width: menuList.width
                height: 34
                radius: 10
                color: optMouse.containsMouse || (root.keyboardNavigation && ListView.isCurrentItem)
                    ? Theme.v_hover : "transparent"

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
                    onClicked: popup.choose(optRow.modelData.value)
                }
            }
        }
    }
}
