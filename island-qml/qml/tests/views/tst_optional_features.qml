pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"
import "../../views/settings"

Item {
    id: host
    width: 640
    height: 680

    function findChildText(item, needle) {
        if (!item) return null;
        if (typeof item.text === "string" && item.text.indexOf(needle) !== -1)
            return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const hit = findChildText(kids[i], needle);
            if (hit) return hit;
        }
        return null;
    }

    function findClickableWithText(item, needle) {
        const label = findChildText(item, needle);
        if (!label) return null;
        let cur = label;
        while (cur && cur !== item) {
            if (typeof cur.clicked === "function")
                return cur;
            cur = cur.parent;
        }
        return null;
    }

    TestCase {
        name: "OptionalQuickInfoAndCalendarSetup"
        when: windowShown

        function cleanup() {
            Backend.invokeHook = null;
        }

        function test_terminal_chunks_bypass_unrelated_event_decoders() {
            const data = createTemporaryObject(Qt.createComponent("../../views/ViewData.qml"), host);
            const info = createTemporaryObject(Qt.createComponent("../../views/QuickInfoView.qml"), host);
            const notices = createTemporaryObject(Qt.createComponent("../../notices/NoticeController.qml"), host);
            verify(data && info && notices);
            // A decoder that opens this payload instead of checking the topic first will warn.
            failOnWarning(/ViewData: bad event terminal-event/);
            Backend.event("terminal-event", "{");
            Backend.event("media-changed", '{"nowPlaying":{"title":"Track"}}');
            Backend.event("weather-changed", '{"temp":18}');
            Backend.event("island-state-changed", '{"rev":42,"mode":"large"}');
            compare(data.media.title, "Track");
            compare(info.weather.temp, 18);
            compare(notices.rev, 42);
            compare(data.stateRev, 42);
        }

        function test_voice_refresh_once_per_activation() {
            const comp = Qt.createComponent("../../views/VoiceControls.qml");
            compare(comp.status, Component.Ready, comp.errorString());
            let refreshes = 0;
            Backend.invokeHook = function(id, cmd, args) {
                if (cmd === "voice_panel" && JSON.parse(args).op.type === "refresh")
                    refreshes++;
            };
            const mode = Backend.test_mode;
            Backend.test_mode = "";
            try {
                const controls = createTemporaryObject(comp, host, { active: true });
                verify(controls);
                compare(refreshes, 1);
                wait(50); // Include any queued Timer.triggeredOnStart.
                compare(refreshes, 1);
                controls.active = false;
                wait(50);
                compare(refreshes, 1);
                controls.active = true;
                compare(refreshes, 2);
                wait(50);
                compare(refreshes, 2);
            } finally {
                Backend.test_mode = mode;
            }
        }

        function test_launcher_quick_info_is_toggleable_module_not_locked_extra() {
            const defaultItems = [
                { id: "terminal", label: "Hermes", icon: "terminal", view: "terminal", enabled: true, locked: true, order: 0 },
                { id: "settings", label: "Settings", icon: "settings", view: "settings", enabled: true, locked: true, order: 1 },
                { id: "monitor", label: "Monitor", icon: "monitor", view: "monitor", enabled: true, locked: false, order: 2 },
                { id: "quick-info", label: "Quick Info", icon: "weather", view: "quickInfo", enabled: true, locked: false, order: 3 },
            ];
            let launcherState = { rev: 1, editing: false, items: defaultItems };
            const ops = [];
            const fakeViewData = {
                launcher: launcherState,
                view: "launcher",
                op: function(cmd, opObj, cb) {
                    ops.push({ cmd: cmd, op: opObj });
                    if (cb) cb(true, {});
                }
            };
            const comp = Qt.createComponent("../../views/LauncherView.qml");
            compare(comp.status, Component.Ready, comp.errorString());
            const launcher = createTemporaryObject(comp, host, {
                width: 580,
                height: 500,
                forceActive: true,
                viewData: fakeViewData,
            });
            verify(launcher !== null);

            // Default: quick-info is in allIds/shownIds as a real module, never "__quickInfo".
            verify(launcher.allIds.indexOf("__quickInfo") === -1);
            verify(launcher.allIds.indexOf("quick-info") !== -1);
            verify(launcher.shownIds.indexOf("quick-info") !== -1);
            compare(launcher.hiddenIds.length, 0);

            // Hide (disable) quick-info preserves unrelated monitor tile.
            launcher.viewData = {
                launcher: {
                    rev: 2,
                    editing: true,
                    items: defaultItems.map(it => it.id === "quick-info"
                        ? Object.assign({}, it, { enabled: false })
                        : it),
                },
                view: "launcher",
                op: fakeViewData.op,
            };
            verify(launcher.shownIds.indexOf("quick-info") === -1);
            verify(launcher.hiddenIds.indexOf("quick-info") !== -1);
            verify(launcher.shownIds.indexOf("monitor") !== -1);

            // Restore (enable) quick-info returns it to shownIds.
            launcher.viewData = {
                launcher: { rev: 3, editing: false, items: defaultItems },
                view: "launcher",
                op: fakeViewData.op,
            };
            verify(launcher.shownIds.indexOf("quick-info") !== -1);
            verify(launcher.hiddenIds.indexOf("quick-info") === -1);
        }

        function test_calendar_queries_once_on_creation() {
            const comp = Qt.createComponent("../../views/CalendarView.qml");
            compare(comp.status, Component.Ready, comp.errorString());
            const queries = [];
            Backend.invokeHook = function(id, cmd, args) {
                if (cmd === "calendar_get")
                    queries.push(JSON.parse(args).query);
            };
            const mode = Backend.test_mode;
            Backend.test_mode = "";
            try {
                const cal = createTemporaryObject(comp, host, { width: 640, height: 600 });
                verify(cal);
                compare(queries.length, 1);
                wait(50);
                compare(queries.length, 1);
                const first = cal.displayMonth;
                const next = new Date(first.getFullYear(), first.getMonth() + 1, 1);
                cal.displayMonth = next;
                compare(queries.length, 2);
                compare(queries[1].startS, queries[0].endS);
                cal.queryCalendar();
                Backend.event("calendar-changed", "{}");
                compare(queries.length, 4);
                cal.active = false;
                Backend.event("calendar-changed", "{}");
                compare(queries.length, 4);
                cal.active = true;
                compare(queries.length, 5);
                const restored = createTemporaryObject(comp, host, { displayMonth: next });
                verify(restored);
                compare(queries.length, 6);
                compare(queries[5], queries[1]);
            } finally {
                Backend.test_mode = mode;
            }
        }

        function test_calendar_skip_persists_without_auth_and_preserves_local_and_existing() {
            const calls = [];
            const calendarPayload = {
                rev: 1,
                available: true,
                detail: "",
                configured: false,
                stale: false,
                ageMs: null,
                updatedAt: null,
                agenda: [
                    {
                        uid: "local-1",
                        summary: "Local planning",
                        location: null,
                        startS: Math.floor(Date.now() / 1000) + 3600,
                        endS: Math.floor(Date.now() / 1000) + 7200,
                        allDay: false,
                        source: "local",
                        readOnly: false,
                    }
                ],
            };
            Backend.invokeHook = function(reqId, cmd, argsJson) {
                calls.push({ cmd: cmd, args: JSON.parse(argsJson || "{}") });
                if (cmd === "settings_patch") {
                    Qt.callLater(() => Backend.result(reqId, true, JSON.stringify({ calendarSetupSkipped: true })));
                } else if (cmd === "calendar_get") {
                    Qt.callLater(() => Backend.result(reqId, true, JSON.stringify(calendarPayload)));
                }
            };

            const comp = Qt.createComponent("../../views/CalendarView.qml");
            compare(comp.status, Component.Ready, comp.errorString());
            const cal = createTemporaryObject(comp, host, {
                width: 580,
                height: 620,
                active: true,
                viewData: { settings: { calendarSetupSkipped: false } },
            });
            verify(cal !== null);
            cal.queryCalendar();
            wait(20);

            // Default: Connect banner & Skip for now button are visible, local event works.
            const connectHeading = host.findChildText(cal, "Connect your calendar");
            verify(connectHeading !== null && connectHeading.visible);
            const skipBtn = host.findClickableWithText(cal, "Skip for now");
            verify(skipBtn !== null && skipBtn.visible);
            verify(host.findChildText(cal, "Local planning") !== null);

            // Skipping saves calendarSetupSkipped=true without triggering any subscription/auth/link call.
            skipBtn.clicked();
            wait(20);
            compare(calls.filter(c => c.cmd === "calendar_set_subscription").length, 0);
            compare(calls.filter(c => c.cmd === "terminal_open_link").length, 0);
            const patchCalls = calls.filter(c => c.cmd === "settings_patch");
            compare(patchCalls.length, 1);
            compare(patchCalls[0].args.patch.calendarSetupSkipped, true);
            verify(!connectHeading.visible);

            // Local features and local events remain visible when skipped.
            verify(host.findChildText(cal, "Local planning") !== null);
            const newEventBtn = host.findClickableWithText(cal, "New local event");
            verify(newEventBtn !== null && newEventBtn.visible);

            // Existing configured account remains visible even if calendarSetupSkipped is true.
            calendarPayload.configured = true;
            cal.queryCalendar();
            wait(20);
            const connectedRow = host.findChildText(cal, "Calendar subscription connected");
            verify(connectedRow !== null && connectedRow.visible);
        }

        function test_settings_calendar_connect_can_connect_after_skip() {
            const calls = [];
            let connectedSignal = [];
            Backend.invokeHook = function(reqId, cmd, argsJson) {
                const args = JSON.parse(argsJson || "{}");
                calls.push({ cmd: cmd, args: args });
                if (cmd === "calendar_set_subscription") {
                    Qt.callLater(() => Backend.result(reqId, true, JSON.stringify({ configured: args.url !== null })));
                } else if (cmd === "calendar_get") {
                    Qt.callLater(() => Backend.result(reqId, true, JSON.stringify({
                        rev: 2, available: true, detail: "", configured: true,
                        stale: false, ageMs: null, updatedAt: null, agenda: []
                    })));
                }
            };

            const comp = Qt.createComponent("../../views/settings/SettingsCalendarConnect.qml");
            compare(comp.status, Component.Ready, comp.errorString());
            const widget = createTemporaryObject(comp, host, {
                width: 460,
                setupSkipped: true,
            });
            verify(widget !== null);
            widget.subscriptionUpdated.connect(function(conn) { connectedSignal.push(conn); });

            verify(host.findChildText(widget, "setup prompt skipped") !== null);
            widget.setSubscription("https://example.invalid/basic.ics");
            wait(20);
            compare(calls[0].cmd, "calendar_set_subscription");
            compare(calls[0].args.url, "https://example.invalid/basic.ics");
            compare(connectedSignal, [true]);
            verify(widget.configured);
        }
    }
}
