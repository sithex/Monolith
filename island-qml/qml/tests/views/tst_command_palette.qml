pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"

Item {
    id: host
    width: 760
    height: 640

    property var sent: []
    property var replies: ({})
    property var failures: ({})

    Component { id: dataComponent; ViewData {} }
    Component { id: paletteComponent; CommandPalette { anchors.fill: parent } }
    Component { id: calendarComponent; CalendarView { width: 640; height: 560 } }
    Component { id: scratchpadComponent; ScratchpadView { width: 640 } }
    Component { id: monitorComponent; MonitorView { width: 640; height: 560; active: true } }
    SignalSpy { id: transitions; target: Shell; signalName: "prepare_page_transition" }
    SignalSpy { id: settingLinks; signalName: "openSetting" }

    TestCase {
        name: "CommandPalette"
        when: windowShown

        property var data: null
        property var palette: null
        readonly property var modules: ["terminal", "mixer", "music", "timer", "calendar", "monitor", "clipboard", "scratchpad", "brightness", "autoclicker"]
        readonly property var idle: ({ countdownStatus: "idle", pomodoroStatus: "idle", stopwatchStatus: "idle" })

        function process(pid, ppid, name, memory) {
            return { pid: pid, ppid: ppid, startTicks: pid * 10, name: name, command: "/usr/bin/" + name, cpu: 1, memoryBytes: memory, gpu: null, vramBytes: null, threads: 1, own: true };
        }
        function init() {
            const soon = Math.floor(Date.now() / 1000) + 3600;
            host.sent = [];
            host.failures = {};
            host.replies = {
                palette_usage_get: [],
                clipboard_list: [
                    { id: "c1", kind: "text", preview: "https://discord.com/channels/42", sourceApp: "Firefox" },
                    { id: "c2", kind: "text", preview: "Zebra crossing <b>photo</b>", sourceApp: null }
                ],
                calendar_get: { agenda: [{ uid: "u1", source: "local", summary: "Dentist", startS: soon, endS: soon + 1800, allDay: false, location: "High Street", readOnly: false }], available: true, configured: true, stale: false },
                process_list: { rows: [process(10, 1, "vesktop", 4e8), process(11, 10, "vesktop", 1e8), process(12, 1, "kwrite", 2e7)] }
            };
            Backend.invokeHook = function (id, command, json) {
                host.sent = host.sent.concat([{ command: command, args: JSON.parse(json) }]);
                const failure = host.failures[command];
                const reply = failure ? { message: failure } : host.replies[command] ?? null;
                Qt.callLater(() => Backend.result(id, !failure, JSON.stringify(reply)));
            };
            Shell.mode = "large";
            Shell.view = "home";
            Shell.navigateOnSelect = true;
            Shell.palette_open = false;
            Shell.intents = [];
            Shell.collapseCount = 0;
            Theme.reduce_motion = true;
            data = createTemporaryObject(dataComponent, host);
            data.launcher = { items: modules.map(m => ({ id: m, known: true, enabled: true })) };
            data.settings = { clipboardHistory: true };
            data.timer = idle;
            data.mixer = { available: true, defaultSink: "spk", sinks: [{ name: "spk", description: "Speakers", percent: 50, muted: false }] };
            data.brightness = { available: true, displays: [{ name: "DP-1", label: "Main", percent: 80 }] };
            data.scratchpad = { rev: 1, available: true, detail: "", dirty: false, notes: [
                { id: "n1", title: "Shopping", body: "Shopping\noat milk", updatedMs: 2, pinned: false },
                { id: "n2", title: "Garage code", body: "Garage code\nask Sam", updatedMs: 1, pinned: false }
            ] };
            data.toggles = { micAvailable: true, micMuted: false };
            data.tiles = { keepAwake: { on: false } };
            data.autoclicker = { running: false };
            settingLinks.target = data;
            settingLinks.clear();
            palette = createTemporaryObject(paletteComponent, host, { viewData: data });
            verify(palette);
        }
        function cleanup() {
            Backend.invokeHook = null;
            Backend.test_mode = "p11m";
            Shell.palette_open = false;
            Shell.navigateOnSelect = false;
            Theme.reduce_motion = true;
        }
        function open() {
            palette.show();
            tryVerify(() => palette.fieldFocused);
            tryVerify(() => palette.processes.length === 3 && palette.clipsReady);
            host.sent = [];
            transitions.clear();
        }
        // The commands sent since the palette opened, without the usage count.
        function calls() {
            return host.sent.filter(c => c.command !== "palette_usage_record");
        }
        function recorded() {
            return host.sent.filter(c => c.command === "palette_usage_record").map(c => c.args.id);
        }
        function type(text) {
            palette.query = text;
        }
        function first() {
            return palette.rows[0].item;
        }
        function rowItem(index) {
            return findChild(palette, "paletteRow" + index);
        }
        function typeAndEnter(text, id) {
            open();
            type(text);
            compare(first().id, id);
            keyClick(Qt.Key_Return);
            tryVerify(() => !palette.open);
        }

        function test_quick_actions_data() {
            const op = (command, value) => [{ command: command, args: { op: value } }];
            return [
                { tag: "playPause", text: "Play / pause", calls: [{ command: "media_control", args: { cmd: { type: "playPause" } } }] },
                { tag: "nextTrack", text: "Next track", calls: [{ command: "media_control", args: { cmd: { type: "next" } } }] },
                { tag: "previousTrack", text: "Previous track", calls: [{ command: "media_control", args: { cmd: { type: "previous" } } }] },
                { tag: "toggleDnd", text: "Do Not Disturb", calls: [], intent: { type: "setDnd", on: true } },
                { tag: "micMute", text: "Mute microphone", calls: op("toggles_command", { type: "micMute", muted: true }) },
                { tag: "cyclePowerProfile", text: "Cycle power profile", calls: op("toggles_command", { type: "cycleProfile" }) },
                { tag: "keepAwake", text: "Caffeine", calls: op("tiles_command", { type: "keepAwake", on: true, durationMs: null }) },
                { tag: "screenshot", text: "Screenshot", calls: op("tiles_command", { type: "screenshot" }), collapses: 1 },
                { tag: "pickColour", text: "Colour picker", calls: op("tiles_command", { type: "pickColour" }), collapses: 1 },
                { tag: "toggleAutoclicker", text: "Start / stop autoclicker", calls: op("autoclicker_command", { type: "start" }), collapses: 1 },
                { tag: "toggleGameMode", text: "Game mode", calls: [{ command: "settings_patch", args: { patch: { gameMode: true } } }] },
                { tag: "collapse", text: "Minimize island", calls: [], collapses: 1 },
                { tag: "timer:five", text: "Start a five-minute timer", calls: op("timer_command", { type: "setCountdown", durationMs: 300000 }).concat(op("timer_command", { type: "start", kind: "countdown" })) }
            ];
        }
        function test_quick_actions(row) {
            typeAndEnter(row.text, row.tag);
            compare(calls(), row.calls);
            compare(recorded(), [row.tag]);
            compare(Shell.collapseCount, row.collapses ?? 0);
            if (row.intent)
                compare(Shell.intents[Shell.intents.length - 1], row.intent);
        }

        function test_typed_commands_data() {
            const op = (command, value) => ({ command: command, args: { op: value } });
            const start = kind => op("timer_command", { type: "start", kind: kind });
            return [
                { tag: "timer", text: "timer 1h30", label: "Start a timer for 1 hour 30 minutes", calls: [op("timer_command", { type: "setCountdown", durationMs: 5400000 }), start("countdown")] },
                { tag: "focus", text: "focus 45m", label: "Focus for 45 minutes", calls: [op("timer_command", { type: "configurePomodoro", focusMs: 2700000, shortBreakMs: 300000, longBreakMs: 900000, rounds: 4, autoStart: false }), start("pomodoro")] },
                { tag: "vol", text: "vol 35", label: "Set volume to 35%", calls: [op("mixer_command", { type: "sinkVolume", name: "spk", percent: 35 })] },
                { tag: "brightness", text: "brightness 160", label: "Set brightness to 100%", calls: [op("brightness_command", { type: "drag", name: "DP-1", percent: 100 }), op("brightness_command", { type: "release", name: "DP-1" })] },
                { tag: "calc", text: "128*4", label: "= 512", calls: [{ command: "terminal_copy", args: { text: "512" } }] },
                { tag: "clip", text: "clip discord", label: "Copy clip: https://discord.com/channels/42", calls: [{ command: "clipboard_copy", args: { id: "c1" } }] }
            ];
        }
        function test_typed_commands(row) {
            open();
            type(row.text);
            compare(first().label, row.label);
            keyClick(Qt.Key_Return);
            tryVerify(() => !palette.open);
            compare(calls(), row.calls);
            compare(recorded(), ["command:" + row.tag]);
        }
        function test_note_is_created_then_written() {
            typeAndEnter("note buy coffee", "command:note");
            const ops = calls().map(c => c.args.op);
            compare(calls().map(c => c.command), ["scratchpad_command", "scratchpad_command"]);
            compare(ops.map(o => o.type), ["create", "edit"]);
            compare(ops[1].id, ops[0].id);
            compare(ops[1].body, "buy coffee");
            verify(!JSON.stringify(recorded()).includes("coffee"));
        }

        function test_bad_input_does_nothing_data() {
            return ["timer banana 5", "vol loud 9", "calc 1/0", "brightness -5", "clip nothing-like-this"].map(t => ({ tag: t }));
        }
        function test_bad_input_does_nothing(row) {
            open();
            type(row.tag);
            compare(first().kind, "hint");
            compare(palette.selection, 0);
            verify(!findChild(palette, "paletteMarker").visible);
            verify(!palette.rows.some(r => r.item.kind === "template"));
            keyClick(Qt.Key_Return);
            mouseClick(rowItem(0));
            wait(20);
            verify(palette.open);
            compare(host.sent, []);
        }
        function test_failure_stays_open_with_the_reason() {
            host.failures = { timer_command: "Timer service stopped" };
            open();
            type("timer 5m");
            keyClick(Qt.Key_Return);
            tryCompare(palette, "notice", "Timer service stopped");
            verify(palette.open);
            compare(calls().length, 1);
            compare(recorded(), []);
            host.failures = {};
            keyClick(Qt.Key_Return);
            tryVerify(() => !palette.open);
        }

        function test_page_opens_from_the_row() {
            open();
            type("mixer");
            const row = rowItem(0);
            const middle = row.mapToItem(null, row.width / 2, row.height / 2);
            compare(first().id, "open:mixer");
            keyClick(Qt.Key_Return);
            compare(Shell.view, "mixer");
            compare(transitions.count, 1);
            fuzzyCompare(transitions.signalArguments[0][0], middle.x, 0.5);
            fuzzyCompare(transitions.signalArguments[0][1], middle.y, 0.5);
        }
        function test_page_opens_from_the_click() {
            open();
            type("mixer");
            waitForItemPolished(rowItem(0));
            const point = rowItem(0).mapToItem(null, 40, 12);
            mouseClick(rowItem(0), 40, 12);
            compare(Shell.view, "mixer");
            fuzzyCompare(transitions.signalArguments[0][0], point.x, 0.5);
            fuzzyCompare(transitions.signalArguments[0][1], point.y, 0.5);
        }
        function test_setting_opens_its_row() {
            open();
            type("reduce motion");
            compare(first().kind, "setting");
            const id = first().rowId;
            keyClick(Qt.Key_Return);
            compare(settingLinks.count, 1);
            compare(settingLinks.signalArguments[0][0], id);
            verify(Shell.pendingHint);
            Shell.pendingHint = null;
            verify(!palette.open);
        }
        function test_event_opens_in_the_calendar() {
            Backend.test_mode = "";
            const event = host.replies.calendar_get.agenda[0];
            typeAndEnter("dentist", "event:local:u1:" + event.startS);
            compare(Shell.view, "calendar");
            const view = createTemporaryObject(calendarComponent, host, { viewData: data });
            tryCompare(view, "eventSelection", "local:u1:" + event.startS);
            compare(view.displayMonth.getMonth(), new Date(event.startS * 1000).getMonth());
            compare(data.landing, null);
        }
        function test_event_opens_in_a_calendar_that_is_already_there() {
            Backend.test_mode = "";
            const event = Object.assign({}, host.replies.calendar_get.agenda[0]);
            const later = new Date();
            later.setMonth(later.getMonth() + 1, 12);
            event.startS = Math.floor(later.getTime() / 1000);
            host.replies.calendar_get = Object.assign({}, host.replies.calendar_get, { agenda: [event] });
            const view = createTemporaryObject(calendarComponent, host, { viewData: data });
            typeAndEnter("dentist", "event:local:u1:" + event.startS);
            tryCompare(view, "eventSelection", "local:u1:" + event.startS);
            compare(view.displayMonth.getMonth(), later.getMonth());
        }
        function test_note_opens() {
            typeAndEnter("garage", "note:n2");
            compare(Shell.view, "scratchpad");
            const view = createTemporaryObject(scratchpadComponent, host, { viewData: data });
            compare(view.noteId, "n2");
        }
        function test_process_opens_selected_in_monitor() {
            typeAndEnter("vesktop", "process:10:100");
            compare(Shell.view, "monitor");
            const view = createTemporaryObject(monitorComponent, host, { viewData: data });
            verify(view.processes);
            const list = findChild(view, "processesView");
            tryVerify(() => list.rows.length === 1);
            compare(list.expanded, "10:100");
            compare(list.wanted, "");
        }
        function test_clip_is_copied() {
            typeAndEnter("zebra", "clip:c2");
            compare(calls(), [{ command: "clipboard_copy", args: { id: "c2" } }]);
            compare(recorded(), []);
        }

        function test_first_open_shows_commands_then_pages() {
            open();
            compare(first().id, "command:timer");
            compare(palette.rows.map(r => r.item.kind).filter((k, i, all) => k !== all[i - 1]).slice(0, 2), ["template", "view"]);
            verify(!palette.rows.some(r => r.item.searchOnly));
            keyClick(Qt.Key_Return);
            compare(palette.query, "timer ");
            compare(first().kind, "hint");
            compare(calls(), []);
        }
        function test_empty_search_shows_used_items_first() {
            host.replies.palette_usage_get = [{ id: "open:music", count: 3 }, { id: "toggleDnd", count: 1 }, { id: "gone", count: 9 }];
            open();
            compare(palette.rows.slice(0, 2).map(r => r.item.id), ["open:music", "toggleDnd"]);
            compare(palette.selection, 0);
        }
        function test_reopening_starts_clean() {
            open();
            type("mixer");
            keyClick(Qt.Key_Escape);
            verify(!palette.open);
            verify(!Shell.palette_open);
            open();
            compare(palette.query, "");
        }
        function test_no_results() {
            open();
            type("qqqqzzzz");
            compare(palette.rows.length, 0);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Return);
            verify(palette.open);
            compare(calls(), []);
        }
        function test_long_text_stays_in_its_row() {
            host.replies.clipboard_list = [{ id: "long", kind: "text", preview: "wide ".repeat(200), sourceApp: "x".repeat(300) }];
            open();
            type("wide");
            waitForItemPolished(rowItem(0));
            compare(first().id, "clip:long");
            compare(rowItem(0).height, 58);
            verify(rowItem(0).x + rowItem(0).width <= palette.width);
        }
        function test_keys_move_and_hover_does_not() {
            open();
            const last = palette.rows.length - 1;
            keyClick(Qt.Key_Down);
            compare(palette.selection, 1);
            keyClick(Qt.Key_Tab);
            compare(palette.selection, 2);
            keyClick(Qt.Key_Backtab, Qt.ShiftModifier);
            keyClick(Qt.Key_Up);
            keyClick(Qt.Key_Up);
            compare(palette.selection, last);
            verify(palette.fieldFocused);
            keyClick(Qt.Key_Home);
            compare(palette.selection, 0);
            mouseMove(rowItem(3), 30, 10);
            mouseMove(rowItem(3), 32, 11);
            compare(palette.selection, 0);
        }
        function test_late_results_keep_the_chosen_row() {
            open();
            type("o");
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Down);
            const chosen = palette.rows[palette.selection].item.id;
            palette.usage = [{ id: palette.rows[6].item.id, count: 5 }];
            compare(palette.rows[palette.selection].item.id, chosen);
        }
        function test_closing_fades_out() {
            Theme.reduce_motion = false;
            open();
            wait(200);
            keyClick(Qt.Key_Escape);
            verify(!palette.open);
            verify(palette.visible);
            verify(!palette.fieldFocused);
            tryVerify(() => !palette.visible);
        }
        function test_disabled_pages_are_not_searched() {
            data.launcher = { items: [] };
            data.settings = { clipboardHistory: false };
            palette.show();
            tryVerify(() => palette.fieldFocused);
            compare(host.sent.map(c => c.command), ["palette_usage_get"]);
            type("clip discord");
            compare(first().label, "Clipboard history is off");
            type("garage");
            verify(!palette.rows.some(r => r.item.kind === "note"));
        }
    }
}
