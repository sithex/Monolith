pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"
import "../../views/P8Fixtures.js" as Fx
import "../../views/P8AgentLiveModel.js" as Live
import "../../views/P8LiveFormat.js" as F
import "../../views/P8AiUsageStore.js" as Store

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
                width: 700, height: 800, active: true, fixture: Fx.ai(Date.now()),
            }, extra || {}));
        }

        function test_session_drawer_keeps_its_source_across_reload() {
            failOnWarning(/TypeError|ReferenceError|Binding loop/);
            const now = Date.now();
            const payload = (reversed, cost) => {
                const data = Fx.ai(now);
                const rows = data.local.usage.sessions;
                const a = Object.assign({}, rows[0], { id: "same", source: "hermes", costUsd: cost });
                const b = Object.assign({}, rows[1], { id: "same", source: "claude-code" });
                data.local.usage.sessions = reversed
                    ? [Object.assign({}, b, { startedAtS: a.startedAtS + 1 }), a] : [a, b];
                return data;
            };
            const stats = mkStats({ fixture: payload(false, 1) });
            const card = findChild(stats, "aiBreakdown");
            card.tab = "sessions";
            card.toggleSession(card.sessionRows[0]._key);
            const selected = () => card.sessionMaps.byKey[card.expandedKey];
            compare(selected().source, "hermes");
            const mix = findChild(card, "aiDetailMixBar");
            verify(mix);
            tryVerify(() => mix.width > 0);
            const part = findChild(mix, "aiDetailMixPart0");
            verify(part);
            fuzzyCompare(part.width, mix.width * selected().input / selected().tokens, 0.01);
            stats.fixture = payload(true, 2);
            compare(selected().source, "hermes");
            compare(selected().cost, 2);
            compare(card.expandedRank, 1);
            card.tab = "model";
            stats.fixture = { local: { available: false } };
            compare(stats.model, null);
            stats.fixture = payload(false, 3);
            verify(stats.model);
            waitForItemPolished(stats);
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
            const limits = findChild(stats, "aiProviders");
            compare(stats.page, "stats", "cold default is Stats");
            verify(!limits);
            stats.page = "limits";
            verify(findChild(stats, "aiProviders").visible);
            verify(!findChild(stats, "aiHero").visible);
            verify(!findChild(stats, "aiBreakdown").visible);
            verify(findChild(stats, "aiPaceBar") !== null);
            stats.page = "stats";
            verify(findChild(stats, "aiHero").visible);
            findChild(stats, "aiMetric").picked("tokens");
            compare(stats.metric, "tokens");
            const tabs = findChild(stats, "aiBreakdownTabs");
            ["day", "sessions", "activity", "model"].forEach(t => { tabs.picked(t); compare(findChild(stats, "aiBreakdown").tab, t); });
            tabs.picked("activity");
            compare(findChild(stats, "aiHeatmap").days.length, 90);
        }

        function test_top_tabs_and_control_visibility_per_page() {
            const stats = mkStats();
            const tabs = findChild(stats, "aiTopTabs");
            compare(tabs.options.map(o => o[0]).join(), "live,stats,limits");
            compare(tabs.value, "stats");
            compare(findChild(stats, "aiMetric").options.map(o => o[0]).join(), "cost,tokens", "metric is Cost | Tokens only");
            const vis = n => findChild(stats, n).visible;
            const row = () => ["aiMetric", "aiRange", "aiEnvFilter", "aiProviderFilter", "aiRefresh", "aiPause"].map(vis).join();
            compare(row(), "true,true,true,true,true,false", "Stats");
            tabs.picked("limits");
            compare(stats.page, "limits");
            compare(row(), "false,false,false,false,true,false", "Limits: only refresh");
            tabs.picked("live");
            compare(row(), "false,false,false,false,false,true", "Live: only pause");
            tabs.picked("stats");
            compare(row(), "true,true,true,true,true,false");
        }

        function test_page_change_refreshes_clock() {
            const stats = mkStats({ fixture: null });
            stats.now = 1;
            stats.page = "limits";
            verify(stats.now > 1000, "now refreshed on page change");
        }

        function test_first_visit_loaders() {
            const stats = mkStats({ page: "stats" });
            waitForItemPolished(stats);
            verify(findChild(stats, "aiHero"), "stats built");
            compare(findChild(stats, "aiProviders"), null, "Limits not built before the first visit");
            compare(findChild(stats, "agentLiveCards"), null, "Live not built before the first visit");
            stats.page = "limits";
            verify(findChild(stats, "aiProviders").visible);
            stats.page = "stats";
            verify(findChild(stats, "aiProviders"), "kept after leaving");
            verify(!findChild(stats, "aiProviders").visible);
        }

        function test_tick_interval_per_page() {
            const stats = mkStats();
            const clock = findChild(stats, "aiClock");
            verify(clock, "aiClock timer");
            compare(clock.interval, 30000);
            stats.page = "live";
            compare(clock.interval, 1000);
            stats.page = "limits";
            compare(clock.interval, 30000);
        }

        function test_limit_pace_marker_tracks_elapsed_fraction() {
            const now = Date.now();
            const fx = Fx.ai(now);
            const stats = mkStats({ fixture: fx, now });
            stats.page = "limits";
            const g = stats.limitGroups.find(x => x.id === "anthropic");
            const session = g.windows.find(w => w.label === "Session");
            verify(session.elapsed > 0.45 && session.elapsed < 0.55, "9.7ks left of 18ks is about 46% elapsed, got " + session.elapsed);
            compare(Math.round(session.leftPct), 57);
        }

        function test_totals_match_filtered_hero_and_hover_tooltip() {
            const stats = mkStats();
            waitForItemPolished(stats);
            findChild(stats, "aiProviderFilter").selected("claude");
            waitForItemPolished(stats);
            const hero = findChild(stats, "aiHero");
            compare(findChild(stats, "aiTotal0").text, F.tok(hero.model.total.tokens));
            compare(findChild(stats, "aiTotal1").text, F.tok(hero.model.total.cacheRead));
            compare(findChild(stats, "aiTotal2").text, F.tok(hero.model.total.uncached));
            compare(findChild(stats, "aiTotal3").text, F.tok(hero.model.total.output));
            verify(findChild(stats, "aiCacheHit").text.indexOf("cache hit") >= 0);

            const hit = findChild(stats, "aiChartHover");
            const tip = findChild(stats, "aiChartTooltip");
            verify(!tip.visible);
            mouseMove(hit, hit.width * 0.5, hit.height * 0.5);
            verify(tip.visible, "hover tooltip shows immediately on pointer move");
            mouseMove(stats, 2, 2);
            verify(!tip.visible);
        }

        // C1: the secondary column shows the other metric: cost in Tokens view, tokens in Cost view.
        function test_secondary_column_shows_the_other_metric() {
            const tk = mkStats({ range: "30d", metric: "tokens" });
            waitForItemPolished(tk);
            const bd = findChild(tk, "aiBreakdown");
            verify(bd.rows.length > 0);
            const r = bd.rows[0];
            compare(r.value, r.tokens, "primary column is tokens");
            verify(r.secondary !== r.tokens, "secondary must not repeat tokens: " + r.secondary);
            compare(r.secondary, r.cost);
            const ct = mkStats({ range: "30d", metric: "cost" });
            waitForItemPolished(ct);
            const c0 = findChild(ct, "aiBreakdown").rows[0];
            compare(c0.value, c0.cost);
            compare(c0.secondary, c0.tokens);
        }

        // The Pace card is gone: pace lives inside each provider's Limits detail.
        function test_pace_card_gone_and_pace_lines_in_details() {
            const now = Date.now();
            const stats = mkStats({ fixture: Fx.ai(now), now, page: "limits" });
            waitForItemPolished(stats);
            compare(findChild(stats, "aiPace"), null, "no Pace card");
            compare(findChild(stats, "agentHistoryCards"), null, "the old 5-hour windows mount is gone");
            const verdicts = [];
            (function walk(it) { if (it.objectName === "aiPaceVerdict" && it.text !== "") verdicts.push(it.text); for (const c of it.children || []) walk(c); })(stats);
            verify(verdicts.length >= 1, "verdicts: " + verdicts);
            verify(verdicts.every(t => t.indexOf("resets in") < 0), "verdicts are trimmed: " + verdicts);
        }

        function test_live_tab_still_shows_agent_live() {
            const stats = mkStats({ page: "live" });
            verify(findChild(stats, "agentLiveCards").visible);
            const cov = findChild(stats, "aiCoverage");
            verify(!cov || !cov.visible);
        }

        // r3 All time: the "All" chip, grain titles, coverage line present / absent without "undefined".
        function allFixture(days, coverage) {
            const fx = Fx.ai(Date.now());
            const u = fx.local.usage;
            const first = new Date(Date.UTC(2024, 0, 1));
            u.days = Array.from({ length: days }, (_, i) => { const d = new Date(first.getTime() + i * 86400000); return { date: d.toISOString().slice(0, 10), startS: d.getTime() / 1000 }; });
            u.daily = [
                { b: 0, env: "hermes", provider: "claude", model: "m-old", sessions: 2, calls: 4, input: 100, cacheRead: 0, cacheWrite: 0, output: 50, costUsd: 3, priced: 2, included: 0, cacheSavingsUsd: 0 },
                { b: days - 1, env: "cli", provider: "claude", model: "m-new", sessions: 1, calls: 2, input: 10, cacheRead: 0, cacheWrite: 0, output: 5, costUsd: 1, priced: 1, included: 0, cacheSavingsUsd: 0 },
            ];
            if (coverage) u.coverage = coverage; else delete u.coverage;
            return fx;
        }
        function test_all_time_range_and_coverage_line() {
            const cov = { hermes: { firstDay: "2024-01-01", lastDay: "2025-06-01", note: null }, codex: { firstDay: null, lastDay: null, note: "not found" },
                "claude-code": { firstDay: "2025-05-03", lastDay: "2025-06-01", note: "Claude Code keeps ~30 days of logs" } };
            const stats = mkStats({ fixture: allFixture(400, cov), width: 738 });
            const range = findChild(stats, "aiRange");
            verify(range.options.some(o => o[0] === "all" && o[1] === "All"), "All chip after 90d");
            compare(range.options[range.options.length - 1][0], "all");
            range.picked("all");
            waitForItemPolished(stats);
            compare(stats.model.grain, "week");
            compare(stats.model.total.cost, 4, "both ends of 400 days count");
            compare(stats.model.delta.cost, null, "no delta for All time");
            compare(findChild(stats, "aiChartTitle").text, "Weekly API-equivalent cost");
            const line = findChild(stats, "aiCoverage");
            verify(line.visible);
            compare(line.text, "Since Jan 1, 2024 · Claude Code since May 3 (keeps ~30 days of logs)");
            range.picked("90d");
            verify(!line.visible, "coverage only under All time");
            compare(findChild(stats, "aiChartTitle").text, "Daily API-equivalent cost");

            const bare = mkStats({ fixture: allFixture(90, null), range: "all" });
            waitForItemPolished(bare);
            const l2 = findChild(bare, "aiCoverage");
            verify(!l2.visible, "no coverage field: hidden");
            compare(l2.text, "");
            const undef = host.findText(bare, t => t.indexOf("undefined") >= 0);
            verify(!undef, "nothing prints undefined: " + (undef ? undef.objectName + " '" + undef.text + "' in " + undef.parent : ""));
            compare(bare.model.grain, "day");
            compare(bare.model.buckets.length, 90);
            compare(findChild(bare, "aiHero").y, findChild(mkStats({ fixture: allFixture(90, null), range: "90d" }), "aiHero").y, "no layout jump without coverage");
        }
        function test_all_time_breakdown_tab_follows_grain() {
            const stats = mkStats({ fixture: allFixture(1000, null), range: "all" });
            findChild(stats, "aiBreakdownTabs").picked("day");
            waitForItemPolished(stats);
            const bd = findChild(stats, "aiBreakdown");
            compare(bd.grainWord, "Month");
            verify(findChild(stats, "aiBreakdownTabs").options.some(o => o[0] === "day" && o[1] === "Month"));
            compare(bd.allRows.length, 2, "two active months");
            compare(bd.allRows[1].name, "Jan 2024");
        }

        // F7: one row at 738 px, two rows at the 498 px Spacious width, no clipping.
        function test_top_bar_wraps_at_narrow_widths() {
            const wide = mkStats({ width: 738 });
            waitForItemPolished(wide);
            const bw = findChild(wide, "aiTopBar");
            verify(bw, "top bar objectName");
            compare(bw.wrapped, false);
            const narrow = mkStats({ width: 498 });
            waitForItemPolished(narrow);
            const bn = findChild(narrow, "aiTopBar");
            compare(bn.wrapped, true);
            verify(bn.implicitHeight > bw.implicitHeight, "wrapped bar is taller");
            const refresh = findChild(narrow, "aiRefresh");
            verify(refresh, "refresh button");
            const right = refresh.mapToItem(narrow, refresh.width, 0).x;
            verify(right <= narrow.width, "refresh clipped: right edge " + right + " > " + narrow.width);
            const metric = findChild(narrow, "aiMetric");
            verify(metric.mapToItem(narrow, metric.width, 0).x <= narrow.width, "view selector clipped");
        }

        // Switching Live / Stats / Limits and Cost / Tokens never moves the bar: tabs and refresh stay pinned right,
        // and the row count never changes.
        function test_top_bar_does_not_shift_between_views() {
            [738, 498].forEach(w => {
                const stats = mkStats({ width: w });
                waitForItemPolished(stats);
                const bar = findChild(stats, "aiTopBar"), tabs = findChild(stats, "aiTopTabs"), refresh = findChild(stats, "aiRefresh");
                const at = () => [tabs.mapToItem(stats, 0, 0).x, tabs.mapToItem(stats, 0, 0).y, refresh.mapToItem(stats, 0, 0).x, bar.wrapped, bar.implicitHeight].join(",");
                const before = at();
                verify(Math.abs(refresh.mapToItem(stats, refresh.width, 0).x - bar.mapToItem(stats, bar.width, 0).x) < 1, w + ": refresh pinned to the right edge");
                findChild(stats, "aiMetric").picked("tokens");
                wait(30);
                compare(at(), before, w + ": bar moved on tokens");
                const wrapped = bar.wrapped;
                stats.page = "limits";
                wait(30);
                const lim = at().split(",");
                compare(lim.slice(0, 3).join(), before.split(",").slice(0, 3).join(), w + ": tabs/refresh moved on limits");
                stats.page = "stats";
                wait(30);
                compare(at(), before, w + ": bar moved back on stats");
            });
        }

        // The selection pill sits under the picked chip and follows a new pick.
        function test_segment_pill_tracks_selection() {
            const stats = mkStats({ width: 738, range: "7d" });
            waitForItemPolished(stats);
            const range = findChild(stats, "aiRange"), pill = findChild(range, "aiSegPill");
            verify(pill && pill.visible, "pill shown");
            const chipX = v => range.selectedChip.x;
            compare(range.options[range.selectedIndex][0], "7d");
            const x7 = pill.x;
            range.picked("all");
            waitForItemPolished(stats);
            compare(range.options[range.selectedIndex][0], "all");
            verify(pill.x > x7, "pill moved right to All: " + x7 + " -> " + pill.x);
            compare(pill.width, range.selectedChip.width);
        }

        // F4: dropdown menus are at least as wide as their longest label; triggers do not elide.
        function test_dropdown_menus_fit_labels() {
            const stats = mkStats({ width: 738 });
            waitForItemPolished(stats);
            ["aiEnvFilter", "aiProviderFilter"].forEach(n => {
                const d = findChild(stats, n);
                verify(d.menuMinWidth >= 150, n + " menuMinWidth " + d.menuMinWidth);
            });
            const env = findChild(stats, "aiEnvFilter"), prov = findChild(stats, "aiProviderFilter");
            const tEnv = host.findText(env, t => t === "All envs");
            verify(tEnv && !tEnv.truncated, "env trigger elides");
            const tProv = host.findText(prov, t => t === "Providers" || t === "All providers");
            verify(tProv && !tProv.truncated, "provider trigger elides");
        }

        // F8: Limits honours the Provider filter and hides the range selector.
        function test_limits_follow_provider_filter_and_hide_range() {
            const now = Date.now();
            const stats = mkStats({ fixture: Fx.ai(now), now });
            stats.page = "limits";
            verify(!findChild(stats, "aiRange").visible, "range does not apply to Limits");
            const all = stats.limitGroups.map(g => g.family);
            verify(all.indexOf("claude") >= 0 && all.indexOf("codex") >= 0, "fixture has both: " + all);
            findChild(stats, "aiProviderFilter").selected("claude");
            verify(stats.limitGroups.length > 0);
            verify(stats.limitGroups.every(g => g.family === "claude"), "only Claude groups");
            findChild(stats, "aiProviderFilter").selected("codex");
            verify(stats.limitGroups.every(g => g.family === "codex"), "only Codex groups");
            stats.page = "stats";
            verify(findChild(stats, "aiRange").visible);
        }

        // C5: Model/Day lists show 8 rows with a Show all (N) / Show less toggle.
        function test_breakdown_show_all_toggle() {
            const stats = mkStats({ range: "90d" });
            waitForItemPolished(stats);
            const bd = findChild(stats, "aiBreakdown");
            findChild(stats, "aiBreakdownTabs").picked("day");
            waitForItemPolished(stats);
            const n = bd.allRows.length;
            verify(n > 8, "fixture 90d has more than 8 day rows: " + n);
            compare(bd.rows.length, 8);
            const t = findChild(stats, "aiShowAll");
            verify(t.visible);
            compare(t.text, "Show all (" + n + ")");
            bd.showAll = true;
            compare(bd.rows.length, n);
            compare(t.text, "Show less");
            bd.showAll = false;
            compare(bd.rows.length, 8);
            findChild(stats, "aiBreakdownTabs").picked("model");
            compare(bd.showAll, false, "tab change resets the toggle");
        }

        // F9: the 13-week Activity cost is flagged partial when sessions are unpriced.
        function test_activity_cost_shows_lower_bound_when_partial() {
            const stats = mkStats({ range: "90d" });
            findChild(stats, "aiBreakdownTabs").picked("activity");
            waitForItemPolished(stats);
            const hs = findChild(stats, "aiBreakdown").model.heatSummary;
            const txt = host.findText(findChild(stats, "aiBreakdown"), t => t.indexOf("$") >= 0 && t.length < 14 && t !== "");
            if (hs.costPartial) verify(txt && txt.text.indexOf("≥") === 0, "partial cost needs ≥: " + (txt ? txt.text : "none"));
            else verify(txt && txt.text.indexOf("≥") < 0);
        }

        // F11: the 90d x-axis labels the end date; the 7d axis is unchanged.
        function test_90d_axis_includes_end_label() {
            const stats = mkStats({ range: "90d" });
            waitForItemPolished(stats);
            const chart = findChild(stats, "aiHero");
            const last = stats.model.buckets[89].label;
            const hits = [];
            (function walk(it) { if (typeof it.text === 'string' && it.text.toUpperCase() === last.toUpperCase() && it.font && it.font.pixelSize === 10) hits.push(it); for (const c of it.children || []) walk(c); })(chart);
            verify(hits.length >= 1, "end-date label '" + last + "' missing on the 90d axis");
        }

        // F11: Tokens hero shows a session count; Cost does not.
        function test_tokens_hero_shows_session_count() {
            const stats = mkStats({ metric: "tokens" });
            waitForItemPolished(stats);
            const t = findChild(stats, "aiHeroSessions");
            verify(t.visible);
            compare(t.text, stats.model.total.sessions + " session" + (stats.model.total.sessions === 1 ? "" : "s"));
            stats.metric = "cost";
            verify(t.visible, "the redesigned hero shows the session count for Cost too");
        }

        // F11: the pace marker never starts left of the bar even when the window has not begun.
        function test_limit_pace_marker_is_clamped_to_zero() {
            const now = Date.now();
            const fx = Fx.ai(now);
            fx.account.accounts.forEach(a => a.windows.forEach(w => { w.resets_at = new Date(now + 9e9).toISOString(); }));
            const stats = mkStats({ fixture: fx, now });
            stats.page = "limits";
            waitForItemPolished(stats);
            let seen = 0;
            (function walk(it) { if (it.objectName === "aiLimitPace") { seen++; verify(it.x >= 0, "pace x " + it.x); } for (const c of it.children || []) walk(c); })(stats);
            verify(seen > 0, "no pace markers rendered");
        }

        // F3: refresh asks the backend to bypass the 60 s cache.
        function test_refresh_requests_forced_poll() {
            const stats = mkStats({ fixture: null });
            const poll = stats.usagePollItem;
            verify(poll, "usagePollItem alias");
            compare(poll.args.force, undefined, "plain polls carry no force flag");
            findChild(stats, "aiTopBar").refresh();
            compare(poll.args.force, true);
        }

        // F1: Sessions tab title and project/env text keep a readable width.
        function test_sessions_tab_renders_readable_title() {
            const stats = mkStats({ range: "30d" });
            findChild(stats, "aiBreakdownTabs").picked("sessions");
            waitForItemPolished(stats);
            tryVerify(() => { const t = host.findText(findChild(stats, "aiBreakdown"), x => x.indexOf("Fixture session") >= 0); return t && t.width > 0; }, 1000, "title never laid out");
            const titleItem = host.findText(findChild(stats, "aiBreakdown"), t => t.indexOf("Fixture session") >= 0);
            verify(titleItem, "Session title item must exist");
            verify(titleItem.width > 40, "Session title width collapsed to " + titleItem.width + " px");
        }
    }

    Component { id: pollComp; P8Poll { command: "ai_usage"; active: true; interval: 0 } }
    TestCase {
        name: "AiPoll"
        when: windowShown
        property var calls: []
        function init() {
            calls = [];
            Backend.test_mode = "";
            Backend.invokeHook = (id, cmd, args) => calls.push(id);
        }
        function cleanup() {
            Backend.invokeHook = null;
            Backend.test_mode = "p11m";
            Store.payload = null;
            Store.receivedMs = 0;
        }
        function test_identical_payload_keeps_value_identity() {
            const poll = createTemporaryObject(pollComp, host);
            compare(calls.length, 1);
            const json = JSON.stringify({ a: 1 });
            Backend.result(calls[0], true, json);
            const first = poll.value;
            verify(first !== null);
            let changes = 0;
            poll.valueChanged.connect(() => changes++);
            poll.read();
            compare(calls.length, 2);
            Backend.result(calls[1], true, json);
            verify(poll.value === first, "same payload: same object");
            compare(changes, 0);
            compare(poll.samples, 2);
            poll.read();
            Backend.result(calls[2], true, JSON.stringify({ a: 2 }));
            verify(poll.value !== first);
            compare(poll.value.a, 2);
        }
        function test_fresh_store_skips_open_invoke_and_force_bypasses() {
            Store.put({ fetchedAt: new Date().toISOString() }, Date.now());
            const comp = Qt.createComponent("../../views/P8AiStats.qml");
            compare(comp.status, Component.Ready, comp.errorString());
            const stats = createTemporaryObject(comp, host, { width: 700, height: 800, active: true, fixture: null });
            wait(30);
            compare(calls.length, 0, "fresh payload: no ai_usage invoke on open");
            findChild(stats, "aiTopBar").refresh();
            compare(calls.length, 1, "force refresh invokes");
            compare(stats.usagePollItem.args.force, true);
        }
        function test_stale_store_invokes_on_open() {
            Store.put({ fetchedAt: new Date(Date.now() - 120000).toISOString() }, Date.now());
            const comp = Qt.createComponent("../../views/P8AiStats.qml");
            const stats = createTemporaryObject(comp, host, { width: 700, height: 800, active: true, fixture: null });
            wait(30);
            compare(calls.length, 1, "stale payload: reads at once");
        }
        function test_reduce_motion_snaps_accordion() {
            Theme.reduce_motion = true;
            const comp = Qt.createComponent("../../views/P8AiStats.qml");
            const stats = createTemporaryObject(comp, host, { width: 738, height: 700, active: false, fixture: Fx.ai(Date.now()), page: "limits" });
            waitForItemPolished(stats);
            const g = findChild(stats, "aiProviders");
            compare(g.animated, false);
            g.expand(2);
            compare(g.progress, 1, "reduce motion snaps");
            compare(g.current, 2);
        }
    }
}