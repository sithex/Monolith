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

        function mkStats(extra) {
            const comp = Qt.createComponent("../../views/P8AiStats.qml");
            compare(comp.status, Component.Ready, comp.errorString());
            return createTemporaryObject(comp, host, Object.assign({
                width: 700, height: 800, active: true, usage: true, fixture: Fx.ai(Date.now()),
            }, extra || {}));
        }

        function test_top_bar_filters_apply_without_ipc() {
            const stats = mkStats();
            const range = findChild(stats, "aiRange");
            verify(range);
            compare(range.value, "7d");
            const hero = findChild(stats, "aiHero");
            verify(hero.visible);
            const total7 = hero.total.cost;
            range.picked("30d");
            compare(stats.range, "30d");
            verify(hero.total.cost > total7, "30d covers more than 7d");
            findChild(stats, "aiProviderFilter").selected("codex");
            compare(stats.providerFilter, "codex");
            compare(hero.model.providers.length, 1);
            compare(hero.model.providers[0].key, "codex");
            compare(findChild(stats, "aiHeroTotal").text, "included", "included-only usage is never $0");
            findChild(stats, "aiEnvFilter").selected("cli");
            compare(stats.envFilter, "cli");
            verify(hero.model.empty, "cli has no codex rows");
        }

        function test_view_switch_and_breakdown_tabs() {
            const stats = mkStats();
            const metric = findChild(stats, "aiMetric");
            const limits = findChild(stats, "aiLimits");
            verify(!limits.visible);
            metric.picked("limits");
            verify(limits.visible);
            verify(!findChild(stats, "aiHero").visible);
            verify(!findChild(stats, "aiBreakdown").visible);
            compare(findChild(stats, "aiLimitWindow", 0) !== null, true);
            metric.picked("tokens");
            verify(findChild(stats, "aiHero").visible);
            const tabs = findChild(stats, "aiBreakdownTabs");
            ["day", "sessions", "activity", "model"].forEach(t => { tabs.picked(t); compare(findChild(stats, "aiBreakdown").tab, t); });
            tabs.picked("activity");
            compare(findChild(stats, "aiHeatmap").days.length, 90);
        }

        function test_live_tab_keeps_only_the_switcher() {
            const stats = mkStats({ usage: false });
            verify(!findChild(stats, "aiRange").visible);
            verify(!findChild(stats, "aiEnvFilter").visible);
            verify(!findChild(stats, "aiHero").visible);
            verify(findChild(stats, "agentLiveCards").visible);
        }

        function test_limit_pace_marker_tracks_elapsed_fraction() {
            const now = Date.now();
            const fx = Fx.ai(now);
            const stats = mkStats({ fixture: fx, now });
            findChild(stats, "aiMetric").picked("limits");
            const g = stats.limitGroups.find(x => x.id === "anthropic");
            const session = g.windows.find(w => w.label === "Session");
            verify(session.elapsed > 0.45 && session.elapsed < 0.55, "9.7ks left of 18ks is about 46% elapsed, got " + session.elapsed);
            compare(Math.round(session.leftPct), 57);
        }
    }
}
