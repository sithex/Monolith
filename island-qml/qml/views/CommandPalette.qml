pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0
import "./settings"
import "../ThemeCache.js" as ThemeCache

// Command palette (CommandPalette.tsx + command-search.ts). Ctrl+K or the side button (Shell.palette_open rising
// edge) opens it. Items: Pages, Quick actions, Settings rows, Clipboard history, and Calendar events.
Item {
    id: root
    required property var viewData
    property bool open: false
    property string query: ""
    property int selection: 0
    property string notice: ""
    property var clips: []
    property var calendarEvents: []
    property int fetchSeq: 0
    readonly property bool fieldFocused: field.activeFocus
    visible: open && Shell.mode === "large"
    z: 80

    SettingsModel { id: settingsModel }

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

    // Match Tauri settings-model.ts `when` predicates for hidden conditional rows.
    function settingVisible(rowId, s) {
        const cfg = s || ({});
        if (rowId === "glassStrength") return cfg.translucent !== false;
        if (rowId === "animationSpeed") return cfg.reduceMotion !== true;
        if (rowId === "notchMonitors") return cfg.showNotchOnEveryMonitor === true;
        if (rowId === "shelfMaxItems" || rowId === "shelfRemoveAfterDrag") return cfg.shelfEnabled !== false;
        if (rowId === "companionCharacter" || rowId === "companionReactive" || rowId === "companionMonitor") return cfg.companionEnabled !== false;
        return true;
    }

    // side-actions.ts:12-20
    readonly property var pageOrder: [
        "launcher", "terminal", "settings", "mixer", "music", "timer", "calendar",
        "ai", "monitor", "notifications", "clipboard", "scratchpad", "downloads",
        "brightness", "updates", "autoclicker", "controls", "agents", "quickInfo"
    ]
    readonly property var quickActions: [
        { key: "playPause", label: "Play / pause" },
        { key: "nextTrack", label: "Next track" },
        { key: "previousTrack", label: "Previous track" },
        { key: "toggleDnd", label: "Do Not Disturb" },
        { key: "micMute", label: "Mute microphone" },
        { key: "cyclePowerProfile", label: "Cycle power profile" },
        { key: "keepAwake", label: "Caffeine" },
        { key: "screenshot", label: "Screenshot" },
        { key: "pickColour", label: "Colour picker" },
        { key: "toggleAutoclicker", label: "Start / stop autoclicker" },
        { key: "toggleGameMode", label: "Game mode" },
        { key: "collapse", label: "Minimize island" }
    ]

    readonly property var labels: ThemeCache.viewLabels(Shell)
    readonly property var items: {
        const out = [];
        const lau = viewData.launcher.items || [];
        const allowed = {};
        for (const i of lau) {
            if (i.known && i.enabled)
                allowed[i.view || i.id] = true;
        }
        // 1. Pages (ACTION_OPTIONS Apps order, CommandPalette.tsx:89-90)
        for (const v of pageOrder) {
            if (v !== "launcher" && v !== "settings" && !allowed[v])
                continue;
            out.push({
                id: v === "launcher" ? "appGrid" : ("open:" + v),
                label: v === "launcher" ? (labels.launcher || "All apps") : (labels[v] || v),
                group: "Pages",
                kind: "view",
                view: v
            });
        }
        // 2. Quick actions (ACTION_OPTIONS Quick actions order, excluding commandPalette)
        for (const q of quickActions) {
            out.push({
                id: q.key,
                label: q.label,
                group: "Quick actions",
                kind: "quick",
                actionType: q.key
            });
        }
        // 3. Settings rows (CommandPalette.tsx:91-100)
        const cfg = viewData.settings || ({});
        for (const card of settingsModel.cards) {
            const tabName = settingsModel.sectionName(card.tab);
            for (const row of card.rows) {
                if (!settingVisible(row.id, cfg))
                    continue;
                const keysStr = Array.isArray(row.keys) ? row.keys.join(" ") : "";
                out.push({
                    id: "setting:" + row.id,
                    label: row.label,
                    group: "Settings",
                    detail: card.title,
                    keywords: (row.hint || "") + " " + (row.synonyms || "") + " " + tabName + " " + keysStr,
                    kind: "setting",
                    rowId: row.id
                });
            }
        }
        // 4. Five-minute timer quick action (CommandPalette.tsx:101)
        out.push({ id: "timer:five", label: "Start a five-minute timer", group: "Quick actions", keywords: "countdown 5 minutes", kind: "timer" });
        // 5. Clipboard history (CommandPalette.tsx:102)
        for (const c of clips)
            out.push({ id: "clip:" + c.id, label: (c.preview || "").slice(0, 160) || (c.kind + " clipboard item"), group: "Clipboard", detail: c.sourceApp || "Copy to clipboard", kind: "clip", clipId: c.id });
        // 6. Calendar events (CommandPalette.tsx:103)
        for (const ev of calendarEvents.slice(0, 100)) {
            const whenStr = new Date(ev.startS * 1000).toLocaleString();
            out.push({
                id: "event:" + ev.source + ":" + ev.uid + ":" + ev.startS,
                label: ev.summary || "",
                group: "Calendar",
                detail: whenStr + (ev.location ? (" " + ev.location) : ""),
                kind: "view",
                view: "calendar"
            });
        }
        return out;
    }
    readonly property var results: searchCommands(items, query, 12)
    readonly property int selected: Math.min(selection, Math.max(0, results.length - 1))

    function show() {
        const seq = ++fetchSeq;
        query = "";
        selection = 0;
        notice = "";
        clips = [];
        calendarEvents = [];
        open = true;
        Shell.report_palette_open(true);
        Shell.dispatch_intent(JSON.stringify({ type: "pin" }));
        if (viewData.settings.clipboardHistory !== false) {
            viewData.call("clipboard_list", { query: null, limit: 100 }, function (ok, rows) {
                if (seq !== root.fetchSeq || !root.open)
                    return;
                if (ok && Array.isArray(rows))
                    root.clips = rows;
                else if (!ok)
                    root.notice = "Clipboard history unavailable";
            });
        }
        const startS = Math.floor(Date.now() / 1000);
        viewData.call("calendar_get", {
            query: {
                startS: startS,
                endS: startS + 30 * 86400,
                localOffsetS: -new Date().getTimezoneOffset() * 60
            }
        }, function (ok, data) {
            if (seq !== root.fetchSeq || !root.open)
                return;
            if (ok && data && Array.isArray(data.agenda))
                root.calendarEvents = data.agenda;
        });
        Qt.callLater(() => field.forceActiveFocus());
    }
    function close() {
        fetchSeq += 1;
        open = false;
        Shell.report_palette_open(false);
    }
    function runQuickAction(actionType) {
        switch (actionType) {
        case "playPause":
        case "nextTrack":
        case "previousTrack":
            viewData.call("media_control", { cmd: { type: actionType === "playPause" ? "playPause" : (actionType === "nextTrack" ? "next" : "previous") } });
            break;
        case "toggleDnd":
            Shell.dispatch_intent(JSON.stringify({ type: "setDnd", on: !Shell.dnd }));
            break;
        case "micMute":
            if (!viewData.toggles || !viewData.toggles.micAvailable) {
                notice = "Microphone control unavailable";
                return false;
            }
            viewData.call("toggles_command", { op: { type: "micMute", muted: !viewData.toggles.micMuted } }, function (ok, r) {
                if (ok && r) viewData.applyEvent("toggles-changed", r);
            });
            break;
        case "cyclePowerProfile":
            viewData.call("toggles_command", { op: { type: "cycleProfile" } }, function (ok, r) {
                if (ok && r) viewData.applyEvent("toggles-changed", r);
            });
            break;
        case "keepAwake":
            viewData.call("tiles_command", { op: { type: "keepAwake", on: !(viewData.tiles && viewData.tiles.keepAwake && viewData.tiles.keepAwake.on), durationMs: null } });
            break;
        case "screenshot":
        case "pickColour":
            Shell.collapse();
            viewData.call("tiles_command", { op: { type: actionType } });
            break;
        case "toggleAutoclicker": {
            const running = !!(viewData.autoclicker && viewData.autoclicker.running);
            if (!running) Shell.collapse();
            viewData.call("autoclicker_command", { op: { type: running ? "stop" : "start" } }, function (ok, r) {
                if (ok && r) viewData.applyEvent("autoclicker-changed", r);
            });
            break;
        }
        case "toggleGameMode":
            viewData.call("settings_patch", { patch: { gameMode: !Shell.game_mode } });
            break;
        case "collapse":
            Shell.collapse();
            break;
        default:
            break;
        }
        return true;
    }
    function run(item) {
        if (!item)
            return;
        if (item.kind === "view") {
            Shell.select_view(item.view);
            close();
        } else if (item.kind === "setting") {
            close();
            viewData.openSetting(item.rowId);
        } else if (item.kind === "quick") {
            if (runQuickAction(item.actionType))
                close();
        } else if (item.kind === "timer") {
            viewData.call("timer_command", { op: { type: "setCountdown", durationMs: 300000 } }, function (ok, r) {
                if (ok && r)
                    viewData.timer = r;
            });
            close();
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
            else if (!Shell.palette_open && root.open) {
                root.fetchSeq += 1;
                root.open = false;
            }
        }
        function onModeChanged() {
            if (Shell.mode !== "large" && root.open) {
                root.fetchSeq += 1;
                root.open = false;
                Qt.callLater(() => Shell.report_palette_open(false));
            }
        }
    }
    Component.onCompleted: {
        if (Shell.palette_open && !root.open)
            Qt.callLater(root.show);
    }

    // Shade + dialog (command-palette.css): shade inset 42px 10px 12px with 8px padding, 16px radius; dialog
    // width min(100%, 640), 16px radius, header/footer padding 10px 14px, body text line-height 1.5.
    Rectangle {
        id: shade
        anchors.fill: parent
        anchors.topMargin: 42
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        anchors.bottomMargin: 12
        radius: 16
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

    Item {
        id: shadePad
        anchors.fill: shade
        anchors.margins: 8
        opacity: shade.opacity

        // box-shadow: 0 12px 32px #0006 (approximated by two soft offset layers)
        Rectangle {
            x: dialog.x - 6
            y: dialog.y + 6
            width: dialog.width + 12
            height: dialog.height + 12
            radius: 22
            color: "#14000000"
        }
        Rectangle {
            x: dialog.x - 2
            y: dialog.y + 9
            width: dialog.width + 4
            height: dialog.height
            radius: 18
            color: "#1e000000"
        }

        Rectangle {
            id: dialog
            anchors.top: parent.top
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(parent.width, 640)
            height: Math.min(parent.height, header.height + inputBox.height + 8 + list.contentHeight + 4 + footer.height + 2)
            radius: 16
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
                anchors.topMargin: 1
                height: 45.6
                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Command palette"
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 13
                }
                AppButton {
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Esc"
                    onClicked: root.close()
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
                radius: 10
                color: Theme.surface
                border.width: 1
                border.color: Theme.border
                Rectangle {
                    visible: field.activeFocus
                    anchors.fill: parent
                    anchors.margins: -2
                    radius: 12
                    color: "transparent"
                    border.width: 1
                    border.color: Theme.accent
                }
                TextInput {
                    id: field
                    anchors.fill: parent
                    anchors.leftMargin: 11
                    anchors.rightMargin: 11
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
                topMargin: 2
                bottomMargin: 2
                clip: true
                model: root.results
                delegate: Rectangle {
                    id: rowItem
                    required property var modelData
                    required property int index
                    width: list.width
                    // 1px border + 8px/10px padding; strong 13px and small 11px at line-height 1.5, 4px gap.
                    height: 18 + 19.5 + (modelData.detail ? 4 + 16.5 : 0)
                    radius: 10
                    color: index === root.selected ? Qt.tint(Theme.surface, Qt.rgba(Qt.color(Theme.accent).r, Qt.color(Theme.accent).g, Qt.color(Theme.accent).b, 0.14)) : "transparent"
                    border.width: 1
                    border.color: index === root.selected ? Qt.rgba(Qt.color(Theme.accent).r, Qt.color(Theme.accent).g, Qt.color(Theme.accent).b, 0.45) : "transparent"
                    Column {
                        anchors.left: parent.left
                        anchors.leftMargin: 11
                        anchors.right: groupText.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        Text {
                            width: parent.width
                            text: rowItem.modelData.label
                            elide: Text.ElideRight
                            color: Theme.text
                            font.family: Theme.font_family
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            lineHeightMode: Text.FixedHeight
                            lineHeight: 19.5
                        }
                        Text {
                            visible: !!rowItem.modelData.detail
                            width: parent.width
                            text: rowItem.modelData.detail || ""
                            elide: Text.ElideRight
                            color: Theme.text_hint
                            font.family: Theme.font_family
                            font.pixelSize: 11
                            lineHeightMode: Text.FixedHeight
                            lineHeight: 16.5
                        }
                    }
                    Text {
                        id: groupText
                        anchors.right: parent.right
                        anchors.rightMargin: 11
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
                    anchors.topMargin: 24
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
                anchors.bottomMargin: 1
                height: 37.5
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
                    anchors.verticalCenterOffset: 0.5
                    text: root.notice || "↑ ↓ Navigate · Enter Run · Esc Close"
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 11
                }
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: 0.5
                    text: root.results.length + " shown"
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 11
                }
            }
        }
    }
}
