pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Scratchpad (ScratchpadApp.tsx, workshop-apps.css:44-53): toolbar (muted hint + New note), a 1fr/2fr grid with
// the note list (16px cards, 12px padding, 6px gap) and the editor (label, 250px textarea, Pin/Delete), and the
// save status line. scratchpad_command ops: create, edit, pin, delete.
Item {
    id: root
    required property var viewData
    readonly property var sp: viewData.scratchpad
    readonly property var notes: sp ? sp.notes.slice().sort((a, b) => (b.pinned - a.pinned) || (b.updatedMs - a.updatedMs)) : []
    // The selection is view state (Tauri keeps `selected`); the first note until one is picked.
    property string pickedId: ""
    readonly property var note: {
        for (let i = 0; i < notes.length; i++)
            if (notes[i].id === pickedId)
                return notes[i];
        return notes.length ? notes[0] : null;
    }
    readonly property bool avail: sp ? sp.available : false
    readonly property string noteId: note?.id ?? ""
    readonly property string noteBody: note ? (viewData.scratchpadDrafts[note.id]?.op?.body ?? note.body) : ""
    implicitHeight: stack.implicitHeight

    function send(opObj) {
        viewData.changeScratchpad(opObj);
    }
    function newId() {
        return "n" + Date.now().toString(36) + Math.floor(Math.random() * 1e6).toString(36);
    }
    function syncEditor() {
        // Acknowledging the current text must leave the caret and undo stack alone.
        if (!edit || (edit.noteId === noteId && edit.text === noteBody))
            return;
        edit.syncing = true;
        if (edit.noteId !== noteId && edit.text === noteBody)
            edit.clear();
        edit.noteId = noteId;
        edit.text = noteBody;
        edit.syncing = false;
    }
    function takeLanding() {
        const target = viewData.takeLanding("scratchpad");
        if (target)
            pickedId = target.noteId;
    }
    Connections {
        target: root.viewData
        function onLandingChanged() { root.takeLanding(); }
    }
    onNoteIdChanged: syncEditor()
    onNoteBodyChanged: syncEditor()
    Component.onCompleted: {
        takeLanding();
        syncEditor();
        if (Backend.test_mode === "")
            viewData.refreshScratchpad();
    }

    // `button` in the workshop: 13px/1.2, 4px 12px padding, 6px radius, v-fill-hi; aria-pressed mixes 14 % accent
    // into the surface and takes the accent ink.
    component WButton: Rectangle {
        id: wb
        property string text
        property bool pressedLook: false
        signal clicked
        implicitWidth: wl.implicitWidth + 26
        implicitHeight: 25.6
        radius: 6
        opacity: root.avail ? 1 : 0.4
        scale: wm.pressed && root.avail ? 0.97 : 1
        Behavior on scale {
            enabled: !Theme.reduce_motion
            NumberAnimation {
                duration: 150
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
            }
        }
        color: pressedLook ? Qt.tint(Theme.surface, Qt.alpha(Theme.accent, 0.14)) : (wm.containsMouse && root.avail ? Theme.v_hover : Theme.v_fill_hi)
        Text {
            id: wl
            anchors.centerIn: parent
            text: wb.text
            color: wb.pressedLook ? Theme.accent : Theme.text
            font.family: Theme.font_family
            font.pixelSize: 13
            lineHeightMode: Text.FixedHeight
            lineHeight: 15.6
        }
        MouseArea {
            id: wm
            anchors.fill: parent
            hoverEnabled: true
            enabled: root.avail
            cursorShape: Qt.PointingHandCursor
            onClicked: wb.clicked()
        }
    }

    Column {
        id: stack
        width: parent.width
        spacing: 14

        Item {
            width: parent.width
            height: 25.6
            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: root.sp && !root.sp.available ? root.sp.detail : "Plain text · private to the island"
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 14
            }
            WButton {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: "New note"
                onClicked: {
                    const id = root.newId();
                    root.pickedId = id;
                    root.send({ type: "create", id: id });
                }
            }
        }

        Row {
            id: workspace
            width: parent.width
            spacing: 14
            readonly property real colW: (width - spacing) / 3
            height: Math.max(list.height, root.note ? editor.height : empty.height)

            Column {
                id: list
                width: workspace.colW
                spacing: 6
                Repeater {
                    model: root.notes
                    delegate: Rectangle {
                        id: card
                        required property var modelData
                        readonly property bool current: root.note !== null && root.note.id === modelData.id
                        width: list.width
                        height: 30 + 13.2 + 15.6 * cardTitle.lineCount
                        radius: 16
                        color: Theme.surface
                        // outline: 1px accent, drawn outside the border box
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: -1
                            radius: 17
                            color: "transparent"
                            border.width: 1
                            border.color: Theme.accent
                            visible: card.current
                        }
                        Column {
                            id: cardCol
                            x: 13
                            y: 13
                            width: parent.width - 26
                            Text {
                                width: parent.width
                                id: cardTitle
                                text: card.modelData.title || "Untitled"
                                color: Theme.text
                                font.family: Theme.font_family
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                lineHeightMode: Text.FixedHeight
                                lineHeight: 15.6
                                wrapMode: Text.Wrap
                            }
                            Item {
                                width: 1
                                height: 4
                            }
                            Text {
                                width: parent.width
                                text: card.modelData.pinned ? "Pinned" : "Note"
                                color: Theme.text_hint
                                font.family: Theme.font_family
                                font.pixelSize: 11
                                lineHeightMode: Text.FixedHeight
                                lineHeight: 13.2
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.pickedId = card.modelData.id
                        }
                    }
                }
                Text {
                    visible: root.notes.length === 0
                    text: "No notes yet"
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 14
                }
            }

            Column {
                id: editor
                visible: root.note !== null
                width: workspace.width - workspace.colW - workspace.spacing
                spacing: 10
                Text {
                    width: parent.width
                    text: root.note ? (root.note.title || "Untitled") : ""
                    color: Theme.text
                    font.family: Theme.font_family
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 19.5
                    elide: Text.ElideRight
                }
                Rectangle {
                    width: parent.width
                    height: 250
                    radius: 16
                    color: Theme.surface
                    border.width: 1
                    border.color: Theme.border
                    TextEdit {
                        id: edit
                        objectName: "scratchpadEditor"
                        property bool syncing: false
                        property string noteId: ""
                        x: 15
                        y: 15
                        width: parent.width - 30
                        height: parent.height - 30
                        clip: true
                        readOnly: !root.avail
                        activeFocusOnPress: true
                        textFormat: TextEdit.PlainText
                        color: Theme.text
                        selectionColor: Theme.accent
                        font.family: Theme.font_family
                        font.pixelSize: 14
                        wrapMode: TextEdit.Wrap
                        onTextChanged: {
                            if (!syncing && activeFocus && root.note && text !== root.noteBody) {
                                root.pickedId = root.note.id;
                                root.send({ type: "edit", id: root.note.id, body: text });
                            }
                        }
                    }
                }
                Row {
                    spacing: 8
                    WButton {
                        text: root.note && root.note.pinned ? "Unpin note" : "Pin note"
                        pressedLook: root.note ? root.note.pinned : false
                        onClicked: root.send({ type: "pin", id: root.note.id, pinned: !root.note.pinned })
                    }
                    WButton {
                        text: "Delete note"
                        onClicked: root.send({ type: "delete", id: root.note.id })
                    }
                }
            }
            Item {
                id: empty
                visible: root.note === null
                width: workspace.width - workspace.colW - workspace.spacing
                height: 36 * 2 + 32 + 8 + 19.5
                Column {
                    anchors.centerIn: parent
                    spacing: 8
                    IslandIcon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        name: "note"
                        size: 32
                        tintColor: Theme.accent
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "Select or create a note"
                        color: Theme.text_hint
                        font.family: Theme.font_family
                        font.pixelSize: 13
                    }
                }
            }
        }

        Text {
            width: parent.width
            topPadding: 6
            text: root.viewData.scratchpadEditError || root.viewData.scratchpadError
                || (root.sp && !root.sp.available ? root.sp.detail
                    : root.viewData.scratchpadBusy || root.sp?.dirty ? "Saving… · Debounced save pending"
                    : root.sp ? "Saved" : "")
            color: Theme.text_hint
            font.family: Theme.font_family
            font.pixelSize: 14
            lineHeightMode: Text.FixedHeight
            lineHeight: 21
        }
    }
}
