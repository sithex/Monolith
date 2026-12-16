.pragma library
// Synthetic Live views for the Cards tests and offscreen renders. No user data.
function live(now) {
    return { view: {
        v: 1, at: now, page: "live", source: "cli",
        who: { id: "sess-abc123", short: "abc123" },
        sources: { plugin: "ok", plan: "ok", db: "ok", log: "ok" },
        header: { status: "tool", model: "claude-opus-5-5", family: "opus", title: "Refactor the parser", turnStartedAt: now - 72000 },
        activity: { steps: [{ tool: "read_file", ms: 1200 }, { tool: "patch", ms: 3400 }, { tool: "terminal", ms: null }] },
        context: { used: 69000, max: 272000, pct: 25.5, compressions: 2, callsLeft: 12 },
        cache: { expiresAt: now + 288000, hitSession: 92.9, hitLast: 77, lastCallAt: now - 4000 },
        turn: { tps: 41, ttfbMs: 774, tpsSeries: [30, 38, 35, 44, 52, 41, 47, 39], calls: 6, input: 12000, output: 3400 },
        session: { cost: 1.234, total: 150000, tools: 12 },
        stats: { calls: 14, avgLatencyS: 6.7 },
        agents: { main: { tool: { name: "terminal", preview: "ls -la", since: now - 3000 } }, subs: [{}, {}] },
        alerts: []
    } }
}
// A session whose local data lacks TTFB, cost and a tool call.
function sparse(now) {
    var f = live(now)
    delete f.view.turn.ttfbMs
    f.view.turn.tps = null
    f.view.turn.tpsSeries = []
    f.view.session.cost = null
    f.view.stats.avgLatencyS = null
    f.view.agents = { main: {}, subs: [] }
    f.view.activity = { steps: [] }
    f.view.header.status = "idle"
    return f
}
function empty(now) {
    return { view: { v: 1, at: now, page: "live", who: { id: null }, sources: { plugin: "not installed", plan: "n/a", db: "no live session", log: "ok" },
        header: {}, alerts: [],
        lastSession: { id: "old-1", title: "Fix the flaky test", model: "gpt-6.2-sol", endedAt: now - 3600000, cost: 0.42, calls: 9, tools: 3, input: 1000, output: 200, cacheRead: 5000, cacheWrite: 100 } } }
}
function noHistory(now) {
    return { view: { v: 1, at: now, page: "live", who: { id: null }, sources: { plugin: "n/a", plan: "n/a", db: "no live session", log: "n/a" }, header: {}, alerts: [] } }
}
// U.limits()-shaped account groups: Claude session 1 % left, Codex weekly 20 % left, Claude week 60 % left, OpenRouter 24 %.
function groups() {
    return [
        { id: "claude", name: "Claude", family: "claude", windows: [
            { label: "Session", leftPct: 1, usedPct: 99, resetText: "3h 26m", elapsed: 0.4 },
            { label: "Weekly", leftPct: 60, usedPct: 40, resetText: "4d", elapsed: 0.3 }] },
        { id: "codex", name: "Codex", family: "codex", windows: [{ label: "Weekly", leftPct: 20, usedPct: 80, resetText: "2d", elapsed: 0.5 }] },
        { id: "openrouter", name: "OpenRouter", family: "other", windows: [{ label: "Credits", leftPct: 24, usedPct: 76, resetText: "—", elapsed: 0.2 }] }
    ]
}
