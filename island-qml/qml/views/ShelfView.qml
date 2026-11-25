pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Shelf (ShelfApp.tsx): files parked from closed-notch drops, as paths only.
// shelf_command ops open/reveal/remove {id}, clear; "Copy path" goes through terminal_copy.
// Drag-out of a row is the same Tauri idea: Drag.active exports the file's URI (text/uri-list).
Item {
    id: root
    required property var viewData
    readonly property var s: viewData.shelf
    readonly property var items: s ? s.items : []
    property string note: ""
    implicitHeight: body.implicitHeight

    function send(opObj) {
        viewData.applyOp("shelf_command", opObj, "shelf", null);
    }

    AppScroll {
        id: body
        anchors.fill: parent
        maxHeight: 420
        Text {
            visible: root.items.length === 0
            width: parent.width
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            topPadding: 18
            bottomPadding: 18
            text: "Drag files onto the closed notch to park them here."
            color: Theme.text_hint
            font.family: Theme.font_family
            font.pixelSize: 11
        }
        Column {
            width: parent.width
            spacing: 10
            Repeater {
                model: root.items
                delegate: FileRow {
                    id: row
                    required property var modelData
                    width: parent.width
                    wrap: true
                    dim: !modelData.present
                    icon: modelData.folder ? "grid" : "note"
                    title: modelData.name
                    line1: modelData.path
                    warn: modelData.present ? "" : "Moved or deleted"
                    actions: (modelData.present ? [{ text: "Open", variant: "primary", id: "open" }, { text: "Reveal", variant: "quiet", id: "reveal" }] : []).concat([{ text: "Copy path", variant: modelData.present ? "quiet" : "primary", id: "copy" }, { text: "Remove", variant: "danger", id: "remove" }])
                    onAction: id => {
                        if (id === "copy") {
                            root.viewData.call("terminal_copy", { text: row.modelData.path }, ok => root.note = ok ? "Path copied" : "Could not copy the path");
                        } else {
                            root.send({ type: id, id: row.modelData.id });
                        }
                    }
                    Drag.active: dragArea.pressed && dragArea.moved
                    Drag.dragType: Drag.Automatic
                    Drag.supportedActions: Qt.CopyAction
                    Drag.mimeData: ({ "text/uri-list": modelData.uri, "text/plain": modelData.path })
                    // "Remove after drag" (a real setting): an item something outside took leaves the shelf.
                    Drag.onDragFinished: dropAction => {
                        if (root.viewData.settings.shelfRemoveAfterDrag && dropAction !== Qt.IgnoreAction)
                            root.send({ type: "remove", id: row.modelData.id });
                    }
                    // A grab-only area behind the buttons: the row drags out on a press-move on its body.
                    MouseArea {
                        id: dragArea
                        z: -1
                        anchors.fill: parent
                        enabled: row.modelData.present
                        cursorShape: Qt.OpenHandCursor
                        property point origin
                        property bool moved: false
                        onPressed: m => {
                            origin = Qt.point(m.x, m.y);
                            moved = false;
                        }
                        onPositionChanged: m => {
                            if (pressed && Math.abs(m.x - origin.x) + Math.abs(m.y - origin.y) > 8)
                                moved = true;
                        }
                    }
                }
            }
        }
        Row {
            width: parent.width
            spacing: 10
            Text {
                width: parent.width - (clear.visible ? clear.width + 10 : 0)
                anchors.verticalCenter: parent.verticalCenter
                wrapMode: Text.Wrap
                text: root.note !== "" ? root.note : (root.s && root.s.enabled ? "Only the paths are kept, never the files. Names with line breaks are refused." : "The notch takes no drops while the shelf is off. Turn it on in Settings.")
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 11
            }
            AppButton {
                id: clear
                visible: root.items.length > 0
                text: "Clear all"
                variant: "danger"
                onClicked: root.send({ type: "clear" })
            }
        }
    }
}
