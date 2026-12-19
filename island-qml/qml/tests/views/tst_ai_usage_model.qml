import QtQuick
import QtTest
import "../../views/P8AiUsageModel.js" as U

TestCase {
    name: "AiUsageModel"

    function row(o) {
        return Object.assign({ b: 0, env: "hermes", provider: "claude", model: "m", sessions: 1, calls: 1, input: 10, cacheRead: 0, cacheWrite: 0,
            output: 5, reasoning: 0, costUsd: 1, priced: 1, included: 0, cacheSavingsUsd: 0 }, o);
    }
    function payload(daily, hourly, sessions) {
        const days = Array.from({ length: 90 }, (_, i) => {
            const d = new Date(Date.UTC(2026, 9, 1 + i));
            const date = d.getUTCFullYear() + "-" + String(d.getUTCMonth() + 1).padStart(2, "0") + "-" + String(d.getUTCDate()).padStart(2, "0");
            return { date, startS: 1000000 + i * 86400 };
        });
        return { local: { available: true, usage: { basis: "session_started_at", generatedAtS: 1, hours: Array.from({ length: 24 }, (_, i) => 5000000 + i * 3600),
            days, daily, hourly: hourly || [], sessions: sessions || [], sessionsTruncated: false, rowsTruncated: false } } };
    }

    function test_panel_history_is_cached_cohort_not_session_or_model_sum() {
        const p = payload([
            row({ b: 89, calls: 3, cacheRead: 40, cacheWrite: 5, reasoning: 12, modelSessions: 1 }),
            row({ b: 89, calls: 7, model: "second", sessions: 0, modelSessions: 1 }),
            row({ b: 89, env: "cli", provider: "antigravity", input: 21, calls: 5, sessions: 2 }),
            row({ b: 83, provider: "codex", input: 35, calls: 9, sessions: 3 }),
            row({ b: 82, provider: "codex", input: 45 }),
            row({ b: 89, provider: "openrouter", model: "claude", input: 70 }),
            row({ b: 89, provider: "other", input: 11 })
        ], [row({ b: 23, provider: "antigravity", input: 200 })], [{ provider: "claude", input: 9999 }]);
        p.local.usage.sessionsTruncated = true;
        const groups = U.limits(p, 0);
        const history = f => U.providerSummaries(p, f, groups);
        const panels = history({ range: "7d", provider: "codex", metric: "tokens" });
        compare(panels.map(s => s.name).join(), "Claude,Antigravity,Codex");
        compare(panels.map(s => s.tokens), [75, 26, 40]);
        compare(panels.map(s => s.calls), [10, 5, 9]);
        compare(panels.map(s => s.sessions), [1, 2, 3]);
        compare(history({ range: "all" })[2].tokens, 90);
        compare(history({ range: "24h" }).map(s => s.tokens), [null, 205, null]);
        compare(history({ env: "cli" }).map(s => s.tokens), [null, 26, null]);
        compare(U.view(p, {}).total.tokens, 232, "overall history still includes routed and other providers");
        compare(U.view(p, { provider: "openrouter" }).total.tokens, 75);
        compare(U.view(p, { provider: "codex" }).total.tokens, 40);
    }

    function test_panel_windows_preserve_models_resets_and_missing_values() {
        const now = Date.UTC(2026, 9, 2);
        const win = (label, detail, used, mins) => ({ label, detail, used_percent: used,
            resets_at: mins === null ? null : new Date(now + mins * 60000).toISOString() });
        const p = { local: { available: false }, account: { accounts: [
            { provider: "openai-codex", windows: [win("Weekly", "", 100, 3000)] },
            { provider: "antigravity", windows: [win("Current session", "Group A", 80, 75),
                win("Current session", "Group B", 35, 40), win("Current week", "Group A", 20, 1440),
                win("Current week", "Group B", null, 1500), win("Daily", "Group C", 0, null)] },
            { provider: "anthropic", windows: [win("Session", "", 0, -1)] }
        ] } };
        const groups = U.limits(p, now);
        const panels = U.providerSummaries(p, { env: "cli", provider: "openrouter" }, groups);
        compare(panels.map(s => s.tokens), [null, null, null]);
        verify(panels[0].windows[0].expired);
        const wins = panels[1].windows;
        compare(wins.map(w => w.leftPct), [20, 65, 80, null, 100]);
        compare(wins.map(w => w.resetText), ["1h 15m", "40m", "1d 0h", "1d 1h", "—"]);
        compare(wins[0].label, "Group A · Current session");
        compare(wins[1].label, "Group B · Current session");
        const pace = U.paceRows(groups, now).filter(r => r.family === "antigravity");
        verify(pace[0].key !== pace[1].key);
        compare(panels[2].windows[0].leftPct, 0);
        compare(panels[2].windows[0].resetText, "2d 2h");
        compare([null, 0, 0.1, 80, 99.99, 100].map(U.remainingText), ["—", "0%", "<1%", "80%", ">99%", "100%"]);
    }

    function test_panel_missing_and_partial_are_not_zero() {
        const empty = U.providerSummaries(null, {}, U.limits(null, 0));
        compare(empty.length, 3);
        verify(empty.every(s => s.windows.length === 0 && s.sessions === null && s.tokens === null && s.calls === null));
        const p = payload([row({ b: 89, input: 0, output: 0, calls: 0, sessions: 0 }),
            row({ b: 89, provider: "codex" }), row({ b: 89, provider: "codex", cacheWrite: null, calls: null }),
            row({ b: 89, provider: "antigravity", sessions: null })]);
        const panels = U.providerSummaries(p, {}, []);
        compare(panels.map(s => s.tokens), [0, 15, null]);
        compare(panels.map(s => s.sessions), [0, null, 2]);
        compare(panels.map(s => s.calls), [0, 1, null]);
        const cut = payload([row({ b: 89 })]);
        cut.local.usage.rowsTruncated = true;
        const s = U.providerSummaries(cut, {}, [])[0];
        compare(s.tokens, null);
        compare(s.sessions, null);
        compare(s.calls, null);
    }

    function test_range_windows() {
        const p = payload([row({ b: 89 }), row({ b: 83 }), row({ b: 82 }), row({ b: 60 }), row({ b: 59 }), row({ b: 0 })]);
        compare(U.view(p, { range: "7d" }).total.sessions, 2, "7d = b >= 83");
        compare(U.view(p, { range: "30d" }).total.sessions, 4, "30d = b >= 60");
        compare(U.view(p, { range: "90d" }).total.sessions, 6);
        compare(U.view(p, { range: "7d" }).buckets.length, 7);
        compare(U.view(p, { range: "90d" }).buckets.length, 90);
    }
    function test_openrouter_antigravity_provider_and_env_labels() {
        const p = payload([row({ b: 89, provider: "openrouter", env: "vscode" }), row({ b: 89, provider: "antigravity", env: "ide" })]);
        compare(U.providerOptions(p).map(o => o.label).join(), "Antigravity,OpenRouter");
        compare(U.envOptions(p).map(o => o.label).join(), "IDE,VS Code");
        verify(U.providerColor("openrouter", false) !== U.providerColor("claude", false));
    }
    function test_24h_uses_hourly_rows() {
        const p = payload([row({ b: 89 })], [row({ b: 23, costUsd: 2 }), row({ b: 0, costUsd: 3 })]);
        const v = U.view(p, { range: "24h" });
        compare(v.buckets.length, 24);
        compare(v.total.cost, 5);
        verify(v.hourly);
        compare(v.prev, null, "no previous period for 24h");
    }
    function test_env_and_provider_filters() {
        const p = payload([row({ b: 89, env: "cli", provider: "claude" }), row({ b: 89, env: "hermes", provider: "codex", costUsd: 4 }), row({ b: 89, env: "desktop", provider: "other" })]);
        compare(U.view(p, { range: "7d", env: "cli" }).total.sessions, 1);
        compare(U.view(p, { range: "7d", provider: "codex" }).total.cost, 4);
        compare(U.view(p, { range: "7d", env: "cli", provider: "codex" }).empty, true);
        compare(U.envOptions(p).map(o => o.label).join(), "Hermes,Desktop,CLI");
        compare(U.providerOptions(p).map(o => o.label).join(), "Claude,Codex,Other");
        const all = U.view(p, { range: "7d" });
        compare(all.providers.length, 3);
    }
    function test_null_savings_and_partial() {
        const none = U.view(payload([row({ b: 89, cacheSavingsUsd: null, cacheRead: 100 })]), { range: "7d" }).total;
        compare(none.savings, null);
        compare(U.savingsText(none), "—");
        verify(!none.savingsPartial);
        const part = U.view(payload([row({ b: 89, cacheSavingsUsd: 2, cacheRead: 100 }), row({ b: 88, cacheSavingsUsd: null, cacheRead: 50 })]), { range: "7d" }).total;
        compare(part.savings, 2);
        verify(part.savingsPartial, "unpriced cache reads flag the sum as partial");
        const full = U.view(payload([row({ b: 89, cacheSavingsUsd: 2, cacheRead: 100 })]), { range: "7d" }).total;
        verify(!full.savingsPartial);
    }
    function test_included_is_not_zero_dollars() {
        const t = U.view(payload([row({ b: 89, costUsd: null, priced: 0, included: 1 })]), { range: "7d" }).total;
        compare(t.cost, null);
        compare(U.costText(t), "included");
        const none = U.view(payload([row({ b: 89, costUsd: null, priced: 0, included: 0 })]), { range: "7d" }).total;
        compare(U.costText(none), "—");
        verify(U.costText(none) !== "$0.00");
        const mixed = U.view(payload([row({ b: 89, costUsd: 1.5 }), row({ b: 88, costUsd: null, priced: 0 })]), { range: "7d" }).total;
        verify(mixed.costPartial);
        verify(U.costText(mixed).startsWith("≥"));
    }
    function test_token_definitions() {
        const t = U.view(payload([row({ b: 89, input: 100, cacheRead: 700, cacheWrite: 50, output: 150 })]), { range: "7d" }).total;
        compare(t.tokens, 1000);
        compare(t.prompt, 850);
        compare(t.uncached, 150);
        verify(Math.abs(t.cacheHit - 700 / 850) < 1e-9);
        const z = U.view(payload([row({ b: 89, input: 0, output: 5 })]), { range: "7d" }).total;
        compare(z.cacheHit, null);
    }
    function test_previous_period_delta() {
        const p = payload([row({ b: 89, costUsd: 3 }), row({ b: 76, costUsd: 2 }), row({ b: 70, costUsd: 1 })]);
        const v = U.view(p, { range: "7d" });
        compare(v.total.cost, 3);
        compare(v.prev.cost, 2, "prev 7d = b in [76, 83), b=70 excluded");
        compare(v.delta.cost, 50);
        const v2 = U.view(payload([row({ b: 89, costUsd: 3 }), row({ b: 80, costUsd: 2 })]), { range: "7d" });
        compare(v2.delta.cost, 50);
        compare(U.deltaText(v2.delta.cost), "▲ 50%");
        compare(U.view(p, { range: "90d" }).prev, null);
        compare(U.view(payload([row({ b: 89 })]), { range: "7d" }).delta.cost, null, "no previous spend: no delta");
    }
    function test_sessions_and_memoisation() {
        const p = payload([row({ b: 89 })], [], [{ startedAtS: 1000000 + 89 * 86400 + 5, env: "cli", provider: "claude", model: "m", title: "t", project: "p", costUsd: null, input: 1, output: 2, cacheRead: 3, cacheWrite: 4, calls: 2, durationS: 60 },
            { startedAtS: 1000, env: "cli", provider: "claude", model: "m", title: "old", project: "p", costUsd: 1, input: 1, output: 1, cacheRead: 0, cacheWrite: 0, calls: 1, durationS: 1 }]);
        const v = U.view(p, { range: "7d" });
        compare(v.sessions.length, 1, "sessions before the window are dropped");
        compare(v.sessions[0].tokens, 10);
        compare(v.sessions[0].cost, null);
        verify(U.view(p, { range: "7d" }) === v, "same payload and filter: same object");
        verify(U.view(p, { range: "30d" }) !== v);
    }
    function test_unavailable_payload() {
        compare(U.view(null, {}), null);
        compare(U.view({ local: { available: false } }, {}), null);
    }
    function test_limits_pace_math() {
        const now = Date.parse("2026-12-15T00:00:00Z");
        const mk = (label, used, secs) => ({ label, used_percent: used, resets_at: new Date(now + secs * 1000).toISOString() });
        const g = U.limits({ account: { accounts: [{ provider: "anthropic", plan: "Max", windows: [mk("Session", 40, 9000), mk("Weekly", 10, 302400)] }] } }, now);
        const c = g.find(x => x.id === "anthropic");
        compare(c.windows[0].leftPct, 60);
        verify(Math.abs(c.windows[0].elapsed - 0.5) < 1e-9, "9000 s left of 18000 s");
        verify(Math.abs(c.windows[1].elapsed - 0.5) < 1e-9, "302400 s left of 604800 s");
        compare(g.find(x => x.id === "openai-codex").windows.length, 0);
        const past = U.limits({ account: { accounts: [{ provider: "anthropic", windows: [mk("Session", 100, -10)] }] } }, now);
        compare(past[0].windows[0].elapsed, 1);
        compare(past[0].windows[0].leftPct, 0);
        const odd = U.limits({ account: { accounts: [{ provider: "anthropic", windows: [mk("Opus 30 days", 5, 100)] }] } }, now);
        compare(odd[0].windows[0].elapsed, null, "unknown window length has no marker");
    }
    function test_nice_max() {
        compare(U.niceMax(0), 1);
        compare(U.niceMax(3.2), 5);
        compare(U.niceMax(870), 1000);
    }

    function test_previous_period_exact_boundaries() {
        // Closes C6: rows on b=83 (start of current 7d) and b=75 (just before prev 7d) must stay out of prev.
        const p = payload([
            row({ b: 89, costUsd: 5 }),
            row({ b: 83, costUsd: 10 }),
            row({ b: 82, costUsd: 3 }),
            row({ b: 76, costUsd: 2 }),
            row({ b: 75, costUsd: 100 })
        ]);
        const v7 = U.view(p, { range: "7d" });
        compare(v7.total.cost, 15);
        compare(v7.prev.cost, 5, "prev 7d = [76, 83): b=83 and b=75 excluded");
        compare(v7.delta.cost, 200);

        const p30 = payload([
            row({ b: 60, costUsd: 6 }),
            row({ b: 59, costUsd: 2 }),
            row({ b: 30, costUsd: 2 }),
            row({ b: 29, costUsd: 50 })
        ]);
        const v30 = U.view(p30, { range: "30d" });
        compare(v30.total.cost, 6);
        compare(v30.prev.cost, 4, "prev 30d = [30, 60): b=60 and b=29 excluded");
        compare(v30.delta.cost, 50);
    }

    function test_included_plus_unpriced_and_zero_cache_read_savings() {
        const mixed = U.view(payload([
            row({ b: 89, costUsd: null, priced: 0, included: 1 }),
            row({ b: 89, costUsd: null, priced: 0, included: 0, model: "custom" })
        ]), { range: "7d" }).total;
        compare(U.costText(mixed), "—", "included + unpriced must show dash, not included or $0");

        const noReads = U.view(payload([
            row({ b: 89, cacheSavingsUsd: 2, cacheRead: 100 }),
            row({ b: 88, cacheSavingsUsd: null, cacheRead: 0, model: "custom" })
        ]), { range: "7d" }).total;
        verify(!noReads.savingsPartial, "null savings with 0 cache reads is not partial");
    }

    function test_sessions_filtered_and_limits_clamped() {
        const p = payload([row({ b: 89 })], [], [
            { startedAtS: 1000000 + 89 * 86400 + 5, env: "desktop", provider: "codex", model: "gpt", title: "keep", project: "p", costUsd: null, input: 10, output: 5, cacheRead: 0, cacheWrite: 0, calls: 1, durationS: null },
            { startedAtS: 1000000 + 89 * 86400 + 5, env: "cli", provider: "codex", model: "gpt", title: "drop-env", project: "p", costUsd: null, input: 10, output: 5, cacheRead: 0, cacheWrite: 0, calls: 1, durationS: 10 },
            { startedAtS: 1000000 + 89 * 86400 + 5, env: "desktop", provider: "claude", model: "opus", title: "drop-prov", project: "p", costUsd: 1, input: 10, output: 5, cacheRead: 0, cacheWrite: 0, calls: 1, durationS: 10 }
        ]);
        const v = U.view(p, { env: "desktop", provider: "codex", range: "7d" });
        compare(v.sessions.length, 1);
        compare(v.sessions[0].title, "keep");
        compare(U.durText(v.sessions[0].durationS), "—");

        const now = Date.parse("2026-12-15T00:00:00Z");
        const g = U.limits({ account: { accounts: [{ provider: "anthropic", windows: [{ label: "Session", used_percent: 5, resets_at: new Date(now + 20000 * 1000).toISOString() }] }] } }, now);
        compare(g[0].windows[0].elapsed, 0, "future reset beyond window length clamps elapsed to 0");
    }

    // C2: model list follows the active metric (an unpriced high-token model outranks a tiny priced one in Tokens view).
    function test_models_sorted_by_active_metric() {
        const p = payload([
            row({ b: 89, model: "claude-haiku-5-5", costUsd: 0.01, priced: 1, input: 1000, output: 500 }),
            row({ b: 89, model: "gpt-6.1-sol", provider: "codex", costUsd: null, priced: 0, input: 1000000000, output: 500000 })
        ]);
        const v = U.view(p, { range: "90d", metric: "tokens" });
        compare(v.models[0].model, "gpt-6.1-sol", "Tokens view must rank highest-token model first");
    }

    // C4: thousands separators for money on Usage.
    function test_savings_has_thousands_separator() {
        const t = U.view(payload([row({ b: 89, cacheSavingsUsd: 2709.4, cacheRead: 1000 })]), { range: "7d" }).total;
        verify(U.savingsText(t).indexOf(",") >= 0, "Expected thousands comma in " + U.savingsText(t));
    }

    function test_money_formatting_thousands_and_cents() {
        compare(U.usd(7068.4), "$7,068");
        compare(U.usd(1234567), "$1,234,567");
        compare(U.usd(99.5), "$99.50", "cents kept under $100");
        compare(U.usd(0.5), "$0.50");
        compare(U.usd(null), "—");
    }
    function test_provider_rows_sorted_by_active_metric() {
        const p = payload([
            row({ b: 89, provider: "claude", model: "a", costUsd: 5, input: 100, output: 0 }),
            row({ b: 89, provider: "codex", model: "b", costUsd: 1, input: 9000, output: 0 })
        ]);
        compare(U.view(p, { range: "7d", metric: "cost" }).providers[0].key, "claude");
        compare(U.view(p, { range: "7d", metric: "tokens" }).providers[0].key, "codex");
    }
    // F2: row `sessions` is the distinct per-session count; the per-model count is `modelSessions`.
    function test_distinct_session_counts_with_multi_model_rows() {
        const p = payload([
            row({ b: 89, model: "m1", sessions: 1, modelSessions: 1, priced: 1, modelPriced: 1 }),
            row({ b: 89, model: "m2", sessions: 0, modelSessions: 1, priced: 0, modelPriced: 1 })
        ]);
        const v = U.view(p, { range: "7d" });
        compare(v.total.sessions, 1, "one session spanning two models counts once");
        compare(v.models.length, 2);
        compare(v.models[0].a.sessions, 1);
        compare(v.models[1].a.sessions, 1, "each model row shows the sessions that used it");
    }
    function test_reasoning_and_work_coverage_follow_the_aggregates() {
        const p = payload([
            row({ b: 89, model: "first", reasoning: 20, subagents: 1, messages: 8, tools: 0, workSessions: 1 }),
            row({ b: 89, model: "second", reasoning: 7, sessions: 0, modelSessions: 1 }),
            row({ b: 89, provider: "codex", env: "cli", reasoning: 13 })
        ]);
        const v = U.view(p, {});
        compare(v.total.reasoning, 40);
        compare(v.buckets[6].total.reasoning, 40);
        compare(v.buckets[6].parts.claude.reasoning, 27);
        compare(v.models.find(m => m.model === "second").a.reasoning, 7);
        compare(v.total.subagents, 1);
        compare(v.total.workSessions, 1);
        compare(v.total.workKnown, true);
        compare(v.total.workPartial, true);
        compare(U.workText(v.total, "messages"), "8");
        compare(U.workText(v.total, "tools"), "0");
        const hermes = U.view(p, { env: "hermes" }).providers[0].a;
        compare(hermes.reasoning, 27);
        compare(hermes.workKnown, true);
        compare(hermes.workPartial, false);
        const codex = U.view(p, { provider: "codex" }).total;
        compare(codex.workKnown, false);
        compare(codex.workPartial, false);
        compare(U.workText(codex, "messages"), "—");
        compare(U.workText(codex, "subagents"), "—");
    }
    function test_session_rows_and_summary_distinguish_list_from_full_history() {
        const p = payload([
            row({ b: 89, sessions: 10, priced: 6, included: 2, calls: 42, costUsd: 84, subagents: 4 })
        ]);
        const u = p.local.usage;
        const t = u.days[89].startS;
        const models = [{ model: "m", provider: "claude", calls: 4, tokens: 100, costUsd: 8 }];
        u.sessions = [
            { id: "session-a", startedAtS: t + 1, env: "hermes", provider: "claude", title: "A", durationS: 10,
                costUsd: 8, calls: 4, input: 30, output: 20, cacheRead: 40, cacheWrite: 10, reasoning: 7,
                cacheSavingsUsd: 0.12, models, subagent: true, messages: 9, tools: 0 },
            { startedAtS: t + 2, env: "hermes", provider: "claude", title: "Legacy", costUsd: 2, durationS: 20 },
            { startedAtS: t + 3, env: "hermes", provider: "claude", costUsd: null, durationS: null, included: true },
            { startedAtS: t + 4, env: "hermes", provider: "codex", costUsd: 100, durationS: 100 },
            { startedAtS: u.days[70].startS, env: "hermes", provider: "claude", costUsd: 200, durationS: 200 }
        ];
        u.emptySessions = 5;
        u.sessionsTruncated = true;
        const v = U.view(p, { provider: "claude" });
        const s = v.sessions[2];
        compare(s.key, "session-a");
        compare(s.id, "session-a");
        compare([s.input, s.output, s.cacheRead, s.cacheWrite, s.reasoning, s.tokens], [30, 20, 40, 10, 7, 100]);
        compare(s.cacheSavings, 0.12);
        compare(s.cacheHit, 0.5);
        compare(s.costPerCall, 2);
        compare(s.models, models);
        compare(s.subagent, true);
        compare(s.messages, 9);
        compare(s.tools, 0);
        const legacy = v.sessions[1];
        compare(legacy.id, null);
        compare(legacy.key, (t + 2) + "|Legacy");
        compare([legacy.cacheSavings, legacy.cacheHit, legacy.costPerCall, legacy.messages, legacy.tools], [null, null, null, null, null]);
        compare(legacy.models, []);
        compare(legacy.subagent, false);
        const stats = v.sessionStats;
        compare([stats.count, stats.avgCost, stats.medianCost, stats.maxCost], [3, 5, 5, 8]);
        compare(stats.priciest.key, s.key);
        compare([stats.avgDurationS, stats.totalActiveS, stats.costPerCall, stats.callsPerSession], [15, 30, 2, 4.2]);
        compare([stats.priced, stats.included, stats.unpriced, stats.empty, stats.subagents], [6, 2, 2, 5, 4]);
        compare(stats.costPerCallPartial, true);
        compare(stats.truncated, true);
        compare(U.medianRatioText(s, stats), "1.6× median");
        compare(U.medianRatioText(v.sessions[0], stats), "");
        compare(U.medianRatioText(s, { medianCost: 0 }), "");
        const all = U.view(p, { range: "all", provider: "claude" }).sessionStats;
        compare(all.medianCost, 8, "odd sample uses the middle priced session");
        compare(all.maxCost, 200);
        const missing = U.view(payload([row({ b: 89, costUsd: null, priced: 0 })]), {}).sessionStats;
        compare([missing.avgCost, missing.medianCost, missing.maxCost, missing.priciest, missing.avgDurationS,
            missing.totalActiveS, missing.costPerCall, missing.empty], [null, null, null, null, null, null, null, null]);
        compare(missing.costPerCallPartial, false);
        compare(U.view(payload([]), {}).sessionStats.callsPerSession, null);
    }
    function test_project_filter_sort_shares_and_rolling_window() {
        const alpha = row({ b: 89, project: "Alpha", costUsd: 8, input: 10, reasoning: 4, messages: 2, workSessions: 1 });
        const unnamed = row({ b: 88, project: "", costUsd: 2, input: 40 });
        const old = row({ b: 20, project: "Old", costUsd: 100 });
        const cli = row({ b: 89, env: "cli", project: "CLI", costUsd: 20 });
        const codex = row({ b: 89, provider: "codex", project: "__proto__", costUsd: 10 });
        const p = payload([alpha, unnamed, old, cli, codex]);
        p.local.usage.projects = [alpha, unnamed, old, cli, codex];
        p.local.usage.hourlyProjects = [row({ b: 23, project: "Alpha", sessions: 2 })];
        p.local.usage.projectRowsTruncated = true;
        const cost = U.view(p, { env: "hermes", provider: "claude" });
        compare(cost.projects.map(r => r.label), ["Alpha", "No project"]);
        compare(cost.projects[0].shareCost, 0.8);
        compare(cost.projects[0].a.reasoning, 4);
        compare(cost.projects[0].a.workKnown, true);
        compare(cost.projects[0].a.messages, 2);
        compare(cost.projects[1].key, "");
        compare(cost.projects[1].shareTokens, 0.75);
        compare(cost.projectsTruncated, true);
        compare(U.view(p, { env: "hermes", provider: "claude", metric: "tokens" }).projects[0].label, "No project");
        compare(U.view(p, { range: "all" }).projects[0].label, "Old");
        compare(U.view(p, { provider: "codex" }).projects[0].key, "__proto__");
        const hourly = U.view(p, { range: "24h" });
        compare(hourly.projects.map(r => r.label), ["Alpha"]);
        compare(hourly.projects[0].a.sessions, 2);
        verify(U.view(p, { env: "hermes", provider: "claude" }) === cost, "project projection is cached with the view");
    }
    function test_limits_reads_reset_once_per_payload_even_after_another_payload() {
        const now = Date.UTC(2026, 10, 2);
        let reads = 0;
        let next = new Date(now + 60 * 60000).toISOString();
        const window = { label: "Session", used_percent: 25, get resets_at() { ++reads; return next; } };
        const p = { account: { provider: "anthropic", windows: [window] } };
        const w = U.limits(p, now)[0].windows[0];
        compare(w.resetMs, now + 60 * 60000);
        const initialReads = reads;
        verify(initialReads > 0);
        compare(U.limits(p, now + 1000)[0].windows[0].resetText, w.resetText);
        compare(reads, initialReads);
        next = new Date(now + 120 * 60000).toISOString();
        const other = { account: p.account };
        compare(U.limits(other, now)[0].windows[0].resetMs, now + 120 * 60000);
        const readsAfterRefresh = reads;
        verify(readsAfterRefresh > initialReads);
        const tick = U.limits(p, now + 60000)[0].windows[0];
        compare(tick.resetMs, w.resetMs);
        compare(tick.resetText, "59m");
        verify(tick.elapsed > w.elapsed);
        compare(reads, readsAfterRefresh);
    }
    function test_session_cost_text_rules() {
        compare(U.sessionCostText({ cost: 0.004 }), "< $0.01");
        compare(U.sessionCostText({ cost: 0.5 }), "$0.50");
        compare(U.sessionCostText({ cost: 12.5, costPartial: true }), "≥ $12.50");
        compare(U.sessionCostText({ cost: null, included: true }), "included");
        compare(U.sessionCostText({ cost: null }), "—");
        compare(U.sessionCostText({ cost: 1234 }), "$1,234");
    }
    function test_activity_cost_is_partial_when_a_session_is_unpriced() {
        const p = payload([
            row({ b: 89, sessions: 1, priced: 1, costUsd: 3 }),
            row({ b: 88, sessions: 1, priced: 0, costUsd: null })
        ]);
        const h = U.view(p, { range: "90d" }).heatSummary;
        compare(h.costPartial, true);
        compare(U.costText({ cost: h.cost, costPartial: h.costPartial }), "≥ $3.00");
        const full = U.view(payload([row({ b: 89, costUsd: 3 })]), { range: "90d" }).heatSummary;
        compare(full.costPartial, false);
    }

    // ---- r3: All time -------------------------------------------------------------------------
    function longPayload(n, daily, coverage) {
        const first = Date.UTC(2023, 0, 2); // a Monday
        const days = Array.from({ length: n }, (_, i) => { const d = new Date(first + i * 86400000); return { date: d.toISOString().slice(0, 10), startS: d.getTime() / 1000 }; });
        const p = payload(daily);
        p.local.usage.days = days;
        if (coverage !== undefined) p.local.usage.coverage = coverage;
        return p;
    }
    function test_all_time_totals_span_more_than_90_days() {
        const p = longPayload(300, [row({ b: 0, costUsd: 2 }), row({ b: 150 }), row({ b: 299, costUsd: 4 })]);
        const all = U.view(p, { range: "all" });
        compare(all.total.sessions, 3);
        compare(all.total.cost, 7);
        compare(all.prev, null);
        compare(U.view(p, { range: "90d" }).total.sessions, 1, "90d = last 90 entries of a 300-day history");
        compare(U.view(p, { range: "90d" }).buckets[89].date, p.local.usage.days[299].date);
        verify(U.view(p, { range: "90d" }).prev !== null, "180 recorded days give 90d a previous period");
        compare(U.view(p, { range: "all", provider: "codex" }).empty, true);
        compare(U.RANGE_LABEL.all, "All time");
        compare(U.RANGES[U.RANGES.length - 1], "all");
    }
    function test_all_time_grain_rule() {
        compare(U.grainFor(1), "day");
        compare(U.grainFor(120), "day");
        compare(U.grainFor(121), "week");
        compare(U.grainFor(730), "week");
        compare(U.grainFor(731), "month");
        compare(U.view(longPayload(120, [row({ b: 0 })]), { range: "all" }).buckets.length, 120);
        // 2023-01-02 is a Monday: 140 days = exactly 20 ISO weeks; each bucket starts on a Monday
        const w = U.view(longPayload(140, [row({ b: 0 }), row({ b: 6 }), row({ b: 7, costUsd: 5 })]), { range: "all" });
        compare(w.grain, "week");
        compare(w.buckets.length, 20);
        compare(w.buckets[0].total.sessions, 2, "Mon..Sun share one bucket");
        compare(w.buckets[1].total.cost, 5);
        compare(w.buckets[1].label, "Week of Jan 9");
        compare(w.buckets[1].axis, "Jan 9");
        // starting mid-week: the first bucket is partial and keyed by its Monday
        const q = longPayload(130, [row({ b: 0 })]);
        q.local.usage.days.splice(0, 3); // history starts Thu Jan 5
        const mid = U.view(q, { range: "all" });
        compare(mid.buckets[0].label, "Week of Jan 2");
        const m = U.view(longPayload(800, [row({ b: 0 }), row({ b: 29 }), row({ b: 30 }), row({ b: 799 })]), { range: "all" });
        compare(m.grain, "month");
        compare(m.buckets.length, 27, "Jan 2023 .. Mar 2025");
        compare(m.buckets[0].total.sessions, 2, "Jan 2 and Jan 31 in January");
        compare(m.buckets[0].label, "Jan 2023");
        compare(m.buckets[0].axis, "Jan '23");
        compare(m.buckets[26].total.sessions, 1);
        compare(m.total.sessions, 4);
    }
    function test_coverage_line() {
        compare(U.coverageText(longPayload(200, [])), "", "absent field");
        compare(U.coverageText(longPayload(200, [], null)), "");
        compare(U.coverageText(longPayload(200, [], { hermes: { firstDay: null, lastDay: null, note: "not found" } })), "", "nothing found");
        compare(U.coverageText(longPayload(200, [], { hermes: { firstDay: "2023-01-02", lastDay: "2023-07-20", note: null } })), "Since Jan 2");
        const t = U.coverageText(longPayload(200, [], {
            hermes: { firstDay: "2023-03-01", lastDay: "2023-07-20", note: null },
            codex: { firstDay: "2023-01-02", lastDay: "2023-07-20", note: null },
            antigravity: { firstDay: null, lastDay: null, note: "not found" },
            "claude-code": { firstDay: "2023-06-20", lastDay: "2023-07-20", note: "Claude Code keeps ~30 days of logs" } }));
        compare(t, "Since Jan 2 · Hermes since Mar 1 · Claude Code since Jun 20 (keeps ~30 days of logs)");
        // Monolith's own ledger start closes the line and never counts as the earliest source.
        compare(U.coverageText(longPayload(200, [], { hermes: { firstDay: "2023-03-01", lastDay: "2023-07-20", note: null },
            monolith: { firstDay: "2023-07-01", note: "Monolith keeps all history from here on" } })),
            "Since Mar 1 · Monolith keeps all of it from Jul 1 on");
        compare(U.coverageText(longPayload(200, [], { monolith: { firstDay: "2023-07-01", note: null } })), "", "ledger alone is not coverage");
        verify(t.indexOf("undefined") < 0 && t.indexOf("null") < 0);
        compare(U.coverageText(longPayload(800, [], { hermes: { firstDay: "2023-01-02", lastDay: "x", note: "" } })), "Since Jan 2, 2023", "older year spelled out");
    }
    function test_young_install_keeps_fixed_axes() {
        const p = longPayload(10, [row({ b: 9 }), row({ b: 0 })]);
        const v = U.view(p, { range: "30d" });
        compare(v.buckets.length, 30);
        compare(v.total.sessions, 2);
        compare(v.buckets[29].date, p.local.usage.days[9].date);
        compare(v.buckets[0].date, "2022-12-13", "synthesised days before the first record");
        compare(v.heat.length, 90);
        compare(v.heat[89].sessions, 1);
        compare(v.prev, null, "no previous period outside recorded history");
    }
    // ---- r3: pace -----------------------------------------------------------------------------
    function test_pace_projection() {
        const now = 1e12;
        const w = (used, elapsed, lenS) => ({ usedPct: used, elapsed, lenS: lenS === undefined ? 18000 : lenS, resetText: "2h 0m" });
        compare(U.pace(w(43, 0.5), now).text, "\u2248 86% at reset");
        compare(U.pace(w(43, 0.5), now).state, "ok");
        compare(U.pace(w(50, 0.25), now).state, "over");
        // 50% in 4500 s -> 50 more % takes another 4500 s = 1h 15m
        compare(U.pace(w(50, 0.25), now).text, "runs out in ~1h 15m · resets in 2h 0m");
        compare(U.pace(w(100, 0.6), now).state, "out");
        compare(U.pace(w(5, 0.05), now).state, "early");
        compare(U.pace(w(0, 0.5), now).text, "\u2248 0% at reset");
        compare(U.pace(w(null, 0.5), now).state, "unknown");
        compare(U.pace(w(10, null), now).state, "unknown");
        compare(U.pace(w(10, 0.5), now).detail, "10% used · 50% of window gone");
        const now2 = Date.now();
        const groups = U.limits({ account: { accounts: [{ provider: "anthropic", windows: [{ label: "Session", used_percent: 10, resets_at: new Date(now2 + 9000e3).toISOString() },
            { label: "Opus", used_percent: 10, resets_at: new Date(now2 + 9000e3).toISOString() }] }] } }, now2);
        const rows = U.paceRows(groups, now2);
        compare(rows.length, 1, "windows without a known length have no pace");
        compare(rows[0].key, "anthropic|Session");
        compare(U.paceRows([], now2).length, 0);
        // A window whose reset time has passed is over: no stale "0% at reset" projection, and no pace row.
        compare(U.pace(w(0, 1), now).state, "reset");
        compare(U.pace(w(100, 1), now).state, "reset");
        const stale = U.limits({ account: { accounts: [{ provider: "anthropic", windows: [{ label: "Session", used_percent: 0, resets_at: new Date(now2 - 60e3).toISOString() },
            { label: "Weekly", used_percent: 30, resets_at: new Date(now2 + 86400e3).toISOString() }] }] } }, now2);
        const live = U.paceRows(stale, now2);
        compare(live.length, 1, "the finished Session window is left out");
        compare(live[0].key, "anthropic|Weekly");
    }

    function test_truncated_payload_uses_exact_range_totals() {
        const p = payload([row({ b: 89, provider: "claude", costUsd: 1, input: 10, output: 5, sessions: 1 })]);
        p.local.usage.rowsTruncated = true;
        p.local.usage.rangeTotals = {
            all: [
                { env: "hermes", provider: "claude", sessions: 10, modelSessions: 10, calls: 20, input: 100, cacheRead: 200, cacheWrite: 0, output: 50, reasoning: 0, costUsd: 12, priced: 10, included: 0, modelPriced: 10, modelIncluded: 0, subagents: 0, messages: 0, tools: 0, workSessions: 0, cacheSavingsUsd: 1, cachedUnpriced: 0 },
                { env: "hermes", provider: "openrouter", sessions: 1, modelSessions: 1, calls: 1, input: 1, cacheRead: 500, cacheWrite: 0, output: 1, reasoning: 0, costUsd: 42, priced: 1, included: 0, modelPriced: 1, modelIncluded: 0, subagents: 0, messages: 0, tools: 0, workSessions: 0, cacheSavingsUsd: null, cachedUnpriced: 1 }
            ]
        };
        const v = U.view(p, { range: "all" });
        compare(v.hasExactRangeTotals, true);
        compare(v.total.cost, 54);
        compare(v.total.sessions, 11);
        compare(v.total.cacheRead, 700);
        compare(v.total.savings, 1);
        compare(v.total.savingsPartial, true);
        compare(v.providers.length, 2);
        compare(v.providers[0].key, "openrouter");
        const panels = U.providerSummaries(p, { range: "all" }, []);
        compare(panels[0].sessions, 10);
    }

    function test_mixed_price_session_marks_aggregates_and_projects_partial() {
        // Mirrors core usage_distinct_session_counts_per_bucket_env_provider:
        // Session s has priced opus + unpriced haiku-5-5 + unpriced gpt-6.1-sol; t is fully priced.
        const p = payload([
            row({ b: 89, provider: "claude", model: "claude-opus-5-5", sessions: 1, priced: 1, included: 0, modelSessions: 1, modelPriced: 1, modelIncluded: 0, costUsd: 1.5 }),
            row({ b: 89, provider: "claude", model: "claude-haiku-5-5", sessions: 0, priced: 0, included: 0, modelSessions: 1, modelPriced: 0, modelIncluded: 0, costUsd: null }),
            row({ b: 89, provider: "codex", model: "gpt-6.1-sol", sessions: 0, priced: 0, included: 0, modelSessions: 1, modelPriced: 0, modelIncluded: 0, costUsd: null }),
            row({ b: 89, provider: "claude", model: "claude-opus-5-5", sessions: 1, priced: 1, included: 0, modelSessions: 1, modelPriced: 1, modelIncluded: 0, costUsd: 3.0 })
        ]);
        p.local.usage.projects = [
            { b: 89, env: "hermes", provider: "claude", project: "mixed", sessions: 2, priced: 2, included: 0, modelSessions: 3, modelPriced: 2, modelIncluded: 0, calls: 3, input: 30, cacheRead: 0, cacheWrite: 0, output: 15, reasoning: 0, costUsd: 4.5, subagents: 0, messages: 0, tools: 0, workSessions: 0 }
        ];
        const v = U.view(p, { range: "7d" });
        compare(v.total.sessions, 2);
        compare(v.total.priced, 2);
        compare(v.total.unpriced, 0);
        compare(v.total.modelUnpriced, 2);
        compare(v.total.costPartial, true);
        compare(U.costText(v.total), "≥ $4.50");
        compare(v.sessionStats.costPerCallPartial, true);
        compare(v.heatSummary.costPartial, true);
        compare(v.projects[0].a.costPartial, true);
        compare(v.projects[0].a.modelUnpriced, 1);
        const claude = U.view(p, { range: "7d", provider: "claude" });
        compare(claude.total.costPartial, true);
        const codex = U.view(p, { range: "7d", provider: "codex" });
        compare(codex.total.costPartial, false);
        const opus = v.models.find(m => m.model === "claude-opus-5-5");
        compare(opus.a.costPartial, false);
    }
}
