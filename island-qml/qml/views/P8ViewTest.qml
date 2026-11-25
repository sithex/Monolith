import QtQuick
import com.monolith.island 1.0
import "P8Metrics.js" as Metrics

// Runs only in the private Wayland harness. Never sends a signal or installs packages.
Item {
    id: driver
    required property Item surface
    property int phase: 0
    property int frames: 0
    property var monitor: null
    property var processes: null
    property var updates: null
    property bool done: false
    property var darkScheme: Theme.scheme_id

    function child(item, name) {
        if (item.objectName === name) return item;
        for (const c of item.children) {
            const found = child(c, name);
            if (found) return found;
        }
        return null;
    }
    function fail(message) {
        done = true;
        Backend.finish_test(false, "P8: " + message);
    }
    function grab(file, next) {
        if (++frames < 3) return;
        frames = 0;
        if (!Shell.grab_window_png("p8-" + file + ".png")) { fail("screenshot " + file); return; }
        console.log("P8_CAPTURE " + file + " " + Theme.scheme_id);
        phase = next;
    }
    function verifyGroups() {
        const demo = [
            {pid: 21, ppid: 1, startTicks: 4, name: "fixture", command: "fixture", own: true, memoryBytes: 100, cpu: 2},
            {pid: 22, ppid: 21, startTicks: 5, name: "fixture", command: "fixture worker", own: true, memoryBytes: 50, cpu: 3},
            {pid: 23, ppid: 21, startTicks: 6, name: "helper", command: "helper", own: false, memoryBytes: 50, cpu: null}
        ];
        const grouped = Metrics.groups(demo, "", true, "cpu");
        const filtered = Metrics.groups(demo, "WORKER", false, "name");
        if (grouped.length !== 2 || grouped[0].key !== "21:4" || grouped[0].members.length !== 2 || grouped[0].cpu !== 5
            || grouped[1].own || filtered.length !== 1 || filtered[0].key !== "22:5") {
            fail("process grouping, CPU aggregation, ownership, or filtering"); return false;
        }
        console.log("P8_OK process grouping, CPU aggregation, ownership and filtering");
        return true;
    }
    Component.onCompleted: {
        monitor = child(surface, "monitorView");
        processes = child(surface, "processesView");
        updates = child(surface, "updatesView");
        if (!monitor || !processes || !updates) { fail("views missing from shell"); return; }
        Shell.select_view("monitor");
    }
    Timer { interval: 30000; running: !driver.done; onTriggered: driver.fail("timed out at phase " + driver.phase) }
    FrameAnimation {
        running: !driver.done
        onTriggered: driver.advance()
    }
    function advance() {
        if (!monitor || !processes || !updates || Shell.mode !== "large" || Shell.animating) return;
        switch (phase) {
        case 0:
            if (!monitor.hasSample) return;
            if (frames === 0 && !verifyGroups()) return;
            if (Shell.view === "monitor") grab("monitor-dark", 1);
            if (phase === 1) monitor.processes = true;
            break;
        case 1:
            if (processes.rows.length && processes.active) grab("processes-dark", 2);
            if (phase === 2) Shell.select_view("updates");
            break;
        case 2:
            if (Shell.view !== "updates" || !updates.visible) return;
            if (monitor.active || processes.active) { fail("hidden Monitor still active"); return; }
            // Explicit package fixture, not a real package-manager transaction.
            updates.apply({rev: 100, backend: "pacman", available: true, error: null, stale: false,
                count: 2, repoCount: 1, aurCount: 1, ageSecs: 30, needsReboot: true, items: [
                    {name: "fixture-repo", oldVersion: "1.2.3", newVersion: "1.3.0", source: "repo", ignored: false, arch: null},
                    {name: "fixture-aur", oldVersion: "2.0.0", newVersion: "2.0.1", source: "aur", ignored: true, arch: null}
                ]});
            updates.apply({rev: 99, count: 0});
            if (updates.snapshot.count !== 2 || updates.rows.length !== 4 || updates.rows[1].badge !== "Minor" || updates.rows[3].badge !== "Ignored") {
                fail("package grouping, numeric version badge, or stale snapshot guard"); return;
            }
            console.log("P8_OK package grouping, version badges and stale guard");
            phase = 3;
            break;
        case 3:
            grab("updates-dark", 4);
            if (phase === 4) Theme.select_scheme("catppuccin-latte");
            break;
        case 4:
            if (Theme.scheme_id !== "catppuccin-latte") return;
            grab("updates-light", 5);
            if (phase === 5) Shell.select_view("monitor");
            break;
        case 5:
            if (Shell.view !== "monitor" || !monitor.visible) return;
            if (updates.active) { fail("hidden Updates still active"); return; }
            if (processes.rows.length && processes.active) grab("processes-light", 6);
            if (phase === 6) monitor.processes = false;
            break;
        case 6:
            if (!monitor.hasSample) return;
            grab("monitor-light", 7);
            if (phase === 7) {
                done = true;
                console.log("P8_OK Monitor overview and Processes sampled through Backend");
                Backend.finish_test(true, "P8 Monitor and Updates render checks");
            }
            break;
        }
    }
}
