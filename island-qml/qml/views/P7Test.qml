pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0
import "./settings"

Item {
    id: root
    visible: false

    property string mode: String(Backend.test_mode || "")
    property var checks: ({})
    property var steps: []
    property int stepIdx: 0

    SettingsIpc { id: ipc }

    function record(key, ok, detail) {
        checks[key] = { ok: Boolean(ok), detail: String(detail || "") };
        console.info("P7_CHECK", key, ok, detail);
    }

    function nextStep() {
        if (stepIdx >= steps.length) {
            let allOk = true;
            let fails = [];
            let keys = Object.keys(checks);
            for (let i = 0; i < keys.length; ++i) {
                if (!checks[keys[i]].ok) {
                    allOk = false;
                    fails.push(keys[i] + ": " + checks[keys[i]].detail);
                }
            }
            let summary = allOk
                ? ("p7_ok checks=" + keys.length)
                : ("p7_fail " + fails.join("; "));
            Backend.finish_test(allOk, summary);
            return;
        }
        let fn = steps[stepIdx];
        stepIdx += 1;
        fn();
    }

    Component.onCompleted: {
        if (mode.indexOf("p7-") !== 0) return;
        startTimer.start();
    }

    Timer {
        id: startTimer
        interval: 250
        repeat: false
        onTriggered: {
            root.steps = [
                function() {
                    // Open large mode and switch to Settings
                    Shell.pin_island();
                    ipc.invoke("island_dispatch", { intent: { type: "selectView", view: "settings" } }, function(ok, _d) {
                        root.record("open_settings", ok, ok ? "dispatched settings" : "dispatch failed");
                        delayTimer.schedule(450);
                    });
                },
                function() {
                    Shell.select_view("settings");
                    Theme.select_scheme("green");
                    delayTimer.schedule(450);
                },
                function() {
                    ipc.invoke("settings_get", {}, function(ok, data) {
                        let hasKeys = ok && data && typeof data.stealth === "boolean" && typeof data.notchWidth === "number";
                        root.record("settings_get", hasKeys, hasKeys ? "loaded settings" : "missing keys");
                        nextTimer.start();
                    });
                },
                function() {
                    // Verify patch & persist roundtrip
                    ipc.invoke("settings_patch", { patch: { toastTtlMs: 5500, gameModeAuto: true, gameModeDnd: false } }, function(ok, saved) {
                        let match = ok && saved && Number(saved.toastTtlMs) === 5500 && saved.gameModeAuto === true;
                        root.record("settings_patch", match, match ? "toastTtlMs=5500 persisted" : "patch mismatch");
                        ipc.invoke("settings_patch", { patch: { toastTtlMs: 4500, gameModeAuto: false, gameModeDnd: true } }, function(_o, _s) {
                            nextTimer.start();
                        });
                    });
                },
                function() {
                    // Screenshot 1: Settings Dark (Obsidian)
                    Shell.grab_window_png("p7-settings-dark.png");
                    console.info("P7_STATE settings-dark", JSON.stringify({ scheme: Theme.scheme_id, isLight: Theme.is_light, view: Shell.view }));
                    // Verify defaults & custom seeds
                    ipc.invoke("settings_defaults", {}, function(okD, defs) {
                        let okDefs = okD && defs && Number(defs.notchWidth) > 0;
                        root.record("settings_defaults", okDefs, okDefs ? ("notchWidth=" + defs.notchWidth) : "defaults missing");
                        nextTimer.start();
                    });
                },
                function() {
                    // Layout add/remove using first emptySlot from layout_geometry + layout_get verification
                    ipc.invoke("layout_geometry", {
                        query: { island: { x: 120, y: 40, width: 520, height: 480 }, viewportWidth: 1280, viewportHeight: 800, includeEmpty: true }
                    }, function(okG, geo) {
                        let validG = okG && geo && Array.isArray(geo.emptySlots) && geo.emptySlots.length > 0;
                        root.record("layout_geometry", validG, validG ? ("emptySlots=" + geo.emptySlots.length) : "geometry missing");
                        if (!validG) {
                            root.record("layout_ops", false, "no emptySlots");
                            nextTimer.start();
                            return;
                        }
                        let slot0 = geo.emptySlots[0];
                        let bid = "p7-btn-" + Date.now();
                        ipc.invoke("layout_command", {
                            op: { type: "add", button: { id: bid, side: slot0.side, slot: slot0.slot, action: { type: "openApp", view: "calendar" }, label: null } }
                        }, function(okA, layA) {
                            let layModel = (layA && layA.layout) ? layA.layout : layA;
                            let added = okA && layModel && Array.isArray(layModel.buttons) && layModel.buttons.some(function(b) { return b.id === bid; });
                            ipc.invoke("layout_command", { op: { type: "remove", id: bid } }, function(okR, _layR) {
                                root.record("layout_ops", added && okR, (added && okR) ? "add+remove ok" : ("add=" + okA + " lay=" + JSON.stringify(layA)));
                                nextTimer.start();
                            });
                        });
                    });
                },
                function() {
                    // Switch to Calendar and capture dark shot + CRUD roundtrip
                    Shell.select_view("calendar");
                    delayTimer.schedule(450);
                },
                function() {
                    Shell.grab_window_png("p7-calendar-dark.png");
                    let uid = "p7-ev-" + Date.now();
                    let ics = "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Monolith//P7Test//EN\r\nBEGIN:VEVENT\r\nUID:" + uid + "\r\nDTSTART:20260415T090000Z\r\nDTEND:20260415T100000Z\r\nSUMMARY:P7 Verify Event\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n";
                    ipc.invoke("calendar_command", { op: { type: "create", ics: ics } }, function(okC, _dc) {
                        if (!okC) {
                            root.record("calendar_crud", false, "create failed");
                            nextTimer.start();
                            return;
                        }
                        ipc.invoke("calendar_get", { query: { startS: 1775000000, endS: 1778000000, localOffsetS: 0 } }, function(okQ, cal) {
                            let found = okQ && cal && Array.isArray(cal.agenda) && cal.agenda.some(function(e) { return e.uid === uid; });
                            ipc.invoke("calendar_command", { op: { type: "delete", source: "local", uid: uid } }, function(okD, _dd) {
                                root.record("calendar_crud", found && okD, (found && okD) ? "create+query+delete ok" : ("found=" + found + " del=" + okD));
                                nextTimer.start();
                            });
                        });
                    });
                },
                function() {
                    // Switch to QuickInfo + Light theme (Catppuccin Latte)
                    Shell.select_view("quickInfo");
                    Theme.select_scheme("catppuccin-latte");
                    delayTimer.schedule(450);
                },
                function() {
                    Shell.grab_window_png("p7-quickinfo-light.png");
                    console.info("P7_STATE quickinfo-light", JSON.stringify({ scheme: Theme.scheme_id, isLight: Theme.is_light, view: Shell.view }));
                    ipc.invoke("weather_refresh", {}, function(okW, wdata) {
                        // weather_refresh may return ok or service error if no location; check shape cleanly
                        root.record("quickinfo_view", Shell.view === "quickInfo" && (okW || typeof wdata === "string"), "view=" + Shell.view);
                        nextTimer.start();
                    });
                },
                function() {
                    // Capture Settings in Light theme (Catppuccin Latte)
                    Shell.select_view("settings");
                    delayTimer.schedule(450);
                },
                function() {
                    Shell.grab_window_png("p7-settings-light.png");
                    console.info("P7_STATE settings-light", JSON.stringify({ scheme: Theme.scheme_id, isLight: Theme.is_light, view: Shell.view }));
                    nextTimer.start();
                },
                function() {
                    // Switch back to Dark Obsidian and test Terminal + VoiceControls
                    Theme.select_scheme("green");
                    Shell.select_view("terminal");
                    delayTimer.schedule(500);
                },
                function() {
                    Shell.grab_window_png("p7-terminal-voice-dark.png");
                    ipc.invoke("voice_panel", { op: { type: "refresh" } }, function(okV, vp) {
                        let voiceOk = okV && vp && vp.voicesAvailable === true && vp.muteAvailable === true && Array.isArray(vp.choices) && vp.choices.length >= 2;
                        if (!voiceOk) {
                            root.record("voice_controls", false, okV ? JSON.stringify(vp) : String(vp));
                            nextTimer.start();
                            return;
                        }
                        ipc.invoke("voice_panel", { op: { type: "toggleMute" } }, function(okM, vpM) {
                            let toggled = okM && vpM && vpM.muted !== vp.muted;
                            root.record("voice_controls", toggled, toggled ? ("voices=" + vp.choices.length + " toggledMute=" + vpM.muted) : "toggleMute failed");
                            nextTimer.start();
                        });
                    });
                }
            ];
            root.nextStep();
        }
    }

    Timer {
        id: delayTimer
        repeat: false
        function schedule(ms) { interval = ms; restart(); }
        onTriggered: root.nextStep()
    }

    Timer {
        id: nextTimer
        interval: 60
        repeat: false
        onTriggered: root.nextStep()
    }
}
