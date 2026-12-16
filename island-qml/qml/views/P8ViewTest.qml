import QtQuick
import com.monolith.island 1.0
import "P8Metrics.js" as Metrics
import "P8Fixtures.js" as Fixtures

// Runs only in the private Wayland harness. Never sends a signal or installs packages.
Item {
    id: driver
    required property Item surface
    required property var noticeController
    property int phase: 0
    property int frames: 0
    property var monitor: null
    property var processes: null
    property var updates: null
    property var ai: null
    property var live: null
    property var history: null
    property var notices: null
    property bool done: false
    readonly property string darkScheme: 'catppuccin-mocha'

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
    function resolveViews() {
        monitor = child(surface, "monitorView");
        processes = child(surface, "processesView");
        updates = child(surface, "updatesView");
        ai = child(surface, 'aiStatsView');
        live = child(surface, 'agentLiveCards');
        history = child(surface, 'agentHistoryCards');
    }
    Component.onCompleted: {
        notices = noticeController;
        if (!notices) { fail("notices missing from shell"); return; }
        resolveViews();
        Shell.select_view("monitor");
    }
    Timer { interval: 30000; running: !driver.done; onTriggered: driver.fail("timed out at phase " + driver.phase) }
    FrameAnimation {
        running: !driver.done
        onTriggered: driver.advance()
    }
    function advance() {
        resolveViews();
        if (Shell.animating) return;
        if (phase < 15 && Shell.mode !== "large") return;
        switch (phase) {
        case 0:
            if (!monitor || !processes || !monitor.hasSample) return;
            if (frames === 0 && (!verifyGroups() || !monitor.samplingRates)) { if (!done) fail('first rate sample must be pending'); return; }
            if (Shell.view === "monitor") grab("monitor-dark", 1);
            if (phase === 1) monitor.processes = true;
            break;
        case 1:
            if (processes && processes.rows.length && processes.active) grab("processes-dark", 2);
            if (phase === 2) Shell.select_view("updates");
            break;
        case 2:
            if (Shell.view !== "updates" || !updates || !updates.visible) return;
            if ((monitor && monitor.active) || (processes && processes.active)) { fail("hidden Monitor still active"); return; }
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
            if (Shell.view !== "monitor" || !monitor || !monitor.visible) return;
            if (updates && updates.active) { fail("hidden Updates still active"); return; }
            if (processes && processes.rows.length && processes.active) grab("processes-light", 6);
            if (phase === 6) monitor.processes = false;
            break;
        case 6:
            if (!monitor || !monitor.hasSample) return;
            grab("monitor-light", 7);
            if (phase === 7) {
                console.log("P8_OK Monitor overview and Processes sampled through Backend");
                Theme.select_scheme(darkScheme);
                Shell.select_view("ai");
            }
            break;
        case 7:
            if (Shell.view !== "ai" || Theme.scheme_id !== darkScheme || !ai) return;
            if (!ai.fixture) { ai.fixture = Fixtures.ai(Date.now()); return; }
            if (!live || !history) return;
            if (!live.visible || history.visible || ai.usagePolling || !live.hasSession) { fail('AI Live tab or fixture'); return; }
            grab('agent-live-dark', 8);
            if (phase === 8) ai.scrollToEnd();
            break;
        case 8:
            grab('claude-dark', 9);
            if (phase === 9) Theme.select_scheme('catppuccin-latte');
            break;
        case 9:
            if (Theme.scheme_id !== 'catppuccin-latte') return;
            grab('claude-light', 10);
            if (phase === 10) ai.scrollToStart();
            break;
        case 10:
            grab('agent-live-light', 11);
            if (phase === 11) ai.usage = true;
            break;
        case 11:
            if (history.visible || history.active || live.active || !ai.model || ai.model.total.cost === null || ai.metric !== 'cost') { fail('AI usage model, breakdown or polling visibility'); return; }
            grab('ai-overview-light', 12);
            if (phase === 12) Theme.select_scheme(darkScheme);
            break;
        case 12:
            if (Theme.scheme_id !== darkScheme) return;
            grab('ai-overview-dark', 13);
            if (phase === 13) { ai.range = '30d'; child(ai, 'aiBreakdownTabs').picked('sessions'); }
            break;
        case 13:
            if (ai.range !== '30d' || child(ai, 'aiBreakdown').tab !== 'sessions' || ai.model.sessions.length === 0) { fail('AI sessions tab or range selection'); return; }
            grab('ai-sessions-dark', 14);
            if (phase === 14) Theme.select_scheme('catppuccin-latte');
            break;
        case 14:
            if (Theme.scheme_id !== 'catppuccin-latte') return;
            grab('ai-sessions-light', 15);
            if (phase === 15) {
                console.log('P8_OK AI Live, Claude, Usage projection, period switching and hidden-tab gate');
                notices.fail({message:'Fixture: Could not read the local snapshot'});
            }
            break;
        case 15:
            if (!notices.errorText.includes('Could not read')) { fail('error text'); return; }
            grab('error-light', 16);
            if (phase === 16) Theme.select_scheme(darkScheme);
            break;
        case 16:
            if (Theme.scheme_id !== darkScheme) return;
            grab('error-dark', 17);
            if (phase === 17) {
                notices.clearError();
                Shell.collapse();
            }
            break;
        case 17:
            if (Shell.mode !== 'still') return;
            if ((live && live.active) || (history && history.active) || notices.errorText) { fail('close did not stop polling or clear error'); return; }
            notices.dispatch({type:'pointerEnter'});
            phase = 18;
            break;
        case 18:
            if (Shell.mode !== 'hover' || notices.islandState?.mode !== 'hover') return;
            if (notices.target !== 'terminal') { fail('terminal preview target'); return; }
            grab('preview-dark', 19);
            if (phase === 19) Theme.select_scheme('catppuccin-latte');
            break;
        case 19:
            if (Theme.scheme_id !== 'catppuccin-latte') return;
            grab('preview-light', 20);
            if (phase === 20) notices.dismissPreview();
            break;
        case 20:
            if (Shell.mode === 'hover' || notices.inflight) return;
            if (notices.errorText || notices.islandState?.mode === 'hover') { fail('revisioned preview dismissal'); return; }
            console.log('P8_OK terminal hover preview, revisioned dismissal and error dismissal');
            done = true;
            Backend.finish_test(true, 'P8 view projections and private rendering');
            break;
        }
    }
}
