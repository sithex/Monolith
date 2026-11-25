pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// `--test-mode p6-render`: injects fixture data into ViewData, walks the lane-B pages and grabs one PNG each
// (dark skin, then a light skin). Emits P6_* console lines for scripts/verify-p6.py.
Item {
    id: driver
    required property var viewData
    property var commandPalette: null
    readonly property bool active: Backend.test_mode === "p6-render"
    property int stage: -1
    readonly property string art: "data:image/png;base64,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"

    readonly property var steps: [
        { name: "closed" },
        { name: "approval", hover: "approval" },
        { name: "popup", hover: "popup" },
        { name: "launcher", view: "launcher" },
        { name: "launcher-edit", view: "launcher", edit: true },
        { name: "music", view: "music" },
        { name: "notifications", view: "notifications" },
        { name: "timer", view: "timer" },
        { name: "scratchpad", view: "scratchpad" },
        { name: "palette", view: "launcher", palette: true },
        { name: "music-light", view: "music", scheme: "catppuccin-latte" },
        { name: "notifications-light", view: "notifications" },
        { name: "launcher-light", view: "launcher" },
        { name: "palette-light", view: "launcher", palette: true },
        { name: "mixer", view: "mixer" },
        { name: "brightness", view: "brightness" },
        { name: "downloads", view: "downloads" },
        { name: "shelf", view: "shelf" },
        { name: "controls", view: "controls" },
        { name: "autoclicker", view: "autoclicker" },
        { name: "autoclicker-adv", view: "autoclicker", advanced: true },
        { name: "mixer-light", view: "mixer", scheme: "catppuccin-latte" },
        { name: "brightness-light", view: "brightness" },
        { name: "downloads-light", view: "downloads" },
        { name: "shelf-light", view: "shelf" },
        { name: "controls-light", view: "controls" },
        { name: "autoclicker-light", view: "autoclicker" },
        // Real compositor keys into the palette: the gate injects them with the probe's fake_input once it
        // sees P6_KEYS_READY, then each step waits for its expectation (or times out and fails the verify).
        { name: "keys-type", view: "music", palette: true, keys: "50;23;45;108;103;28", expect: { view: "mixer", open: false, query: "mix" } },
        { name: "keys-down", view: "launcher", palette: true, keys: "108;108", expect: { selected: 2, open: true } },
        { name: "keys-esc", view: "launcher", keep: true, keys: "1", expect: { open: false, view: "launcher" } }
    ]

    function apps() {
        const now = Date.now();
        const cfg = { intervalMs: 100, jitterPercent: 10, target: "mouse", button: "left", key: "", kind: "single", pressMs: 0,
            mode: "toggle", burstCount: 5, clickLimit: 0, timeLimitS: 0, startDelayS: 0, hotkey: "F8", stopHotkey: "F9" };
        viewData.applyEvent("mixer-changed", { rev: 1, available: true, detail: "", defaultSink: "alsa_out.speakers", apps: [], sinks: [
            { index: 1, name: "alsa_out.speakers", description: "Built-in Speakers", muted: false, volumePercent: 72, channels: 2, state: "running" },
            { index: 2, name: "alsa_out.hdmi", description: "HDMI / DisplayPort", muted: false, volumePercent: 35, channels: 2, state: "idle" }], streams: [
            { index: 11, sinkIndex: 1, appName: "Spotify", binary: "spotify", pid: 1, mediaName: null, iconName: null, muted: false, corked: false, volumePercent: 55 },
            { index: 12, sinkIndex: 1, appName: "Firefox", binary: "firefox", pid: 2, mediaName: null, iconName: null, muted: true, corked: false, volumePercent: 80 },
            { index: 13, sinkIndex: 1, appName: "Discord", binary: "discord", pid: 3, mediaName: null, iconName: null, muted: false, corked: false, volumePercent: 100 }] });
        viewData.applyEvent("brightness-changed", { rev: 1, available: true, detail: "", displays: [
            { name: "eDP-1", label: "Built-in display", isInternal: true, percent: 64, dragging: false },
            { name: "DP-2", label: "DELL U2723QE", isInternal: false, percent: 30, dragging: false }] });
        viewData.applyEvent("downloads-changed", { rev: 1, available: true, detail: "", items: [
            { name: "island-qml.tar.zst", sizeBytes: 48234496, mtimeMs: now - 120000, kind: "archive", state: "ready" },
            { name: "wallpaper-4k.png", sizeBytes: 9123456, mtimeMs: now - 3600000 * 3, kind: "image", state: "ready" },
            { name: "talk-recording.mp4.part", sizeBytes: 150123456, mtimeMs: now - 5000, kind: "video", state: "inProgress" },
            { name: "notes.pdf", sizeBytes: 523456, mtimeMs: now - 86400000 * 2, kind: "document", state: "ready" }] });
        viewData.applyEvent("transfers-changed", { rev: 1, available: true, detail: "", items: [
            { id: "/org/kde/job/1", app: "org.kde.dolphin", title: "Copying 12 files", percent: 42, processedBytes: 220000000, totalBytes: 520000000,
              processedFiles: 5, totalFiles: 12, speed: 31000000, suspended: false, destination: "/data/Backups" }] });
        viewData.applyEvent("shelf-changed", { rev: 1, enabled: true, maxItems: 24, items: [
            { id: "file:///data/a.txt", name: "design-notes.txt", path: "/data/design-notes.txt", uri: "file:///data/design-notes.txt", folder: false, present: true, addedMs: now },
            { id: "file:///data/Pictures", name: "Pictures", path: "/data/Pictures", uri: "file:///data/Pictures", folder: true, present: true, addedMs: now },
            { id: "file:///data/gone.png", name: "gone.png", path: "/data/gone.png", uri: "file:///data/gone.png", folder: false, present: false, addedMs: now }] });
        viewData.applyEvent("toggles-changed", { rev: 1, available: true, detail: "", powerAvailable: true, powerDetail: "", powerProfile: "balanced",
            powerChoices: ["power-saver", "balanced", "performance"], degraded: null, heldBy: [], micAvailable: true, micDetail: "", micMuted: false,
            dnd: true, powerRequest: null, micRequest: null });
        viewData.applyEvent("tiles-changed", { rev: 1, available: true, detail: "",
            keepAwake: { available: true, detail: "", on: true, remainingMs: 1500000 },
            output: { available: true, detail: "", current: "alsa_out.speakers", choices: [{ name: "alsa_out.speakers", description: "Built-in Speakers", muted: false }, { name: "alsa_out.hdmi", description: "HDMI / DisplayPort", muted: false }] },
            network: { available: true, detail: "", state: "Connected", connectivity: "Full", kind: "Wi-Fi", showWifi: true, wifiEnabled: true },
            tailscale: { available: true, detail: "", backend: "Running", selfName: "desktop", onlineCount: 2, peers: [
                { hostName: "laptop", online: true, os: "linux", lastSeen: null, firstIp: null }, { hostName: "phone", online: true, os: "android", lastSeen: null, firstIp: null },
                { hostName: "old-box", online: false, os: "linux", lastSeen: null, firstIp: null }] },
            voice: { available: true, detail: "", active: "necron4", choices: ["necron4", "friendly"] },
            pickerAvailable: true, pickerBusy: false, screenshotBusy: false, lastColour: null, actionError: null });
        viewData.applyEvent("autoclicker-changed", { rev: 1, available: true, detail: "", config: cfg, armed: true, running: false, starting: false,
            clicks: 1280, sessionMs: 64000, lifetimeClicks: 48210, lifetimeMs: 3600000, hotkeyState: "bound", hotkeyDetail: "", stopHotkeyState: "off", stopHotkeyDetail: "" });
    }

    function log(tag, obj) {
        console.log("P6_" + tag + " " + JSON.stringify(obj));
    }

    function fixtures() {
        const now = Date.now();
        viewData.applyEvent("launcher-changed", { rev: 1, editing: false, items: [
            "terminal", "monitor", "ai", "agents", "settings", "notifications", "clipboard", "music",
            "timer", "calendar", "scratchpad", "downloads", "mixer", "brightness", "updates"
        ].map(v => ({ id: v, enabled: true, locked: v === "terminal" || v === "settings", known: true, view: v })).concat([
            { id: "shelf", enabled: false, locked: false, known: true, view: "shelf" },
            { id: "controls", enabled: false, locked: false, known: true, view: "controls" }
        ]) });
        viewData.applyEvent("media-changed", { rev: 1, nowPlaying: {
            player: "Spotify", title: "Midnight City", artist: "M83", album: "Hurry Up, We're Dreaming",
            playing: true, positionMs: 61000, durationMs: 243000, artUrl: driver.art, canControl: true,
            busName: "org.mpris.MediaPlayer2.spotify", status: "playing", rate: 1.0, sampledAtMs: now
        } });
        const mk = (i, app, title, body, urgency) => ({ rev: i, id: "n" + i, source: "dbus", appName: app, title: title, body: body, iconPng: null,
            urgency: urgency, receivedAt: now - i * 90000, actions: i === 2 ? [{ key: "open", label: "Open" }] : [], canInvokeActions: true, progress: null });
        viewData.applyEvent("notification-snapshot", { rev: 1, items: [
            mk(1, "Firefox", "Download complete", "island-qml.tar.zst finished", "normal"),
            mk(2, "Mail", "Nick, your build is green", "All 412 tests passed on branch qml/p6", "normal"),
            mk(3, "Firefox", "Download complete", "island-qml.tar.zst finished", "normal"),
            mk(4, "Calendar", "Standup in 5 minutes", null, "critical")
        ] });
        viewData.applyEvent("timer-changed", { rev: 1, completedKind: null, available: true, detail: "", sampledAtMs: now,
            countdownStatus: "paused", remainingMs: 300000, pomodoroStatus: "idle", phase: "focus", phaseRemainingMs: 0, round: 1,
            stopwatchStatus: "idle", elapsedMs: 0, laps: [] });
        viewData.applyEvent("scratchpad-changed", { rev: 1, available: true, detail: "", dirty: false, notes: [
            { id: "a", title: "Ideas", body: "Port the launcher drag-reorder after P7.", createdMs: now, updatedMs: now, pinned: true },
            { id: "b", title: "Todo", body: "Check album scheme on light skins", createdMs: now, updatedMs: now - 1000, pinned: false }
        ] });
    }

    function hover(kind) {
        if (kind === "approval") {
            viewData.applyEvent("approval-changed", { rev: 1, waitingUnknown: false, prompt: { id: "p1", kind: "approval",
                text: "rm -rf ./target/debug/incremental", textTruncated: false, description: "Delete build cache",
                answerable: true, answered: false, note: null, more: 1, choices: [
                    { id: "once", label: "Once", style: "once" }, { id: "session", label: "Session", style: "session" },
                    { id: "always", label: "Always", style: "always" }, { id: "deny", label: "Deny", style: "deny" } ] } });
        } else {
            viewData.applyEvent("approval-changed", { rev: 2, waitingUnknown: false, prompt: null });
            viewData.popups = [{ notification: { rev: 9, id: "pp", source: "dbus", appName: "Mail", title: "New message from Sam",
                body: "Lunch tomorrow?", iconPng: null, urgency: "normal", receivedAt: Date.now(), actions: [{ key: "reply", label: "Reply" }],
                canInvokeActions: true, progress: null }, remainingMs: 4000, ttlMs: 5000, paused: false }];
        }
    }

    function snapshot(name) {
        const ok = Shell.grab_window_png("p6-" + name + ".png");
        log("GRAB", { name: name, ok: ok, mode: Shell.mode, view: Shell.view, w: Shell.panel_w, h: Shell.panel_h,
            accent: Theme.accent, scheme: Theme.scheme_id, paletteOpen: Shell.palette_open });
    }

    function run(step) {
        if (step.scheme)
            Theme.select_scheme(step.scheme);
        if (step.hover) {
            Shell.collapse();
            driver.hover(step.hover);
            Shell.set_pointer_inside(true);
            return;
        }
        viewData.popups = [];
        viewData.applyEvent("approval-changed", { rev: 3, waitingUnknown: false, prompt: null });
        if (Shell.mode !== "large")
            Shell.pin_island();
        if (step.view && Shell.view !== step.view)
            Shell.select_view(step.view);
        if (step.view === "notifications")
            reinject.restart();
        if (step.advanced !== undefined || ["mixer", "brightness", "downloads", "shelf", "controls", "autoclicker"].indexOf(step.view) >= 0) {
            driver.apps();
            viewData.autoclickerTab = step.advanced ? "advanced" : "basic";
        }
        if (step.keys) {
            // The palette is opened (or, for `keep`, already open) before the gate injects the keys.
            if (step.palette)
                Shell.report_palette_open(true);
            keyWait.begin(step);
            return;
        }
        if (step.edit)
            viewData.applyEvent("launcher-changed", { rev: 2, editing: true, items: viewData.launcher.items });
        else if (viewData.launcher.editing)
            viewData.applyEvent("launcher-changed", { rev: 3, editing: false, items: viewData.launcher.items });
        if (step.palette)
            Shell.report_palette_open(true);
    }

    function next() {
        stage += 1;
        if (stage >= steps.length) {
            log("DONE", { music: Theme.accent });
            Backend.finish_test(true, "p6-render complete");
            return;
        }
        const step = steps[stage];
        if (stage === 0) {
            driver.fixtures();
            snapshot("closed");
            settle.restart();
            return;
        }
        run(step);
        if (!step.keys)
            settle.restart();
    }

    // Key steps: wait for the palette field to have focus, tell the gate (P6_KEYS_READY), then poll the
    // expectation while the gate injects real keys through the compositor.
    Timer {
        id: keyWait
        property var step: null
        property int waited: 0
        property bool announced: false
        interval: 100
        repeat: true
        function begin(s) {
            step = s;
            waited = 0;
            announced = false;
            start();
        }
        function state() {
            const p = driver.commandPalette;
            return { view: Shell.view, open: p ? p.open : false, query: p ? p.query : "", selected: p ? p.selected : -1 };
        }
        function met() {
            const got = state();
            for (const k of Object.keys(step.expect)) {
                if (got[k] !== step.expect[k])
                    return false;
            }
            return true;
        }
        onTriggered: {
            waited += 1;
            if (!announced) {
                // Focus is ready when the palette is open and its field is focused (or, for `keep`, it is still open).
                if (driver.commandPalette && driver.commandPalette.open && driver.commandPalette.fieldFocused && waited >= 5) {
                    announced = true;
                    waited = 0;
                    driver.log("KEYS_READY", { name: step.name });
                } else if (waited > 80) {
                    stop();
                    driver.log("KEYS_RESULT", { name: step.name, ok: false, got: state(), why: "palette never got focus" });
                    settle.restart();
                }
                return;
            }
            if (met() || waited > 60) {
                stop();
                driver.log("KEYS_RESULT", { name: step.name, ok: met(), got: state() });
                settle.restart();
            }
        }
    }
    Timer {
        id: reinject
        interval: 500
        // The page's own notifications_list reply (empty in the harness) lands first; put the fixture back after it.
        onTriggered: driver.fixtures()
    }
    Timer {
        id: settle
        interval: 1300
        onTriggered: {
            if (driver.stage >= 0 && driver.stage < driver.steps.length && driver.stage > 0) {
                const step = driver.steps[driver.stage];
                driver.snapshot(step.name);
                if (step.palette && !step.keys)
                    Shell.report_palette_open(false);
            }
            Qt.callLater(driver.next);
        }
    }

    Component.onCompleted: {
        if (driver.active)
            startTimer.start();
    }
    Timer {
        id: startTimer
        interval: 600
        onTriggered: driver.next()
    }
}
