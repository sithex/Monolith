pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"
import "../../views/P8Fixtures.js" as Fx
import "../../views/P8AgentLiveModel.js" as Live

Item {
    id: host
    width: 700
    height: 900

    function findText(item, pred) {
        if (!item) return null;
        if (typeof item.text === "string" && pred(item.text)) return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const m = findText(kids[i], pred);
            if (m) return m;
        }
        return null;
    }

    TestCase {
        name: "AiStatsCoarseClock"
        when: windowShown

        function test_retained_plan_alert_expires_independently_of_claude_code() {
            const now = Date.now();
            const { plans } = Live.readPlans([{
                provider: "anthropic", fetchedAt: now - 60_000,
                details: [], windows: [{ label: "Session", pct: 100, resetAt: now + 1000 }],
            }, {
                provider: "openai-codex", fetchedAt: now - 60_000,
                details: [], windows: [{ label: "Session", pct: 0, resetAt: now + 1000 }],
            }], null);
            const snapshot = Live.formatSnapshot({
                writtenAt: now,
                sessions: { main: { model: "gpt-6.2-sol", steps: [], subagents: [], toolsByName: [] } },
            });
            const view = Live.buildView({ sessionId: "main", plans, snapshot, blocks: [] }, {
                now, page: "live", pluginStaleSec: 120, cacheTtlSec: 300, contextMaxDefault: 1000000,
            });
            const comp = Qt.createComponent("../../views/P8AgentLive.qml");
            compare(comp.status, Component.Ready, comp.errorString());
            const live = createTemporaryObject(comp, host, {
                width: 700, active: false, historyPage: false, now,
                fixture: { view }, claudeFixture: { live: { sessions: [], idleHideMin: 30 } },
            });
            verify(host.findText(live, t => t === "gpt-6.2-sol"));
            verify(host.findText(live, t => t.startsWith("No live Claude Code session")));
            verify(host.findText(live, t => t.startsWith("Claude plan · Session: 100 %")));
            compare(live.alerts.length, 1);
            live.now = now + 1000;
            compare(live.alerts.length, 0);
        }

        function test_overview_themed_period_picker_preserves_filter_and_keyboard() {
            const comp = Qt.createComponent("../../views/P8AiStats.qml");
            compare(comp.status, Component.Ready, comp.errorString());
            const stats = createTemporaryObject(comp, host, {
                width: 700, height: 800, active: true, usage: true,
                fixture: Fx.ai(Date.now()),
            });
            const period = findChild(stats, "aiOverviewPeriod");
            verify(period);
            compare(period.currentOption.label, "Today");
            verify(period.activeFocusOnTab);
            period.forceActiveFocus();
            keyClick(Qt.Key_Space);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Return);
            compare(stats.periodIndex, 1);
            compare(period.currentOption.label, "7 days");
            const selected = stats.dashboard;

            mouseClick(period);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Escape);
            compare(stats.periodIndex, 1);
            compare(stats.dashboard, selected);

            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Return);
            compare(stats.periodIndex, 2);
            compare(period.currentOption.label, "30 days");
            verify(stats.dashboard !== selected);
        }

        function test_dashboard_not_recomputed_on_1s_ticks_while_clocks_update() {
            const t0 = Date.now();
            const comp = Qt.createComponent("../../views/P8AiStats.qml");
            compare(comp.status, Component.Ready, comp.errorString());
            const stats = createTemporaryObject(comp, host, {
                width: 700,
                height: 800,
                active: true,
                usage: true,
                now: t0,
            });
            verify(stats !== null);
            stats.fixture = Fx.ai(t0);
            verify(stats.dashboard !== null);

            let rebuilds = 0;
            stats.dashboardChanged.connect(function() { rebuilds++; });
            const initialDashboard = stats.dashboard;

            // Real 1 s Timer tick must not recompute stats.dashboard.
            wait(1150);
            verify(stats.now > t0, "1 s timer ticked");
            compare(rebuilds, 0, "1 s timer tick must not rebuild dashboard");
            verify(stats.dashboard === initialDashboard, "dashboard object identity preserved");

            // Pause timer for deterministic clock assertions.
            stats.active = false;
            const baseNow = t0;
            stats.now = baseNow;
            stats.dashboardNow = baseNow;
            rebuilds = 0;
            const snapDash = stats.dashboard;

            // 1 s / sub-minute ticks leave dashboard untouched.
            stats.now = baseNow + 1000;
            compare(rebuilds, 0);
            verify(stats.dashboard === snapDash);

            // Live running session clock (starts at t0-1480s = 24m40s -> 0:25 after +20s) updates!
            const beforeClock = host.findText(stats, t => /^0:2[45]$/.test(t));
            verify(beforeClock !== null, "live running session clock rendered");
            const prevClockText = beforeClock.text;

            stats.now = baseNow + 30000;
            compare(rebuilds, 0, "30 s tick must not rebuild dashboard");
            verify(beforeClock.text !== prevClockText, "live elapsed clock updated from " + prevClockText + " to " + beforeClock.text);

            // Reset countdown text ('⟳ ...') also reflects stats.now on sub-minute boundary.
            const resetItem = host.findText(stats, t => t.indexOf("⟳ ") === 0);
            verify(resetItem !== null, "reset countdown rendered");
            const prevReset = resetItem.text;
            stats.now = baseNow + 59000;
            compare(rebuilds, 0, "59 s tick must not rebuild dashboard");
            verify(resetItem.text !== prevReset, "reset countdown updated from " + prevReset + " to " + resetItem.text);

            // At 60 s, coarse dashboardNow advances and dashboard recomputes once.
            stats.now = baseNow + 60000;
            compare(rebuilds, 1, "60 s boundary recomputes dashboard once");
            verify(stats.dashboard !== snapDash);

            // Period change recomputes dashboard.
            stats.periodIndex = 1;
            compare(rebuilds, 2, "period change recomputes dashboard");

            // Data change recomputes dashboard.
            stats.fixture = Fx.ai(baseNow + 65000);
            verify(rebuilds >= 3, "fixture/data change recomputes dashboard");
        }
    }
}
