pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// `--test-mode p6-render`: injects fixture data into ViewData, walks the lane-B pages and grabs one PNG each
// (dark skin, then a light skin). Emits P6_* console lines for scripts/verify-p6.py.
Item {
    id: driver
    required property var viewData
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
        { name: "palette-light", view: "launcher", palette: true }
    ]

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
        settle.restart();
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
                if (step.palette)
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
