.pragma library
.import "P8LiveFormat.js" as F

// Pure model for the AI Usage view. Input: `ai_usage().local.usage` (core/src/services/ai_usage/local/usage.rs).
// Every bucket is a session-START cohort. All filtering/aggregation runs here, memoised per
// (payload object, filter), so changing a filter never needs IPC.

var DAYS = 90
var RANGES = ["24h", "7d", "30d", "90d"]
var RANGE_LABEL = { "24h": "Past 24h", "7d": "7 days", "30d": "30 days", "90d": "90 days" }
var PROVIDER_LABEL = { claude: "Claude", codex: "Codex", antigravity: "Antigravity", openrouter: "OpenRouter", other: "Other" }
var PROVIDER_ORDER = ["claude", "codex", "antigravity", "openrouter", "other"]
var ENV_LABEL = { hermes: "Hermes", desktop: "Desktop", cli: "CLI", ide: "IDE", vscode: "VS Code" }
var ENV_ORDER = ["hermes", "desktop", "cli", "ide", "vscode"]
var MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

function num(v) { return typeof v === "number" && isFinite(v) ? v : 0 }
function nn(v) { return typeof v === "number" && isFinite(v) ? v : null }
// Fixtures handed in through QML properties arrive as array-likes, not real Arrays.
function isList(v) { return Array.isArray(v) || (v !== null && typeof v === "object" && typeof v.length === "number") }
function arr(v) { return Array.isArray(v) ? v : isList(v) ? Array.prototype.slice.call(v) : [] }
function obj(v) { return v && typeof v === "object" && !isList(v) ? v : {} }

function providerLabel(k) { return PROVIDER_LABEL[k] || "Other" }
function envLabel(k) { return ENV_LABEL[k] || k }

// ---- payload normalisation (memoised on the payload object) ------------------------------------
var _src = null, _norm = null, _views = {}, _viewCount = 0

function usageOf(payload) {
    var local = obj(obj(payload).local)
    if (local.available === false) return null
    var u = local.usage
    return u && typeof u === "object" && arr(u.days).length > 0 ? u : null
}

function normalized(usage) {
    if (_src === usage && _norm) return _norm
    var daily = arr(usage.daily), hourly = arr(usage.hourly)
    var envs = {}, provs = {}
    daily.concat(hourly).forEach(function (r) { envs[r.env] = true; provs[r.provider] = true })
    _src = usage
    _views = {}
    _viewCount = 0
    _norm = {
        usage: usage, hours: arr(usage.hours), days: arr(usage.days), hourly: hourly, daily: daily,
        sessions: arr(usage.sessions), envs: envs, provs: provs
    }
    return _norm
}

/** Dropdown options present in the data: [{value,label}] (the caller prepends "All"). */
function envOptions(payload) {
    var u = usageOf(payload)
    if (!u) return []
    var n = normalized(u)
    return ENV_ORDER.filter(function (k) { return n.envs[k] }).concat(Object.keys(n.envs).filter(function (k) { return ENV_ORDER.indexOf(k) < 0 }))
        .map(function (k) { return { value: k, label: envLabel(k) } })
}
function providerOptions(payload) {
    var u = usageOf(payload)
    if (!u) return []
    var n = normalized(u)
    return PROVIDER_ORDER.filter(function (k) { return n.provs[k] }).map(function (k) { return { value: k, label: providerLabel(k) } })
}

// ---- accumulation ------------------------------------------------------------------------------
function acc() {
    return { input: 0, cacheRead: 0, cacheWrite: 0, output: 0, calls: 0, sessions: 0, cost: null, priced: 0, included: 0,
        savings: null, cachedUnpriced: 0 }
}
// `perModel` selects the per-model session counts (model rows); otherwise the distinct counts, which sum without
// double counting multi-model sessions. Fixtures without the model* fields fall back to the plain ones.
function add(a, r, perModel) {
    a.input += num(r.input); a.cacheRead += num(r.cacheRead); a.cacheWrite += num(r.cacheWrite); a.output += num(r.output)
    a.calls += num(r.calls)
    a.sessions += num(perModel && r.modelSessions !== undefined ? r.modelSessions : r.sessions)
    a.priced += num(perModel && r.modelPriced !== undefined ? r.modelPriced : r.priced)
    a.included += num(perModel && r.modelIncluded !== undefined ? r.modelIncluded : r.included)
    if (nn(r.costUsd) !== null) a.cost = (a.cost === null ? 0 : a.cost) + r.costUsd
    if (nn(r.cacheSavingsUsd) !== null) a.savings = (a.savings === null ? 0 : a.savings) + r.cacheSavingsUsd
    else if (num(r.cacheRead) > 0) a.cachedUnpriced++
}
/** Derived fields shared by every aggregate. Cost null = nothing priced (never 0); "included" when only plan sessions. */
function finish(a) {
    a.prompt = a.input + a.cacheRead + a.cacheWrite
    a.tokens = a.prompt + a.output
    a.uncached = a.input + a.cacheWrite
    a.unpriced = Math.max(0, a.sessions - a.priced - a.included)
    a.costPartial = a.cost !== null && a.unpriced > 0
    a.onlyIncluded = a.cost === null && a.included > 0 && a.unpriced === 0
    a.savingsPartial = a.savings !== null && a.cachedUnpriced > 0
    a.cacheHit = a.prompt > 0 ? a.cacheRead / a.prompt : null
    return a
}
function pass(r, f) {
    return (f.env === "all" || r.env === f.env) && (f.provider === "all" || r.provider === f.provider)
}

/** Descending by the active metric (cost, then tokens as the tie-break; tokens, then cost). */
function byMetric(metric) {
    return function (x, y) {
        var c = (y.a.cost || 0) - (x.a.cost || 0), t = y.a.tokens - x.a.tokens
        return metric === "tokens" ? t || c : c || t
    }
}

function pctChange(cur, prev) { return cur === null || prev === null || prev <= 0 ? null : (cur - prev) / prev * 100 }

function pad2(v) { return v < 10 ? "0" + v : String(v) }
function dayLabel(date) { return MONTHS[Number(date.slice(5, 7)) - 1] + " " + Number(date.slice(8, 10)) }
function hourLabel(startS) { return pad2(new Date(startS * 1000).getHours()) + ":00" }

// ---- the projection ----------------------------------------------------------------------------
/** filter: {env:"all"|…, provider:"all"|…, range:"24h"|"7d"|"30d"|"90d", metric:"cost"|"tokens"}. Returns null with no usable payload. */
function view(payload, filter) {
    var u = usageOf(payload)
    if (!u) return null
    var n = normalized(u)
    var f = { env: filter && filter.env || "all", provider: filter && filter.provider || "all", range: filter && filter.range || "7d",
        metric: filter && filter.metric === "tokens" ? "tokens" : "cost" }
    if (RANGES.indexOf(f.range) < 0) f.range = "7d"
    var key = f.env + "|" + f.provider + "|" + f.range + "|" + f.metric
    if (_views[key]) return _views[key]

    var hourlyMode = f.range === "24h"
    var N = hourlyMode ? 24 : Number(f.range.slice(0, -1))
    var lo = hourlyMode ? 0 : DAYS - N
    var src = hourlyMode ? n.hourly : n.daily
    var rows = src.filter(function (r) { return r.b >= lo && pass(r, f) })

    // buckets (chart + Day tab)
    var buckets = []
    for (var i = 0; i < N; i++) {
        var b = lo + i
        var meta = hourlyMode ? n.hours[b] : n.days[b]
        var ts = hourlyMode ? num(meta) : num(meta && meta.startS)
        buckets.push({ b: b, ts: ts, label: hourlyMode ? hourLabel(ts) : (meta && meta.date ? dayLabel(meta.date) : ""),
            date: hourlyMode ? "" : (meta && meta.date || ""), total: acc(), parts: {} })
    }
    var total = acc(), byProv = {}, byModel = {}
    rows.forEach(function (r) {
        var bk = buckets[r.b - lo]
        if (!bk) return
        add(bk.total, r)
        var p = bk.parts[r.provider] || (bk.parts[r.provider] = acc())
        add(p, r)
        add(total, r)
        add(byProv[r.provider] || (byProv[r.provider] = acc()), r)
        var mk = r.provider + "|" + r.model
        var m = byModel[mk] || (byModel[mk] = { model: r.model, provider: r.provider, a: acc() })
        add(m.a, r, true)
    })
    buckets.forEach(function (bk) { finish(bk.total); Object.keys(bk.parts).forEach(function (k) { finish(bk.parts[k]) }) })
    finish(total)

    var costSum = total.cost || 0, tokSum = total.tokens
    var providers = Object.keys(byProv).map(function (k) {
        var a = finish(byProv[k])
        return { key: k, label: providerLabel(k), a: a, shareCost: costSum > 0 && a.cost !== null ? a.cost / costSum : 0,
            shareTokens: tokSum > 0 ? a.tokens / tokSum : 0 }
    }).sort(byMetric(f.metric))
    var models = Object.keys(byModel).map(function (k) {
        var m = byModel[k], a = finish(m.a)
        return { model: m.model, provider: m.provider, a: a, shareCost: costSum > 0 && a.cost !== null ? a.cost / costSum : 0,
            shareTokens: tokSum > 0 ? a.tokens / tokSum : 0 }
    }).sort(byMetric(f.metric))

    // previous period for the 7d/30d deltas (daily rows only; 24h and 90d have none)
    var prev = null, delta = { cost: null, tokens: null }
    if (!hourlyMode && 2 * N <= DAYS) {
        var pa = acc()
        n.daily.forEach(function (r) { if (r.b >= DAYS - 2 * N && r.b < DAYS - N && pass(r, f)) add(pa, r) })
        prev = finish(pa)
        delta = { cost: pctChange(total.cost, prev.cost), tokens: pctChange(total.tokens, prev.tokens) }
    }

    // sessions in range (usage.sessions is capped; truncated flag is surfaced)
    var since = hourlyMode ? num(n.hours[0]) : num(n.days[lo] && n.days[lo].startS)
    var sessions = n.sessions.filter(function (s) { return num(s.startedAtS) >= since && pass(s, f) }).map(function (s) {
        return { title: s.title || "", project: s.project || "", env: s.env, envLabel: envLabel(s.env), provider: s.provider,
            model: s.model || "", source: s.source || "", cost: nn(s.costUsd), costPartial: s.costPartial === true, included: s.included === true, tokens: num(s.input) + num(s.cacheRead) + num(s.cacheWrite) + num(s.output),
            calls: num(s.calls), durationS: nn(s.durationS), startedAtS: num(s.startedAtS) }
    }).sort(function (x, y) { return y.startedAtS - x.startedAtS })

    // Activity heatmap: the last 13 weeks (90 days + one leading blank), always daily, filters applied.
    var heat = []
    var dayAcc = []
    for (var d = 0; d < DAYS; d++) dayAcc.push(acc())
    n.daily.forEach(function (r) { if (r.b >= 0 && r.b < DAYS && pass(r, f)) add(dayAcc[r.b], r) })
    var activeDays = 0, busiest = null, streak = 0, heatCost = 0, heatUnpriced = 0
    dayAcc.forEach(function (a, d2) {
        finish(a)
        var day = n.days[d2] || {}
        heat.push({ date: day.date || "", label: day.date ? dayLabel(day.date) : "", cost: a.cost, tokens: a.tokens, sessions: a.sessions })
        heatUnpriced += a.unpriced
        if (a.tokens > 0) activeDays++
        heatCost += a.cost || 0
        if (a.tokens > 0 && (!busiest || a.tokens > busiest.tokens)) busiest = heat[d2]
    })
    for (var s2 = DAYS - 1; s2 >= 0 && heat[s2].tokens > 0; s2--) streak++
    var maxHeatCost = 0, maxHeatTokens = 0
    heat.forEach(function (h) { maxHeatCost = Math.max(maxHeatCost, h.cost || 0); maxHeatTokens = Math.max(maxHeatTokens, h.tokens) })

    var out = {
        filter: f, range: f.range, hourly: hourlyMode, buckets: buckets, total: total, providers: providers, models: models,
        prev: prev, delta: delta, sessions: sessions, sessionsTruncated: u.sessionsTruncated === true,
        rowsTruncated: u.rowsTruncated === true, empty: rows.length === 0,
        heat: heat, heatSummary: { activeDays: activeDays, busiest: busiest, streak: streak, cost: heatCost, unpriced: heatUnpriced, costPartial: heatCost > 0 && heatUnpriced > 0,
            maxCost: maxHeatCost, maxTokens: maxHeatTokens },
        generatedAtS: num(u.generatedAtS), emptySessions: num(u.emptySessions)
    }
    if (_viewCount >= 24) { _views = {}; _viewCount = 0 }
    _views[key] = out
    _viewCount++
    return out
}

// ---- cost / token text -------------------------------------------------------------------------
/** Cost of an aggregate: "$1.20", "≥ $1.20" when some sessions are unpriced, "included", or "—". Never "$0.00" for unknown. */
function costText(a) {
    if (!a) return F.DASH
    if (a.cost !== null) return (a.costPartial ? "≥ " : "") + usd(a.cost)
    return a.onlyIncluded ? "included" : F.DASH
}
/** Money for the Usage page: thousands separators, cents under $100 (the Live formatter F.usd is left alone). */
function usd(n) {
    if (!F.isNum(n)) return F.DASH
    if (n >= 100) return "$" + n.toFixed(0).replace(/\B(?=(\d{3})+(?!\d))/g, ",")
    return "$" + n.toFixed(2)
}
/** Session list cost: "< $0.01" for sub-cent, "included", "≥" when partial, "—" when unknown. */
function sessionCostText(s) {
    if (s.cost === null || s.cost === undefined) return s.included ? "included" : F.DASH
    return (s.costPartial ? "≥ " : "") + (s.cost > 0 && s.cost < 0.01 ? "< $0.01" : usd(s.cost))
}
function valueText(a, metric) { return metric === "tokens" ? F.tok(a && a.tokens) : costText(a) }
function share(item, metric) { return metric === "tokens" ? item.shareTokens : item.shareCost }
function deltaText(pct) { return pct === null || pct === undefined ? "" : (pct >= 0 ? "▲ " : "▼ ") + Math.abs(pct).toFixed(0) + "%" }
function savingsText(a) { return a.savings === null ? F.DASH : usd(a.savings) }
function hitText(a) { return a.cacheHit === null ? F.DASH : (a.cacheHit * 100).toFixed(a.cacheHit >= 0.995 ? 1 : 0) + "%" }
function durText(s) { return s === null || s === undefined ? F.DASH : F.dur(s * 1000) }

/** Nice axis maximum + gridline step for a series peak. */
function niceMax(peak) {
    if (!(peak > 0)) return 1
    var mag = Math.pow(10, Math.floor(Math.log(peak) / Math.LN10)), f = peak / mag
    return (f <= 1 ? 1 : f <= 2 ? 2 : f <= 5 ? 5 : 10) * mag
}

// ---- limits (clock-driven, separate from `view` so a tick never rebuilds the aggregates) ------------
function windowSeconds(label) {
    if (/week/i.test(label)) return 604800
    if (/session/i.test(label) || /5\s*-?\s*h(our)?/i.test(label)) return 18000
    return null
}
function resetIn(resetsAtMs, nowMs) {
    if (!isFinite(resetsAtMs)) return F.DASH
    var m = Math.max(0, Math.ceil((resetsAtMs - nowMs) / 60000))
    return m >= 1440 ? Math.floor(m / 1440) + "d " + (Math.floor(m / 60) % 24) + "h" : m >= 60 ? Math.floor(m / 60) + "h " + (m % 60) + "m" : m + "m"
}
/** Windows grouped by provider: leftPct = 100 - used, elapsed = fraction of the window already past (null when unknown). */
function limits(payload, nowMs) {
    var account = obj(obj(payload).account)
    var rows = isList(account.accounts) ? arr(account.accounts).map(obj) : [account]
    var known = { anthropic: ["claude", "Claude"], "openai-codex": ["codex", "Codex"], antigravity: ["antigravity", "Antigravity"] }
    var ids = ["anthropic", "openai-codex", "antigravity"]
    rows.forEach(function (r) { if (typeof r.provider === "string" && ids.indexOf(r.provider) < 0 && arr(r.windows).length) ids.push(r.provider) })
    return ids.map(function (id) {
        var row = rows.filter(function (r) { return r.provider === id })[0] || {}
        var fam = known[id] || ["other", id]
        return { id: id, name: fam[1], family: fam[0], plan: typeof row.plan === "string" ? row.plan : "",
            windows: arr(row.windows).slice(0, 4).map(function (w) {
                w = obj(w)
                var label = typeof w.label === "string" ? w.label : "Window"
                var used = nn(w.used_percent), reset = Date.parse(w.resets_at), len = windowSeconds(label)
                var left = used === null ? null : Math.max(0, Math.min(100, 100 - used))
                var secs = (reset - nowMs) / 1000
                return { label: label, leftPct: left, usedPct: used, resetText: resetIn(reset, nowMs),
                    elapsed: len && isFinite(secs) ? Math.max(0, Math.min(1, 1 - secs / len)) : null }
            }) }
    })
}

/** Provider colours (concept: Antigravity periwinkle, Claude coral, Codex white/grey; OpenRouter is a muted orchid,
 *  a desaturated shift of the OpenRouter indigo so it stays apart from Antigravity). Null = derive a Theme grey. */
function providerColor(k, light) {
    return k === "claude" ? "#e88c72" : k === "antigravity" ? "#929eff" : k === "openrouter" ? "#b58ad6"
        : k === "codex" ? (light ? "#34343c" : "#f3f3f7") : null
}
