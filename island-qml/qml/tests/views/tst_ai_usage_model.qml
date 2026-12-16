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
}
