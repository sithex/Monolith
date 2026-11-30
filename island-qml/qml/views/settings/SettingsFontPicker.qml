pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import com.monolith.island 1.0

Item {
    id: root

    property string label: "Font"
    property string value: ""
    property var fonts: null
    property string errorText: ""
    property Item anchorRoot: null

    signal changeFont(string family)

    implicitWidth: 240
    implicitHeight: mainCol.implicitHeight

    property bool menuOpen: false
    property bool monoOnly: false
    property string query: ""
    property string draft: value
    property bool editingDraft: false

    onValueChanged: {
        if (!editingDraft) draft = value;
    }

    function normalizedFonts() {
        let list = Array.isArray(fonts) ? fonts : [];
        let q = query.trim().toLowerCase();
        let out = [];
        for (let i = 0; i < list.length; ++i) {
            let item = list[i];
            if (!item || !item.name) continue;
            if (monoOnly && !item.monospace) continue;
            if (q && String(item.name).toLowerCase().indexOf(q) < 0) continue;
            out.push(item);
        }
        return out;
    }

    function commitDraft() {
        editingDraft = false;
        let v = draft.trim();
        if (v !== value) changeFont(v);
    }

    ColumnLayout {
        id: mainCol
        anchors.fill: parent
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Rectangle {
                id: trigger
                Layout.fillWidth: true
                Layout.preferredHeight: 30 // dropdown.css: trigger height
                radius: 8
                color: triggerArea.containsMouse ? Theme.v_hover : Theme.v_fill
                border.width: 1
                border.color: root.menuOpen ? Theme.accent : Theme.v_stroke_hi

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 8
                    spacing: 6

                    Text {
                        text: root.value !== "" ? root.value : "Default (DejaVu Sans Mono)"
                        color: Theme.text
                        font.family: root.value !== "" ? root.value : Theme.mono_family
                        font.pixelSize: 12
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        text: root.menuOpen ? "▲" : "▼"
                        color: Theme.text_secondary
                        font.pixelSize: 9
                    }
                }

                MouseArea {
                    id: triggerArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (pickerPopup.visible) {
                            pickerPopup.close();
                        } else {
                            root.query = "";
                            pickerPopup.open();
                        }
                    }
                }
            }

            SettingsButton {
                visible: root.value !== ""
                text: "Default"
                variant: "quiet"
                onClicked: {
                    root.draft = "";
                    root.changeFont("");
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            visible: root.fonts === null || (Array.isArray(root.fonts) && root.fonts.length === 0) || root.errorText !== ""

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                radius: 8
                color: Qt.rgba(Qt.color(Theme.background).r, Qt.color(Theme.background).g, Qt.color(Theme.background).b, 0.55)
                border.width: 1
                border.color: fallbackInput.activeFocus ? Theme.accent : Theme.v_stroke_hi

                TextInput {
                    id: fallbackInput
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    verticalAlignment: TextInput.AlignVCenter
                    text: root.draft
                    color: Theme.text
                    font.family: Theme.mono_family
                    font.pixelSize: 12
                    onTextEdited: {
                        root.editingDraft = true;
                        root.draft = text;
                    }
                    onEditingFinished: root.commitDraft()
                }
            }

            SettingsButton {
                text: "Apply"
                variant: "secondary"
                onClicked: root.commitDraft()
            }
        }
    }

    Popup {
        id: pickerPopup
        modal: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        width: Math.max(250, trigger.width)
        height: 248
        padding: 8
        parent: root.anchorRoot ? root.anchorRoot : Overlay.overlay
        x: {
            if (!parent) return 0;
            let pos = trigger.mapToItem(parent, 0, 0);
            return Math.max(8, Math.min(parent.width - width - 8, pos.x));
        }
        y: {
            if (!parent) return 0;
            let pos = trigger.mapToItem(parent, 0, trigger.height + 4);
            if (pos.y + height <= parent.height - 8) return pos.y;
            return Math.max(8, pos.y - trigger.height - height - 8);
        }

        onOpened: root.menuOpen = true
        onClosed: root.menuOpen = false

        background: Rectangle {
            color: Theme.raised
            radius: 10
            border.width: 1
            border.color: Theme.border
        }

        contentItem: Loader {
            active: pickerPopup.visible
            sourceComponent: fontPopupBodyComp
        }

        Component {
            id: fontPopupBodyComp

            ColumnLayout {
                spacing: 6

                Component.onCompleted: searchInput.forceActiveFocus()

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 26
                    radius: 6
                    color: Theme.surface
                    border.width: 1
                    border.color: searchInput.activeFocus ? Theme.primary : Theme.border

                    TextInput {
                        id: searchInput
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        verticalAlignment: TextInput.AlignVCenter
                        text: root.query
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 12
                        onTextEdited: root.query = text

                        Text {
                            visible: searchInput.text === ""
                            text: "Search installed fonts"
                            color: Theme.text_hint
                            font: searchInput.font
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }

                SettingsButton {
                    text: root.monoOnly ? "Mono ✓" : "Mono"
                    variant: root.monoOnly ? "primary" : "secondary"
                    onClicked: root.monoOnly = !root.monoOnly
                }
            }

            ListView {
                id: fontList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: root.normalizedFonts()

                delegate: Rectangle {
                    id: fontRow
                    required property var modelData
                    readonly property bool picked: modelData.name === root.value
                    width: fontList.width
                    height: 28
                    radius: 6
                    color: picked ? Theme.v_fill : (optArea.containsMouse ? Theme.v_hover : "transparent")

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 6

                        Text {
                            text: fontRow.modelData.name
                            color: fontRow.picked ? Theme.primary : Theme.text
                            font.family: fontRow.modelData.name
                            font.pixelSize: 12
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Text {
                            visible: Boolean(fontRow.modelData.monospace)
                            text: "mono"
                            color: Theme.text_hint
                            font.family: Theme.mono_family
                            font.pixelSize: 10
                        }
                    }

                    MouseArea {
                        id: optArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.changeFont(fontRow.modelData.name);
                            pickerPopup.close();
                        }
                    }
                }

                Text {
                    visible: fontList.count === 0
                    anchors.centerIn: parent
                    text: root.fonts === null ? "Loading fonts..." : "No matching fonts"
                    color: Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 12
                }
            }
        }
        }
    }
}
