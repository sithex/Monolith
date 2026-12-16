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
        const days = Array.from({ length: 90 }, (_, i) => ({ date: "2026-" + (i < 31 ? "10-" : i < 61 ? "11-" : "12-") + String(1 + i % 30).padStart(2, "0"), startS: 1000000 + i * 86400 }));
        return { local: { available: true, usage: { basis: "session_started_at", generatedAtS: 1, hours: Array.from({ length: 24 }, (_, i) => 5000000 + i * 3600),
            days, daily, hourly: hourly || [], sessions: sessions || [], sessionsTruncated: false, rowsTruncated: false } } };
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
}
