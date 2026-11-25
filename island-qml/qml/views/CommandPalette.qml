pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Command palette (CommandPalette.tsx + command-search.ts). Ctrl+K or the side button (Shell.palette_open rising
// edge) opens it. Items: Pages (enabled launcher entries), Quick actions, Clipboard history. Settings rows and
// calendar events join in P7 (they need the settings model owned by that lane).
Item {
    id: root
    required property var viewData
    property bool open: false
    property string query: ""
    property int selection: 0
    property string notice: ""
    property var clips: []
    readonly property bool fieldFocused: field.activeFocus
    visible: open && Shell.mode === "large"
    z: 80

    // ---- command-search.ts ----
    function norm(s) {
        return String(s).toLowerCase().normalize("NFKD").replace(/[\u0300-\u036f]/g, "");
    }
    function fuzzyScore(text, q) {
        const hay = norm(text).slice(0, 1200);
        const words = norm(q).trim().slice(0, 120).split(/\s+/).filter(w => w.length);
        if (!words.length)
            return 0;
        let score = 0;
        for (const word of words) {
            const exact = hay.indexOf(word);
            if (exact >= 0) {
                score += exact === 0 ? 0 : (/[\s/·-]/.test(hay[exact - 1]) ? 3 : 8);
                continue;
            }
            let pos = -1, gaps = 0;
            for (const c of word) {
                const next = hay.indexOf(c, pos + 1);
                if (next < 0)
                    return null;
                gaps += next - pos - 1;
                pos = next;
            }
            score += 30 + gaps;
        }
        return score;
    }
    function searchCommands(items, q, limit) {
        const nq = norm(q).trim();
        const scored = [];
        items.forEach((item, index) => {
            const s = fuzzyScore(item.label + " " + item.group + " " + (item.detail || "") + " " + (item.keywords || ""), q);
            if (s === null)
                return;
            scored.push({ item: item, index: index, score: s - (nq && norm(item.label) === nq ? 10 : 0) });
        });
        scored.sort((a, b) => a.score - b.score || a.index - b.index);
        return scored.slice(0, Math.max(0, Math.min(24, limit))).map(r => r.item);
    }
    function nextSelection(index, key, count) {
        if (!count)
            return 0;
        if (key === "Home")
            return 0;
        if (key === "End")
            return count - 1;
        return (index + (key === "Up" ? -1 : 1) + count) % count;
    }

    readonly property var labels: {
        try {
            return JSON.parse(Shell.view_labels_json || "{}");
        } catch (e) {
            return {};
        }
    }
    readonly property var items: {
        const out = [];
        const lau = viewData.launcher.items || [];
        out.push({ id: "open:launcher", label: "All apps", group: "Pages", kind: "view", view: "launcher" });
        out.push({ id: "open:terminal", label: labels.terminal || "Terminal", group: "Pages", kind: "view", view: "terminal" });
        out.push({ id: "open:settings", label: labels.settings || "Settings", group: "Pages", kind: "view", view: "settings" });
        for (const i of lau) {
            const v = i.view || i.id;
            if (!i.known || !i.enabled || v === "terminal" || v === "settings" || v === "launcher")
                continue;
            out.push({ id: "open:" + v, label: labels[v] || v, group: "Pages", kind: "view", view: v });
        }
        out.push({ id: "timer:five", label: "Start a five-minute timer", group: "Quick actions", keywords: "countdown 5 minutes", kind: "timer" });
        out.push({ id: "collapse", label: "Collapse island", group: "Quick actions", kind: "collapse" });
        for (const c of clips)
            out.push({ id: "clip:" + c.id, label: (c.preview || "").slice(0, 160) || (c.kind + " clipboard item"), group: "Clipboard", detail: c.sourceApp || "Copy to clipboard", kind: "clip", clipId: c.id });
        return out;
    }
    readonly property var results: searchCommands(items, query, 12)
    readonly property int selected: Math.min(selection, Math.max(0, results.length - 1))

    function show() {
        query = "";
        selection = 0;
        notice = "";
        open = true;
        Shell.report_palette_open(true);
        Shell.dispatch_intent(JSON.stringify({ type: "pin" }));
        viewData.call("clipboard_list", { query: null, limit: 100 }, function (ok, rows) {
            if (ok && Array.isArray(rows))
                root.clips = rows;
            else if (!ok)
                root.notice = "Clipboard history unavailable";
        });
        Qt.callLater(() => field.forceActiveFocus());
    }
    function close() {
        open = false;
        Shell.report_palette_open(false);
    }
    function run(item) {
        if (!item)
            return;
        if (item.kind === "view") {
            Shell.select_view(item.view);
            close();
        } else if (item.kind === "timer") {
            viewData.call("timer_command", { op: { type: "setCountdown", durationMs: 300000 } }, function (ok, r) {
                if (ok && r)
                    viewData.timer = r;
            });
            close();
        } else if (item.kind === "collapse") {
            close();
            Shell.collapse();
        } else if (item.kind === "clip") {
            viewData.call("clipboard_copy", { id: item.clipId });
            close();
        }
    }

    // Side-button open
    Connections {
        target: Shell
        function onPalette_openChanged() {
            if (Shell.palette_open && !root.open)
                Qt.callLater(root.show);
            else if (!Shell.palette_open && root.open)
                root.open = false;
        }
        function onModeChanged() {
            if (Shell.mode !== "large" && root.open) {
                root.open = false;
                Qt.callLater(() => Shell.report_palette_open(false));
            }
        }
    }
    Shortcut {
        sequence: "Ctrl+K"
        context: Qt.WindowShortcut
        onActivated: root.open ? root.close() : root.show()
    }

    // Shade
    Rectangle {
        anchors.fill: parent
        radius: 22
        color: Qt.rgba(Qt.color(Theme.background).r, Qt.color(Theme.background).g, Qt.color(Theme.background).b, 0.75)
        opacity: root.open ? 1 : 0
        Behavior on opacity {
            enabled: !Theme.reduce_motion
            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
        }
        MouseArea {
            anchors.fill: parent
            onClicked: root.close()
        }
    }

    Rectangle {
        id: dialog
        anchors.top: parent.top
        anchors.topMargin: 8
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 16, 640)
        height: Math.min(parent.height - 16, header.height + 48 + list.contentHeight + 12 + footer.height + 8)
        radius: 22
        color: Theme.background
        border.width: 1
        border.color: Theme.border
        scale: root.open && !Theme.reduce_motion ? 1 : 0.98
        transformOrigin: Item.Top
        Behavior on scale {
            enabled: !Theme.reduce_motion
            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
        }
        MouseArea { anchors.fill: parent }

        Item {
            id: header
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 38
            Text {
                anchors.left: parent.left
                anchors.leftMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                text: "Command palette"
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 13
            }
            Text {
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                text: "Esc"
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 11
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -6
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.close()
                }
            }
        }

        Rectangle {
            id: inputBox
            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            height: 40
            radius: 12
            color: Theme.surface
            border.width: 1
            border.color: field.activeFocus ? Theme.accent : Theme.border
            TextInput {
                id: field
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                verticalAlignment: TextInput.AlignVCenter
                maximumLength: 120
                color: Theme.text
                selectionColor: Theme.accent
                font.family: Theme.font_family
                font.pixelSize: 14
                clip: true
                text: root.query
                onTextChanged: {
                    root.query = text;
                    root.selection = 0;
                }
                Keys.onPressed: function (event) {
                    if (event.key === Qt.Key_Escape) {
                        root.close();
                    } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Up || event.key === Qt.Key_Home || event.key === Qt.Key_End) {
                        const name = event.key === Qt.Key_Down ? "Down" : event.key === Qt.Key_Up ? "Up" : event.key === Qt.Key_Home ? "Home" : "End";
                        root.selection = root.nextSelection(root.selected, name, root.results.length);
                        list.positionViewAtIndex(root.selection, ListView.Contain);
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        root.run(root.results[root.selected]);
                    } else {
                        return;
                    }
                    event.accepted = true;
                }
                Text {
                    visible: field.text.length === 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Search pages, settings, actions…"
                    color: Theme.text_hint
                    font: field.font
                }
            }
        }

        ListView {
            id: list
            anchors.top: inputBox.bottom
            anchors.topMargin: 8
            anchors.bottom: footer.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            clip: true
            model: root.results
            delegate: Rectangle {
                id: rowItem
                required property var modelData
                required property int index
                width: list.width
                height: 44
                radius: 12
                color: index === root.selected ? Qt.tint(Theme.surface, Qt.rgba(Qt.color(Theme.accent).r, Qt.color(Theme.accent).g, Qt.color(Theme.accent).b, 0.14)) : "transparent"
                border.width: 1
                border.color: index === root.selected ? Qt.rgba(Qt.color(Theme.accent).r, Qt.color(Theme.accent).g, Qt.color(Theme.accent).b, 0.45) : "transparent"
                Column {
                    anchors.left: parent.left
                    anchors.leftMargin: 10
                    anchors.right: groupText.left
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Text {
                        width: parent.width
                        text: rowItem.modelData.label
                        elide: Text.ElideRight
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                    }
                    Text {
                        visible: !!rowItem.modelData.detail
                        width: parent.width
                        text: rowItem.modelData.detail || ""
                        elide: Text.ElideRight
                        color: Theme.text_hint
                        font.family: Theme.font_family
                        font.pixelSize: 11
                    }
                }
                Text {
                    id: groupText
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    text: rowItem.modelData.group
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 11
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    onPositionChanged: root.selection = rowItem.index
                    onClicked: root.run(rowItem.modelData)
                }
            }
            Text {
                visible: root.results.length === 0
                anchors.left: parent.left
                anchors.leftMargin: 12
                anchors.top: parent.top
                anchors.topMargin: 20
                text: "No matching commands"
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 13
            }
        }

        Item {
            id: footer
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 36
            Rectangle {
                anchors.top: parent.top
                width: parent.width
                height: 1
                color: Theme.border
            }
            Text {
                anchors.left: parent.left
                anchors.leftMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                text: root.notice || "↑ ↓ Navigate · Enter Run · Esc Close"
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 11
            }
            Text {
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                text: root.results.length + " shown"
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 11
            }
        }
    }
}
