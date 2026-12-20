.pragma library
.import "P8LiveFormat.js" as F
// Presentation model of the Live "Cards" view. Pure: build(view, now) -> display strings + tooltips for
// every card; a metric the local data does not carry is the em dash with a tooltip saying why. No fixtures.

var DASH = F.DASH
var ENV_LABEL = { local: "Hermes", hermes: "Hermes", cli: "CLI", tui: "TUI", vscode: "VS Code", desktop: "Desktop", api: "API" }
var PROVIDER_LABEL = { claude: "Claude", codex: "Codex", antigravity: "Antigravity", openrouter: "OpenRouter" }
var WHY = {
    ttfb: "Time to first token needs the optional habby-metrics plugin; Hermes' own logs do not record it",
    tps: "No completed API call with a measured latency in this session yet",
    context: "No context-window figure for this session yet",
    cache: "No prompt-cache figure for this session yet",
    tool: "Hermes recorded no tool call in this session yet",
    cost: "No priced API call in this session yet",
    avgLat: "Needs per-call latencies from the Hermes log (agent.log)"
}

function obj(x) { return x && typeof x === "object" ? x : {} }
// A list handed over by a C++/test property map is a sequence wrapper, not a JS Array: copy it.
function arr(x) { return Array.isArray(x) ? x : (x && typeof x === "object" && typeof x.length === "number" ? Array.prototype.slice.call(x) : []) }
function m(text, tip) { return { text: text, tip: text === DASH ? (tip || "") : "" } }
function num(n, f, tip) { return F.isNum(n) ? m(f(n)) : m(DASH, tip) }

/** Provider key for the icon, from the model name (Hermes can run any provider). */
function providerOfModel(model, family) {
    var s = String(model || "").toLowerCase()
    if (family === "opus" || family === "fable" || family === "sonnet" || family === "haiku" || /claude|opus|sonnet|haiku|fable/.test(s)) return "claude"
    if (/gpt|codex|o[134]-|openai/.test(s)) return "codex"
    if (/gemini|antigravity/.test(s)) return "antigravity"
    if (/openrouter|\//.test(s)) return "openrouter"
    return "other"
}
function envLabel(src) {
    if (typeof src !== "string" || !src) return "Hermes"
    return ENV_LABEL[src.toLowerCase()] || src.charAt(0).toUpperCase() + src.slice(1)
}
function windowWord(label) {
    return /week/i.test(label) ? "week" : /^session$|5\s*-?\s*h/i.test(label) ? "session" : String(label || "window").toLowerCase()
}

/**
 * Quota pills from U.limits() groups: one per window that is low (<= 25 % left) or exhausted and not yet reset.
 * sev "r" under 10 %, else "a"; lowest first.
 */
function quotaPills(groups) {
    var out = []
    arr(groups).forEach(function (g) {
        g = obj(g)
        var key = g.family === "claude" || g.family === "codex" ? g.family : (/openrouter/i.test(g.id || "") ? "openrouter" : g.family || "other")
        var name = PROVIDER_LABEL[key] || g.name || g.id || "Provider"
        arr(g.windows).forEach(function (w) {
            w = obj(w)
            if (!F.isNum(w.leftPct) || w.leftPct > 25 || w.elapsed === 1) return
            var left = Math.round(w.leftPct)
            out.push({ provider: key, name: name, left: w.leftPct, sev: w.leftPct < 10 ? "r" : "a",
                window: windowWord(w.label), reset: w.resetText || DASH,
                text: name + " · " + left + "% left in " + windowWord(w.label), resetText: "↻ " + (w.resetText || DASH),
                key: String(g.id || key) + ":" + w.label })
        })
    })
    out.sort(function (a, b) { return a.left - b.left })
    return out
}

function turnTps(turn) {
    var s = arr(turn.tpsSeries).filter(F.isNum)
    return s
}

/** Chips for the newest tool calls: name plus duration once it is a second or more. */
function chips(steps, running) {
    var s = arr(steps).slice(-6)
    return s.map(function (x, i) {
        x = obj(x)
        var label = String(x.tool || "tool") + (F.isNum(x.ms) && x.ms >= 1000 ? " · " + Math.round(x.ms / 1000) + "s" : "")
        return { label: label, error: x.status === "error" || x.status === "failed", active: running && i === s.length - 1 }
    })
}

function build(v, now) {
    v = obj(v)
    var head = obj(v.header), ctx = obj(v.context), cache = obj(v.cache), turn = obj(v.turn), sess = obj(v.session)
    var stats = obj(v.stats), main = obj(obj(v.agents).main), subs = arr(obj(v.agents).subs)
    var act = obj(v.activity), st = head.status || "idle"
    var plugTool = main.tool && main.tool.name ? main.tool : null
    var last = obj(v.lastTool)
    var running = !!plugTool || (st === "tool" && !!last.name && !F.isNum(last.ms))
    var toolName = plugTool ? plugTool.name : last.name || null
    var preview = plugTool ? plugTool.preview : last.preview
    var since = plugTool ? plugTool.since : null
    var toolMs = running ? (F.isNum(since) ? now - since : (F.isNum(last.at) ? now - last.at : null)) : (F.isNum(last.ms) ? last.ms : null)
    var stateText = st === "tool" && toolName ? toolName : (F.STATUS_TEXT[st] || st)
    var toolLine = toolName
        ? { text: (running ? "Running " : "Last ") + toolName + (preview ? ": " + preview : ""), dur: F.isNum(toolMs) ? F.dur(toolMs) : DASH,
            durTip: F.isNum(toolMs) ? "" : "Duration is known once the tool result lands" }
        : { text: "No tool call yet", dur: "", durTip: WHY.tool, none: true }

    var session = {
        model: head.model || "Hermes", provider: providerOfModel(head.model, head.family), env: envLabel(v.source),
        shortId: obj(v.who).short || "", title: head.title || "Untitled session",
        state: st, stateText: stateText, active: st !== "idle",
        elapsed: F.isNum(head.turnStartedAt) && st !== "idle" ? F.dur(now - head.turnStartedAt) : "",
        tint: F.familyTint(head.family), toolLine: toolLine, chips: chips(act.steps, running && st === "tool")
    }
    var ctxM = {
        usage: F.isNum(ctx.used) && F.isNum(ctx.max) ? F.tok(ctx.used) + " / " + F.tok(ctx.max) : m(DASH, WHY.context).text,
        usageTip: F.isNum(ctx.used) ? "" : WHY.context,
        pct: F.isNum(ctx.pct) ? ctx.pct.toFixed(1) + "%" : DASH, ratio: F.isNum(ctx.pct) ? Math.max(0, Math.min(1, ctx.pct / 100)) : 0,
        note: (F.isNum(ctx.compressions) ? ctx.compressions + (ctx.compressions === 1 ? " compaction" : " compactions") : "compactions " + DASH)
            + (F.isNum(ctx.callsLeft) ? " · ≈ " + ctx.callsLeft + " calls left" : "")
    }
    var warm = F.isNum(cache.expiresAt) && cache.expiresAt > now
    var cacheM = {
        state: !F.isNum(cache.expiresAt) ? "none" : warm ? "warm" : "cold",
        stateText: !F.isNum(cache.expiresAt) ? DASH : warm ? "warm · " + F.dur(cache.expiresAt - now) : "cold",
        stateTip: F.isNum(cache.expiresAt) ? "" : WHY.cache,
        session: F.isNum(cache.hitSession) ? Math.round(cache.hitSession) + "%" : DASH,
        last: F.isNum(cache.hitLast) ? Math.round(cache.hitLast) + "%" : DASH,
        lastAgo: F.isNum(cache.lastCallAt) ? F.ago(cache.lastCallAt, now) : "", tip: WHY.cache
    }
    var tps = F.isNum(turn.tps) ? Math.round(turn.tps) : null
    var series = turnTps(turn)
    var turnM = {
        tps: tps === null ? m(DASH, WHY.tps) : m(String(tps)), tpsUnit: tps === null ? "" : " tok/s",
        ttfb: F.isNum(turn.ttfbMs) ? m(F.msFine(turn.ttfbMs)) : m(DASH, WHY.ttfb),
        series: series, hasSeries: series.length >= 2,
        calls: F.isNum(turn.calls) ? String(turn.calls) : DASH, input: F.tok(turn.input), output: F.tok(turn.output),
        seriesTip: "Output tokens per second of each recent API call (includes time to first token)"
    }
    var sub = F.isNum(sess.cost) ? sess.cost : null
    var totals = {
        cost: sub === null ? m(DASH, WHY.cost) : m(F.usd(sub) + " est."), costTip: F.EST_TIP,
        tokens: F.tok(sess.total), calls: F.isNum(stats.calls) ? String(stats.calls) : DASH,
        tools: F.isNum(sess.tools) ? String(sess.tools) : DASH,
        avgLat: F.isNum(stats.avgLatencyS) ? m(stats.avgLatencyS.toFixed(1) + "s") : m(DASH, WHY.avgLat),
        agents: "main agent", subagents: subs.length + (subs.length === 1 ? " subagent" : " subagents"), model: head.model || DASH
    }
    return { session: session, context: ctxM, cache: cacheM, turn: turnM, totals: totals }
}

/** Monotone cubic (Fritsch-Carlson) Bezier through `values` scaled into w x h: {line, area} SVG path strings. */
function curve(values, w, h, pad) {
    var n = values.length
    if (n < 2) return { line: "", area: "" }
    pad = pad || 2
    var max = Math.max.apply(null, values.concat([1e-9]))
    var xs = [], ys = []
    for (var i = 0; i < n; i++) { xs.push(i / (n - 1) * w); ys.push(h - pad - values[i] / max * (h - 2 * pad)) }
    var d = [], mk = []
    for (i = 0; i < n - 1; i++) d.push((ys[i + 1] - ys[i]) / (xs[i + 1] - xs[i]))
    mk.push(d[0])
    for (i = 1; i < n - 1; i++) mk.push(d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2)
    mk.push(d[n - 2])
    for (i = 0; i < n - 1; i++) {
        if (d[i] === 0) { mk[i] = 0; mk[i + 1] = 0; continue }
        var a = mk[i] / d[i], b = mk[i + 1] / d[i], s = a * a + b * b
        if (s > 9) { var t = 3 / Math.sqrt(s); mk[i] = t * a * d[i]; mk[i + 1] = t * b * d[i] }
    }
    var p = "M" + xs[0].toFixed(2) + " " + ys[0].toFixed(2)
    for (i = 0; i < n - 1; i++) {
        var dx = (xs[i + 1] - xs[i]) / 3
        p += " C" + (xs[i] + dx).toFixed(2) + " " + (ys[i] + mk[i] * dx).toFixed(2) + " " + (xs[i + 1] - dx).toFixed(2) + " " + (ys[i + 1] - mk[i + 1] * dx).toFixed(2) + " " + xs[i + 1].toFixed(2) + " " + ys[i + 1].toFixed(2)
    }
    return { line: p, area: p + " L" + w.toFixed(2) + " " + h + " L0 " + h + " Z" }
}

/** Picker age at minute resolution: "just now", "5m ago", "1h ago". */
function shortAgo(t, now) {
    if (!F.isNum(t)) return DASH
    var m = Math.floor(Math.max(0, now - t) / 60000)
    return m < 1 ? "just now" : m < 60 ? m + "m ago" : Math.floor(m / 60) + "h ago"
}

/** Live picker: { pinned, label, rows }. rows = chats active in the last hour, newest first (from Rust). */
function picker(v, now) {
    var p = obj(obj(v).picker)
    var pinned = typeof p.pinned === "string" ? p.pinned : ""
    var rows = arr(p.candidates).map(function (c) {
        c = obj(c)
        var status = typeof c.status === "string" ? c.status : ""
        return {
            value: c.id, title: c.title || "Untitled session", model: c.model || DASH,
            provider: providerOfModel(c.rawModel, c.family),
            env: c.platform ? envLabel(c.platform) : "", status: status, live: !!status && status !== "idle",
            age: shortAgo(c.at, now)
        }
    })
    return { pinned: pinned, label: pinned ? "Pinned" : "Auto", rows: rows }
}

/** Empty state: the newest session Hermes knows (v.lastSession from state.db), or null. */
function lastSession(v, now) {
    var ls = obj(obj(v).lastSession)
    if (!ls.id && !ls.title && !ls.model) return null
    var end = F.isNum(ls.endedAt) ? ls.endedAt : F.isNum(ls.lastActivityAt) ? ls.lastActivityAt : F.isNum(ls.startedAt) ? ls.startedAt : null
    var tokens = (F.isNum(ls.input) ? ls.input : 0) + (F.isNum(ls.output) ? ls.output : 0) + (F.isNum(ls.cacheRead) ? ls.cacheRead : 0) + (F.isNum(ls.cacheWrite) ? ls.cacheWrite : 0)
    return {
        title: ls.title || "Untitled session", model: ls.model || DASH, provider: providerOfModel(ls.model, null),
        ended: end === null ? DASH : (ls.endedAt ? "ended " : "last active ") + F.ago(end, now),
        totals: { cost: F.isNum(ls.cost) ? m(F.usd(ls.cost) + " est.") : m(DASH, WHY.cost), costTip: F.EST_TIP,
            tokens: tokens > 0 ? F.tok(tokens) : DASH, calls: F.isNum(ls.calls) ? String(Math.round(ls.calls)) : DASH,
            tools: F.isNum(ls.tools) ? String(Math.round(ls.tools)) : DASH, avgLat: m(DASH, WHY.avgLat),
            agents: "", subagents: "", model: ls.model || DASH }
    }
}
