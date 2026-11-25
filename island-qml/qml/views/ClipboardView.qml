pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Clipboard history: searchable list; click copies, pin and delete per row (clipboard_* commands).
Item {
    id: root
    required property var viewData
    property var rows: []
    property string query: ""
    implicitHeight: 360

    function reload() {
        viewData.call("clipboard_list", { query: query === "" ? null : query, limit: 100 }, function (ok, r) {
            if (ok && Array.isArray(r))
                root.rows = r;
        });
    }
    Component.onCompleted: reload()
    onQueryChanged: reload()

    Connections {
        target: Backend
        function onEvent(name, payloadJson) {
            if (name === "clipboard-added")
                root.reload();
        }
    }

    Rectangle {
        id: search
        anchors.left: parent.left
        anchors.right: parent.right
        height: 34
        radius: 10
        color: Theme.surface
        border.width: 1
        border.color: input.activeFocus ? Theme.accent : Theme.border
        TextInput {
            id: input
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            verticalAlignment: TextInput.AlignVCenter
            color: Theme.text
            font.family: Theme.font_family
            font.pixelSize: 13
            clip: true
            onTextChanged: root.query = text
            Text {
                visible: input.text.length === 0
                anchors.verticalCenter: parent.verticalCenter
                text: "Search clipboard…"
                color: Theme.text_hint
                font: input.font
            }
        }
    }

    Text {
        visible: root.rows.length === 0
        anchors.centerIn: parent
        text: root.query ? "No matches" : "Clipboard history is empty"
        color: Theme.text_secondary
        font.family: Theme.font_family
        font.pixelSize: 13
    }

    ListView {
        anchors.top: search.bottom
        anchors.topMargin: 8
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        clip: true
        spacing: 6
        model: root.rows
        delegate: Rectangle {
            id: clipRow
            required property var modelData
            width: ListView.view.width
            height: 46
            radius: 10
            color: cmouse.containsMouse ? Theme.v_hover : Theme.v_fill
            border.width: 1
            border.color: modelData.pinned ? Theme.accent : Theme.v_stroke
            Column {
                anchors.left: parent.left
                anchors.leftMargin: 10
                anchors.right: actions.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Text {
                    width: parent.width
                    text: clipRow.modelData.preview || (clipRow.modelData.kind + " item")
                    elide: Text.ElideRight
                    color: Theme.text
                    font.family: Theme.font_family
                    font.pixelSize: 13
                }
                Text {
                    width: parent.width
                    text: (clipRow.modelData.sourceApp || clipRow.modelData.kind) + " · " + clipRow.modelData.bytes + " B"
                    elide: Text.ElideRight
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 11
                }
            }
            MouseArea {
                id: cmouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.viewData.call("clipboard_copy", { id: clipRow.modelData.id })
            }
            Row {
                id: actions
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Pill {
                    text: clipRow.modelData.pinned ? "Unpin" : "Pin"
                    implicitHeight: 24
                    onClicked: {
                        root.viewData.call("clipboard_pin", { id: clipRow.modelData.id, pinned: !clipRow.modelData.pinned }, function () { root.reload(); });
                    }
                }
                Pill {
                    text: "×"
                    danger: true
                    implicitHeight: 24
                    onClicked: root.viewData.call("clipboard_delete", { id: clipRow.modelData.id }, function () { root.reload(); })
                }
            }
        }
    }
}
