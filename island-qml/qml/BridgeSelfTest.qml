import QtQuick
import com.monolith.island

Item {
    id: testRoot

    property var pending: ({})
    property var receivedEvents: ({})
    property int passedChecks: 0
    property int failedChecks: 0
    property var errors: []
    property bool finalized: false

    function fail(msg) {
        failedChecks += 1;
        errors.push(msg);
        console.warn("P3_QML_FAIL:", msg);
    }

    function pass(label) {
        passedChecks += 1;
        console.log("P3_QML_OK:", label);
    }

    function send(command, argsObj, validator) {
        var reqId = Backend.invoke(command, JSON.stringify(argsObj || {}));
        pending[reqId] = { command: command, validator: validator };
    }

    function finishIfDone() {
        if (finalized)
            return;
        if (Object.keys(pending).length > 0)
            return;
        if (!receivedEvents["settings-changed"] || !receivedEvents["island-state-changed"] || !receivedEvents["visual-changed"])
            return;
        finalized = true;
        var summary = "passed=" + passedChecks + " failed=" + failedChecks
            + " events=" + Object.keys(receivedEvents).sort().join(",");
        console.log("P3_QML_SUMMARY:", summary);
        Backend.finish_test(failedChecks === 0, summary);
    }

    Connections {
        target: Backend

        function onResult(requestId, ok, payloadJson) {
            var entry = testRoot.pending[requestId];
            if (!entry) {
                testRoot.fail("unexpected requestId=" + requestId);
                return;
            }
            delete testRoot.pending[requestId];
            var parsed = null;
            try {
                parsed = JSON.parse(payloadJson);
            } catch (e) {
                testRoot.fail(entry.command + ": invalid JSON payload: " + e);
                testRoot.finishIfDone();
                return;
            }
            try {
                entry.validator(ok, parsed);
            } catch (e) {
                testRoot.fail(entry.command + ": validator threw: " + e);
            }
            testRoot.finishIfDone();
        }

        function onEvent(name, payloadJson) {
            try {
                const parsed = JSON.parse(payloadJson);
                testRoot.receivedEvents[name] = parsed;
                console.log("P3_QML_EVENT:", name);
            } catch (e) {
                testRoot.fail("event " + name + " invalid JSON: " + e);
            }
            testRoot.finishIfDone();
        }
    }

    Timer {
        interval: 8000
        running: true
        repeat: false
        onTriggered: {
            if (!testRoot.finalized) {
                testRoot.finalized = true;
                const msg = "timeout pending=" + JSON.stringify(Object.keys(testRoot.pending))
                    + " events=" + Object.keys(testRoot.receivedEvents).join(",");
                testRoot.fail(msg);
                Backend.finish_test(false, msg);
            }
        }
    }

    Component.onCompleted: {
        const ver = String(Backend.core_version());
        if (!ver || ver.length === 0)
            fail("Backend.core_version empty");
        else
            pass("core_version=" + ver);

        send("island_bootstrap", {}, function(ok, data) {
            if (!ok || !data.settings || !data.state || !data.palette)
                fail("island_bootstrap failed: " + JSON.stringify(data));
            else
                pass("island_bootstrap");
        });

        send("settings_defaults", {}, function(ok, data) {
            if (!ok || typeof data.hoverDelay !== "number")
                fail("settings_defaults failed");
            else
                pass("settings_defaults");
        });

        send("settings_get", {}, function(ok, data) {
            if (!ok || typeof data.hoverDelay !== "number")
                fail("settings_get failed");
            else
                pass("settings_get");
        });

        send("settings_patch", { patch: { hoverDelay: 345 } }, function(ok, data) {
            if (!ok || data.hoverDelay !== 345)
                fail("settings_patch valid failed: " + JSON.stringify(data));
            else
                pass("settings_patch_valid");
        });

        send("settings_patch", { patch: { customAccent: "invalid-color" } }, function(ok, data) {
            if (ok || data.code !== "invalid")
                fail("settings_patch invalid should fail with invalid: " + JSON.stringify(data));
            else
                pass("settings_patch_invalid_rejected");
        });

        send("island_dispatch", { intent: { type: "pin" } }, function(ok, data) {
            if (!ok || data.mode !== "large")
                fail("island_dispatch pin failed: " + JSON.stringify(data));
            else
                pass("island_dispatch_pin");
        });

        send("launcher_get", {}, function(ok, data) {
            if (!ok || !Array.isArray(data.items))
                fail("launcher_get failed");
            else
                pass("launcher_get");
        });

        send("layout_get", {}, function(ok, data) {
            if (!ok || !data.layout)
                fail("layout_get failed");
            else
                pass("layout_get");
        });

        send("visual_get", {}, function(ok, data) {
            if (!ok || !data.palette)
                fail("visual_get failed");
            else
                pass("visual_get");
        });

        send("appearance_set", { appearance: "ocean" }, function(ok, data) {
            if (!ok || data.appearance !== "ocean")
                fail("appearance_set failed: " + JSON.stringify(data));
            else
                pass("appearance_set");
        });

        send("palette_get", {}, function(ok, data) {
            if (!ok || !data.accent)
                fail("palette_get failed");
            else
                pass("palette_get");
        });

        send("font_families", {}, function(ok, data) {
            if (!ok || !Array.isArray(data))
                fail("font_families failed");
            else
                pass("font_families");
        });

        send("desktop_apps_list", {}, function(ok, data) {
            if (!ok || !Array.isArray(data))
                fail("desktop_apps_list failed");
            else
                pass("desktop_apps_list");
        });

        send("system_stats", {}, function(ok, data) {
            if (!ok || typeof data !== "object")
                fail("system_stats failed");
            else
                pass("system_stats");
        });

        send("agent_live_raw", { req: { sessionId: null, logCursor: null, history: false } }, function(ok, data) {
            if (!ok || typeof data.islandPid !== "number")
                fail("agent_live_raw failed");
            else
                pass("agent_live_raw");
        });

        send("claude_code_raw", { req: { cursors: [], budgetBytes: null } }, function(ok, data) {
            if (!ok || typeof data.now !== "number")
                fail("claude_code_raw failed: " + JSON.stringify(data));
            else
                pass("claude_code_raw");
        });

        send("approval_get", {}, function(ok, data) {
            if (!ok || typeof data.rev !== "number")
                fail("approval_get failed");
            else
                pass("approval_get");
        });

        send("notifications_list", {}, function(ok, data) {
            if (!ok || !Array.isArray(data))
                fail("notifications_list failed");
            else
                pass("notifications_list");
        });

        send("notification_sounds", {}, function(ok, data) {
            if (!ok || !Array.isArray(data))
                fail("notification_sounds failed");
            else
                pass("notification_sounds");
        });

        send("clipboard_list", { query: null, limit: 10 }, function(ok, data) {
            if (!ok || !Array.isArray(data))
                fail("clipboard_list failed");
            else
                pass("clipboard_list");
        });

        send("transfers_get", {}, function(ok, data) {
            if (!ok || !Array.isArray(data.items))
                fail("transfers_get failed");
            else
                pass("transfers_get");
        });

        send("shelf_get", {}, function(ok, data) {
            if (!ok || !Array.isArray(data.items))
                fail("shelf_get failed");
            else
                pass("shelf_get");
        });

        send("autoclicker_get", {}, function(ok, data) {
            if (!ok || typeof data.rev !== "number")
                fail("autoclicker_get failed");
            else
                pass("autoclicker_get");
        });

        send("terminal_ack", { seq: 0 }, function(ok, data) {
            if (!ok)
                fail("terminal_ack failed: " + JSON.stringify(data));
            else
                pass("terminal_ack");
        });

        send("ai_usage", {}, function(ok, data) {
            if (!ok && (!data || !data.code))
                fail("ai_usage malformed response");
            else
                pass("ai_usage_routed");
        });

        send("voice_command", { op: "status" }, function(ok, data) {
            if (!ok && (!data || !data.code))
                fail("voice_command malformed response");
            else
                pass("voice_command_routed");
        });

        send("timer_get", {}, function(ok, data) {
            if (!ok && (!data || !data.code))
                fail("timer_get malformed response");
            else
                pass("timer_get_routed");
        });

        send("brightness_get", {}, function(ok, data) {
            if (!ok && (!data || !data.code))
                fail("brightness_get malformed response");
            else
                pass("brightness_get_routed");
        });

        send("mixer_get", {}, function(ok, data) {
            if (!ok && (!data || !data.code))
                fail("mixer_get malformed response");
            else
                pass("mixer_get_routed");
        });

        send("toggles_get", {}, function(ok, data) {
            if (!ok && (!data || !data.code))
                fail("toggles_get malformed response");
            else
                pass("toggles_get_routed");
        });

        send("updates_get", {}, function(ok, data) {
            if (!ok && (!data || !data.code))
                fail("updates_get malformed response");
            else
                pass("updates_get_routed");
        });

        send("tiles_get", {}, function(ok, data) {
            if (!ok && (!data || !data.code))
                fail("tiles_get malformed response");
            else
                pass("tiles_get_routed");
        });

        send("agents_get", {}, function(ok, data) {
            if (!ok && (!data || !data.code))
                fail("agents_get malformed response");
            else
                pass("agents_get_routed");
        });

        send("weather_refresh", {}, function(ok, data) {
            if (!ok || typeof data.available !== "boolean")
                fail("weather_refresh failed: " + JSON.stringify(data));
            else
                pass("weather_refresh");
        });

        send("media_set_visible", { visible: false }, function(ok, data) {
            if (!ok)
                fail("media_set_visible failed: " + JSON.stringify(data));
            else
                pass("media_set_visible");
        });

        send("no_such_command", {}, function(ok, data) {
            if (ok || !data || data.code !== "invalid")
                fail("unknown command should return invalid: " + JSON.stringify(data));
            else
                pass("unknown_command_rejected");
        });
    }
}
