pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0
import "./settings"
import "../ThemeCache.js" as ThemeCache
import "P8Metrics.js" as Metrics
import "PaletteModel.js" as Model

// Command palette. Ctrl+K or the side button (Shell.palette_open rising edge) opens it. It searches pages, quick
// actions, settings, notes, events, clips and processes, and runs typed commands. PaletteModel.js decides which
// rows show and in what order; this file gathers the items and runs the chosen one.
Item {
    id: root
    required property var viewData
    property bool open: false
    property alias query: field.text
    property string notice: ""
    property bool failed: false
    property bool running: false
    property int fetchSeq: 0
    readonly property bool fieldFocused: field.activeFocus
    readonly property int rowLimit: 24

    property var usage: []
    property var clips: []
    property bool clipsReady: false
    property string clipsNote: ""
    property var calendarEvents: []
    property var processes: []
    property string newNoteId: ""

    visible: (open || shade.opacity > 0) && Shell.mode === "large"
    z: 80

    SettingsModel { id: settingsModel }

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
    readonly property var allowed: {
        const views = { launcher: true, settings: true };
        for (const i of viewData.launcher.items || []) {
            if (i.known && i.enabled)
                views[i.view || i.id] = true;
        }
        return views;
    }
    readonly property var menuItems: {
        const out = Model.templateItems();
        for (const v of pageOrder) {
            if (allowed[v])
                out.push({ id: v === "launcher" ? "appGrid" : "open:" + v, label: labels[v] || (v === "launcher" ? "All apps" : v), group: "Page", kind: "view", view: v });
        }
        for (const q of quickActions)
            out.push({ id: q.key, label: q.label, group: "Action", keywords: "quick actions", kind: "quick" });
        out.push({ id: "timer:five", label: "Start a five-minute timer", group: "Action", keywords: "quick actions countdown 5 minutes", kind: "timer" });
        const cfg = viewData.settings || ({});
        for (const card of settingsModel.cards) {
            for (const row of card.rows) {
                if (!settingVisible(row.id, cfg))
                    continue;
                out.push({
                    id: "setting:" + row.id,
                    label: row.label,
                    group: "Setting",
                    detail: card.title,
                    keywords: [row.hint, row.synonyms, settingsModel.sectionName(card.tab)].concat(row.keys || []).filter(Boolean).join(" "),
                    kind: "setting",
                    rowId: row.id
                });
            }
        }
        return out;
    }
    readonly property var foundItems: {
        const out = [];
        for (const n of allowed.scratchpad && viewData.scratchpad ? viewData.scratchpad.notes : []) {
            const body = Model.oneLine(n.body);
            const title = Model.oneLine(n.title);
            out.push({
                id: "note:" + n.id,
                label: Model.shorten(title || body, 160) || "Empty note",
                group: "Note",
                detail: title && body !== title ? Model.shorten(body, 160) : "",
                keywords: body,
                kind: "note",
                noteId: n.id,
                searchOnly: true
            });
        }
        for (const e of calendarEvents) {
            const key = e.source + ":" + e.uid + ":" + e.startS;
            const when = Qt.formatDateTime(new Date(e.startS * 1000), e.allDay ? "ddd d MMM" : Theme.hour_format === "h24" ? "ddd d MMM, HH:mm" : "ddd d MMM, h:mm AP");
            out.push({
                id: "event:" + key,
                label: Model.shorten(e.summary, 160) || "Untitled event",
                group: "Event",
                detail: when + (e.location ? " · " + Model.shorten(e.location, 80) : ""),
                kind: "event",
                key: key,
                startS: e.startS,
                searchOnly: true
            });
        }
        for (const c of clips) {
            out.push({
                id: "clip:" + c.id,
                label: Model.shorten(c.preview, 160) || c.kind + " clip",
                group: "Clip",
                detail: c.sourceApp ? "From " + c.sourceApp : "Clipboard history",
                kind: "clip",
                clipId: c.id,
                searchOnly: true
            });
        }
        for (const g of Metrics.groups(processes, "", true, "memory", Infinity)) {
            out.push({
                id: "process:" + g.key,
                label: g.lead.name,
                group: "Process",
                detail: (g.members.length > 1 ? g.members.length + " processes" : "PID " + g.lead.pid) + " · " + Metrics.bytes(g.memory),
                kind: "process",
                key: g.key,
                searchOnly: true
            });
        }
        return out;
    }
    readonly property var context: ({
        timer: viewData.timer,
        mixer: viewData.mixer,
        brightness: viewData.brightness,
        scratchpad: allowed.scratchpad ? viewData.scratchpad : null,
        newNoteId: newNoteId,
        clips: clips,
        clipsReady: clipsReady,
        clipsNote: clipsNote
    })
    readonly property var rows: Model.rowsFor(query, menuItems.concat(foundItems), usage, context, rowLimit)

    // The chosen row stays chosen when late results move it; until the user moves, that is the first row.
    property int selection: 0
    property string movedTo: ""
    property bool glide: false
    onRowsChanged: {
        glide = false;
        const at = movedTo ? Model.indexOfId(rows, movedTo) : -1;
        selection = Math.max(0, at);
        Qt.callLater(reveal);
    }
    onQueryChanged: {
        movedTo = "";
        notice = "";
        failed = false;
    }

    function move(index) {
        if (!rows.length)
            return;
        glide = true;
        selection = index;
        movedTo = rows[index].item.id;
        reveal();
    }
    function reveal() {
        const row = rowPool.itemAt(selection);
        if (!row || selection === 0)
            list.contentY = 0;
        else if (row.y < list.contentY)
            list.contentY = row.y;
        else if (row.y + row.height + 8 > list.contentY + list.height)
            list.contentY = row.y + row.height + 8 - list.height;
    }

    function show() {
        const seq = ++fetchSeq;
        const fetch = function (command, args, then) {
            root.viewData.call(command, args, function (ok, reply) {
                if (seq === root.fetchSeq && root.open)
                    then(ok, reply);
            });
        };
        query = "";
        movedTo = "";
        notice = "";
        failed = false;
        running = false;
        clips = [];
        clipsReady = false;
        clipsNote = "";
        calendarEvents = [];
        processes = [];
        newNoteId = freshNoteId();
        open = true;
        Shell.report_palette_open(true);
        Shell.dispatch_intent(JSON.stringify({ type: "pin" }));
        fetch("palette_usage_get", {}, function (ok, reply) {
            if (ok && Array.isArray(reply))
                root.usage = reply;
        });
        if (viewData.settings.clipboardHistory === false) {
            clipsNote = "Clipboard history is off";
        } else {
            fetch("clipboard_list", { query: null, limit: 500 }, function (ok, reply) {
                root.clipsReady = ok && Array.isArray(reply);
                if (root.clipsReady)
                    root.clips = reply;
                else
                    root.notice = root.clipsNote = "Clipboard history unavailable";
            });
        }
        if (allowed.calendar) {
            const startS = Math.floor(Date.now() / 1000);
            const query = { startS: startS, endS: startS + 30 * 86400, localOffsetS: -new Date().getTimezoneOffset() * 60 };
            fetch("calendar_get", { query: query }, function (ok, reply) {
                if (ok && reply && Array.isArray(reply.agenda))
                    root.calendarEvents = reply.agenda;
            });
        }
        if (allowed.monitor) {
            fetch("process_list", {}, function (ok, reply) {
                if (ok && reply && Array.isArray(reply.rows))
                    root.processes = reply.rows;
            });
        }
        Qt.callLater(() => field.forceActiveFocus());
    }
    function hide() {
        fetchSeq += 1;
        open = false;
        field.focus = false;
    }
    function close() {
        hide();
        Shell.report_palette_open(false);
    }
    function freshNoteId() {
        return "n" + Date.now().toString(36) + Math.floor(Math.random() * 1e6).toString(36);
    }

    // Sends the calls one after the other. Closes when all of them worked; a failure stays on screen with its reason.
    function send(calls, item) {
        const seq = fetchSeq;
        const next = function (at) {
            if (at === calls.length) {
                root.remember(item);
                if (seq === root.fetchSeq)
                    root.close();
                return;
            }
            root.viewData.call(calls[at].command, calls[at].args, function (ok, reply) {
                if (ok) {
                    root.accept(calls[at].command, reply);
                    next(at + 1);
                } else if (seq === root.fetchSeq) {
                    root.running = false;
                    root.newNoteId = root.freshNoteId();
                    root.failed = true;
                    root.notice = reply && reply.message ? reply.message : "That did not work";
                }
            });
        };
        running = true;
        next(0);
    }
    // These replies carry the new state of their topic.
    function accept(command, reply) {
        if (!reply)
            return;
        if (command === "settings_patch")
            viewData.applyEvent("settings-changed", reply);
        else if (/^(timer|mixer|brightness|scratchpad|toggles|tiles|autoclicker)_command$/.test(command))
            viewData.applyEvent(command.replace("_command", "-changed"), reply);
    }
    function remember(item) {
        if (["view", "quick", "timer", "setting", "command"].includes(item.kind))
            viewData.call("palette_usage_record", { id: item.id });
    }

    function runQuickAction(item) {
        const op = (command, value) => send([{ command: command, args: { op: value } }], item);
        const instant = () => { remember(item); close(); };
        switch (item.id) {
        case "playPause":
        case "nextTrack":
        case "previousTrack": {
            const type = { playPause: "playPause", nextTrack: "next", previousTrack: "previous" }[item.id];
            send([{ command: "media_control", args: { cmd: { type: type } } }], item);
            break;
        }
        case "toggleDnd":
            Shell.dispatch_intent(JSON.stringify({ type: "setDnd", on: !Shell.dnd }));
            instant();
            break;
        case "micMute":
            if (viewData.toggles && viewData.toggles.micAvailable) {
                op("toggles_command", { type: "micMute", muted: !viewData.toggles.micMuted });
            } else {
                failed = true;
                notice = "Microphone control unavailable";
            }
            break;
        case "cyclePowerProfile":
            op("toggles_command", { type: "cycleProfile" });
            break;
        case "keepAwake":
            op("tiles_command", { type: "keepAwake", on: !(viewData.tiles && viewData.tiles.keepAwake && viewData.tiles.keepAwake.on), durationMs: null });
            break;
        case "screenshot":
        case "pickColour":
            Shell.collapse();
            op("tiles_command", { type: item.id });
            break;
        case "toggleAutoclicker": {
            const clicking = !!(viewData.autoclicker && viewData.autoclicker.running);
            if (!clicking)
                Shell.collapse();
            op("autoclicker_command", { type: clicking ? "stop" : "start" });
            break;
        }
        case "toggleGameMode":
            send([{ command: "settings_patch", args: { patch: { gameMode: !Shell.game_mode } } }], item);
            break;
        case "collapse":
            instant();
            Shell.collapse();
            break;
        }
    }
    // `at` is where the page opens from: the click, or the middle of the row for Enter.
    function openPage(view, landing, at) {
        Shell.hint_navigation("forward", at.x, at.y);
        if (landing)
            viewData.landing = Object.assign({ view: view }, landing);
        Shell.select_view(view);
        close();
    }
    function run(item, at) {
        if (!open || running)
            return;
        switch (item.kind) {
        case "template":
            query = item.fill;
            break;
        case "view":
            remember(item);
            openPage(item.view, null, at);
            break;
        case "event":
            openPage("calendar", { key: item.key, startS: item.startS }, at);
            break;
        case "note":
            openPage("scratchpad", { noteId: item.noteId }, at);
            break;
        case "process":
            openPage("monitor", { key: item.key, name: item.label }, at);
            break;
        case "setting":
            remember(item);
            Shell.hint_navigation("forward", at.x, at.y);
            close();
            viewData.openSetting(item.rowId);
            break;
        case "clip":
            send([{ command: "clipboard_copy", args: { id: item.clipId } }], item);
            break;
        case "timer":
            send(Model.commandRow("timer 5m", context).calls, item);
            break;
        case "command":
            send(item.calls, item);
            break;
        case "quick":
            runQuickAction(item);
            break;
        }
    }
    function runSelected() {
        const row = rowPool.itemAt(selection);
        if (selection < rows.length)
            run(rows[selection].item, row.mapToItem(null, row.width / 2, row.height / 2));
    }
    function enterVerb(kind) {
        switch (kind) {
        case "view": case "event": case "note": case "process": case "setting": return "Open";
        case "clip": return "Copy";
        case "template": return "Fill in";
        }
        return "Run";
    }

    // Side-button open
    Connections {
        target: Shell
        function onPalette_openChanged() {
            if (Shell.palette_open && !root.open)
                Qt.callLater(root.show);
            else if (!Shell.palette_open && root.open)
                root.hide();
        }
        function onModeChanged() {
            if (Shell.mode !== "large" && root.open) {
                root.hide();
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
            enabled: root.open
            onClicked: root.close()
        }
    }

    Item {
        id: shadePad
        anchors.fill: shade
        anchors.margins: 8
        opacity: shade.opacity
        enabled: root.open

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
            height: Math.min(parent.height, header.height + inputBox.height + 8 + list.contentHeight + footer.height + 2)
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
                    maximumLength: 500
                    color: Theme.text
                    selectionColor: Theme.accent
                    font.family: Theme.font_family
                    font.pixelSize: 14
                    clip: true
                    Accessible.role: Accessible.EditableText
                    Accessible.name: "Search or type a command"
                    Keys.onPressed: function (event) {
                        const count = root.rows.length;
                        switch (event.key) {
                        case Qt.Key_Escape: root.close(); break;
                        case Qt.Key_Down:
                        case Qt.Key_Tab: root.move(Model.step(root.selection, 1, count)); break;
                        case Qt.Key_Up:
                        case Qt.Key_Backtab: root.move(Model.step(root.selection, -1, count)); break;
                        case Qt.Key_Home: root.move(0); break;
                        case Qt.Key_End: root.move(count - 1); break;
                        case Qt.Key_Return:
                        case Qt.Key_Enter:
                            if (!event.isAutoRepeat)
                                root.runSelected();
                            break;
                        default: return;
                        }
                        event.accepted = true;
                    }
                    Text {
                        visible: field.text.length === 0
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Search, or type a command like timer 15m"
                        color: Theme.text_hint
                        font: field.font
                    }
                }
            }

            Flickable {
                id: list
                anchors.top: inputBox.bottom
                anchors.topMargin: 8
                anchors.bottom: footer.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                contentHeight: (root.rows.length ? rowColumn.height : 60) + 8
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                Rectangle {
                    id: marker
                    objectName: "paletteMarker"
                    readonly property Item row: rowPool.count > root.selection ? rowPool.itemAt(root.selection) : null
                    visible: root.rows.length > 0 && root.rows[root.selection]?.item.kind !== "hint"
                    y: row ? rowColumn.y + row.y : 0
                    width: parent.width
                    height: row ? row.height : 0
                    radius: 10
                    color: Qt.tint(Theme.surface, Qt.alpha(Theme.accent, 0.14))
                    border.width: 1
                    border.color: Qt.alpha(Theme.accent, 0.45)
                    Behavior on y {
                        enabled: root.glide && !Theme.reduce_motion
                        NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                    }
                    Behavior on height {
                        enabled: root.glide && !Theme.reduce_motion
                        NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                    }
                }
                Column {
                    id: rowColumn
                    y: 2
                    width: parent.width
                    Repeater {
                        id: rowPool
                        // A fixed pool: rows keep their items, and so their hover tint, while the results change.
                        model: root.rowLimit
                        delegate: Item {
                            id: rowItem
                            required property int index
                            readonly property var row: root.rows[index] ?? null
                            readonly property var item: row ? row.item : ({ label: "", detail: "", group: "", kind: "" })
                            objectName: "paletteRow" + index
                            visible: row !== null
                            width: rowColumn.width
                            // 1px border + 8px/10px padding; strong 13px and small 11px at line-height 1.5, 4px gap.
                            height: 18 + 19.5 + (item.detail ? 4 + 16.5 : 0)
                            Accessible.role: Accessible.ListItem
                            Accessible.name: item.label + ", " + item.group
                            Accessible.selected: index === root.selection
                            Rectangle {
                                anchors.fill: parent
                                radius: 10
                                color: Theme.v_hover
                                opacity: rowArea.containsMouse && rowItem.item.kind !== "hint" ? 1 : 0
                                Behavior on opacity {
                                    enabled: !Theme.reduce_motion
                                    NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                                }
                            }
                            Column {
                                anchors.left: parent.left
                                anchors.leftMargin: 11
                                anchors.right: groupText.left
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 4
                                Text {
                                    width: parent.width
                                    text: Model.markup(rowItem.item.label, rowItem.row ? rowItem.row.ranges : [], String(Theme.accent))
                                    textFormat: Text.StyledText
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                    color: rowItem.item.kind === "hint" ? Theme.text_hint : Theme.text
                                    font.family: Theme.font_family
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    lineHeightMode: Text.FixedHeight
                                    lineHeight: 19.5
                                }
                                Text {
                                    visible: !!rowItem.item.detail
                                    width: parent.width
                                    text: rowItem.item.detail || ""
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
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
                                text: rowItem.item.group
                                color: Theme.text_hint
                                font.family: Theme.font_family
                                font.pixelSize: 11
                            }
                            MouseArea {
                                id: rowArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: rowItem.item.kind === "hint" ? Qt.ArrowCursor : Qt.PointingHandCursor
                                onClicked: mouse => root.run(rowItem.item, mapToItem(null, mouse.x, mouse.y))
                            }
                        }
                    }
                }
                Text {
                    visible: root.rows.length === 0
                    x: 12
                    y: 22
                    text: "Nothing found"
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
                    readonly property string kind: root.rows.length ? root.rows[root.selection]?.item.kind ?? "" : ""
                    objectName: "paletteFooter"
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.right: shownText.left
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: 0.5
                    text: root.notice || (kind && kind !== "hint" ? "↑ ↓ Navigate · Enter " + root.enterVerb(kind) + " · Esc Close" : "Esc Close")
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: root.failed ? Theme.error : Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 11
                }
                Text {
                    id: shownText
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: 0.5
                    text: root.rows.length + " shown"
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 11
                }
            }
        }
    }
}
