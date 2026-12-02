pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Clipboard history (ClipboardView.tsx): toolbar (Private history + Pause capture), search, a disabled-service
// card, the entry cards (kind · size · Captured, preview, Copy / Pin / Delete) or the empty state.
// clipboard_list / clipboard_copy / clipboard_pin / clipboard_delete / clipboard_set_paused.
Item {
    id: root
    required property var viewData
    property var rows: []
    property string query: ""
    readonly property bool off: !viewData.settings.clipboardHistory
    property bool paused: false
    implicitHeight: body.implicitHeight

    function reload() {
        viewData.call("clipboard_list", { query: query === "" ? null : query, limit: 100 }, function (ok, r) {
            if (ok && Array.isArray(r))
                root.rows = r;
            else if (!ok || root.off)
                root.rows = [];
        });
    }
    function size(bytes) {
        const units = ["B", "KB", "MB", "GB", "TB"];
        let v = Math.max(0, bytes), u = 0;
        while (v >= 1024 && u < units.length - 1) {
            v /= 1024;
            u++;
        }
        return (u ? (Math.floor(v * 10) / 10).toFixed(1) : v) + " " + units[u];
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

    // .app-empty / card-form .service-notice: centred 32px accent glyph over one 13px line.
    component Notice: Item {
        id: nt
        property string icon
        property string text
        property bool card: false
        property real padY: 36
        implicitHeight: padY * 2 + 32 + (card ? 10 : 8) + 19.5
        height: implicitHeight
        Rectangle {
            anchors.fill: parent
            visible: nt.card
            radius: 16
            color: Theme.translucent ? (Theme.is_light ? Qt.alpha(Theme.text, 0.06) : Qt.rgba(1, 1, 1, 0.06)) : Theme.v_fill
            border.width: 0.5
            border.color: Theme.translucent ? (Theme.is_light ? Qt.alpha(Theme.text, 0.08) : Qt.rgba(1, 1, 1, 0.08)) : Theme.v_stroke
        }
        IslandIcon {
            x: (parent.width - 32) / 2
            y: nt.padY
            name: nt.icon
            size: 32
            tintColor: Theme.accent
        }
        Text {
            x: 18
            y: nt.padY + 32 + (nt.card ? 10 : 8)
            width: parent.width - 36
            horizontalAlignment: Text.AlignHCenter
            text: nt.text
            wrapMode: Text.Wrap
            color: Theme.text_hint
            font.family: Theme.font_family
            font.pixelSize: 13
            lineHeightMode: Text.FixedHeight
            lineHeight: 19.5
        }
    }

    AppScroll {
        id: body
        anchors.fill: parent
        spacing: 14

        // .app-toolbar
        Item {
            width: parent.width
            height: 25.6
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Private history"
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 13
            }
            AppButton {
                anchors.right: parent.right
                text: root.paused ? "Resume capture" : "Pause capture"
                enabledLook: !root.off
                onClicked: if (!root.off)
                    root.viewData.call("clipboard_set_paused", { paused: !root.paused }, function (ok) {
                        if (ok)
                            root.paused = !root.paused;
                    })
            }
        }

        // input[type=search]: 8/12 padding, 1px v-stroke-hi, 10px radius, 13px/1.4
        Rectangle {
            width: parent.width
            height: 8 + 18.2 + 8 + 2
            radius: 10
            color: Theme.v_fill
            border.width: input.activeFocus ? 2 : 1
            border.color: input.activeFocus ? Theme.accent : Theme.v_stroke_hi
            TextInput {
                id: input
                anchors.fill: parent
                anchors.leftMargin: 13
                anchors.rightMargin: 13
                verticalAlignment: TextInput.AlignVCenter
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: 13
                clip: true
                maximumLength: 4096
                onTextChanged: root.query = text
                Text {
                    visible: input.text.length === 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Search clipboard"
                    color: Theme.text_secondary
                    font: input.font
                }
            }
        }

        Notice {
            width: parent.width
            visible: root.off
            card: true
            padY: 28
            icon: "clipboard"
            text: "Clipboard history is turned off."
        }
        Text {
            visible: root.paused
            width: parent.width
            text: "Capture paused · Existing history is still available"
            color: Theme.text
            font.family: Theme.font_family
            font.pixelSize: 13
            wrapMode: Text.Wrap
        }

        Notice {
            width: parent.width
            visible: root.rows.length === 0
            icon: "clipboard"
            text: root.query ? "No matches" : "Clipboard history is empty"
        }

        Column {
            width: parent.width
            spacing: 10
            visible: root.rows.length > 0
            Repeater {
                model: root.rows
                delegate: Rectangle {
                    id: clipRow
                    required property var modelData
                    width: parent.width
                    height: 12 + head.height + prev.height + 8 + foot.height + 12
                    radius: 16
                    color: Theme.translucent ? (Theme.is_light ? Qt.alpha(Theme.text, 0.06) : Qt.rgba(1, 1, 1, 0.06)) : Theme.v_fill
                    border.width: 0.5
                    border.color: Theme.translucent ? (Theme.is_light ? Qt.alpha(Theme.text, 0.08) : Qt.rgba(1, 1, 1, 0.08)) : Theme.v_stroke
                    Row {
                        id: head
                        x: 12
                        y: 12
                        height: 20
                        spacing: 8
                        IslandIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: clipRow.modelData.kind === "image" ? "camera" : (clipRow.modelData.kind === "files" ? "download" : "clipboard")
                            size: 20
                            tintColor: Theme.accent
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: clipRow.modelData.kind + " · " + root.size(clipRow.modelData.bytes) + " · Captured" + (clipRow.modelData.sourceApp ? " · " + clipRow.modelData.sourceApp : "")
                            textFormat: Text.PlainText
                            color: Theme.text_hint
                            font.family: Theme.font_family
                            font.pixelSize: 11
                        }
                    }
                    Text {
                        id: prev
                        x: 12
                        y: 12 + head.height
                        width: parent.width - 24
                        topPadding: 10
                        bottomPadding: 10
                        maximumLineCount: 8
                        elide: Text.ElideRight
                        wrapMode: Text.Wrap
                        text: clipRow.modelData.preview || (clipRow.modelData.kind + " item")
                        textFormat: Text.PlainText
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 13
                    }
                    Item {
                        id: foot
                        x: 12
                        y: 12 + head.height + prev.height + 8
                        width: parent.width - 24
                        height: 25.6
                        AppButton {
                            text: "Copy"
                            onClicked: root.viewData.call("clipboard_copy", { id: clipRow.modelData.id })
                        }
                        Row {
                            anchors.right: parent.right
                            spacing: 8
                            AppButton {
                                text: clipRow.modelData.pinned ? "Pinned" : "Pin"
                                onClicked: root.viewData.call("clipboard_pin", { id: clipRow.modelData.id, pinned: !clipRow.modelData.pinned }, function () {
                                    root.reload();
                                })
                            }
                            AppButton {
                                text: "Delete"
                                onClicked: root.viewData.call("clipboard_delete", { id: clipRow.modelData.id }, function () {
                                    root.reload();
                                })
                            }
                        }
                    }
                }
            }
        }
    }
}
