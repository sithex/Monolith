pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

// Scratchpad app: notes list; edit body in place, pin, delete, new note (scratchpad_command ops).
Item {
    id: root
    required property var viewData
    readonly property var sp: viewData.scratchpad
    readonly property var notes: sp ? sp.notes.slice().sort((a, b) => (b.pinned - a.pinned) || (b.updatedMs - a.updatedMs)) : []
    implicitHeight: Math.min(380, 56 + Math.max(1, notes.length) * 108)

    function send(opObj) {
        viewData.call("scratchpad_command", { op: opObj });
    }
    function newId() {
        return "n" + Date.now().toString(36) + Math.floor(Math.random() * 1e6).toString(36);
    }

    RowLayout {
        id: head
        anchors.left: parent.left
        anchors.right: parent.right
        height: 30
        Text {
            text: root.sp && !root.sp.available ? root.sp.detail : (root.notes.length + (root.notes.length === 1 ? " note" : " notes") + (root.sp && root.sp.dirty ? " · saving…" : ""))
            color: Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 12
        }
        Item { Layout.fillWidth: true }
        Pill {
            text: "New note"
            primary: true
            enabledLook: root.sp ? root.sp.available : false
            onClicked: root.send({ type: "create", id: root.newId() })
        }
    }

    ListView {
        anchors.top: head.bottom
        anchors.topMargin: 6
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        clip: true
        spacing: 8
        model: root.notes
        delegate: Rectangle {
            id: note
            required property var modelData
            width: ListView.view.width
            height: 100
            radius: 12
            color: Theme.v_fill
            border.width: 1
            border.color: modelData.pinned ? Theme.accent : Theme.v_stroke

            TextEdit {
                id: edit
                anchors.fill: parent
                anchors.margins: 10
                anchors.rightMargin: 64
                text: note.modelData.body
                color: Theme.text
                selectionColor: Theme.accent
                font.family: Theme.font_family
                font.pixelSize: 13
                wrapMode: TextEdit.Wrap
                clip: true
                onActiveFocusChanged: if (!activeFocus && text !== note.modelData.body) root.send({ type: "edit", id: note.modelData.id, body: text })
                Text {
                    visible: edit.text.length === 0 && !edit.activeFocus
                    text: "Empty note"
                    color: Theme.text_hint
                    font: edit.font
                }
            }
            Column {
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 8
                spacing: 4
                Pill {
                    text: note.modelData.pinned ? "Unpin" : "Pin"
                    implicitHeight: 24
                    onClicked: root.send({ type: "pin", id: note.modelData.id, pinned: !note.modelData.pinned })
                }
                Pill {
                    text: "Delete"
                    danger: true
                    implicitHeight: 24
                    onClicked: root.send({ type: "delete", id: note.modelData.id })
                }
            }
        }
    }
}
