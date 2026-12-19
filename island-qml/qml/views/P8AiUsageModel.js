.pragma library
.import "P8LiveFormat.js" as F

// Pure model for the AI Usage view. Input: `ai_usage().local.usage` (core/src/services/ai_usage/local/usage.rs).
// Every bucket is a session-START cohort. All filtering/aggregation runs here, memoised per
// (payload object, filter), so changing a filter never needs IPC.

// The Activity heatmap always shows the last 90 days. `usage.days` may be shorter (young install) or longer (all
// history, CONTRACT-r3); day indices are positions in `usage.days`, oldest first, newest last.
var HEAT_DAYS = 90
var RANGES = ["24h", "7d", "30d", "90d", "all"]
var RANGE_LABEL = { "24h": "Past 24h", "7d": "7 days", "30d": "30 days", "90d": "90 days", "all": "All time" }
// All-time chart grain (documented in REPORT-ui): one bucket per day up to DAY_SPAN_MAX days of history, one per
// ISO week (Monday start) up to WEEK_SPAN_MAX days, one per calendar month beyond. Keeps the chart at <= ~120 points.
var DAY_SPAN_MAX = 120
var WEEK_SPAN_MAX = 730
var COVERAGE_ORDER = ["hermes", "codex", "antigravity", "claude-code"]
var SOURCE_LABEL = { hermes: "Hermes", codex: "Codex", antigravity: "Antigravity", "claude-code": "Claude Code" }
var PROVIDER_LABEL = { claude: "Claude", codex: "Codex", antigravity: "Antigravity", openrouter: "OpenRouter", other: "Other" }
var PROVIDER_ORDER = ["claude", "codex", "antigravity", "openrouter", "other"]
var PANEL_ORDER = ["claude", "antigravity", "codex"]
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
var _limitCache = []

function usageOf(payload) {
    var local = obj(obj(payload).local)
    if (local.available === false) return null
    var u = local.usage
    return u && typeof u === "object" && arr(u.days).length > 0 ? u : null
}

function normalized(usage, payload) {
    // Limits can be available even when local history is unavailable.
    if (!usage) {
        if (!payload || typeof payload !== "object") return normalizeAccounts(payload)
        // Keep the current and previous payload during a refresh without retaining older history.
        var cached = _limitCache.find(function (entry) { return entry.payload === payload })
        if (cached) return cached.groups
        var groups = normalizeAccounts(payload)
        _limitCache.unshift({ payload: payload, groups: groups })
        if (_limitCache.length > 2) _limitCache.pop()
        return groups
    }
    if (_src === usage && _norm) return _norm
    var daily = arr(usage.daily), hourly = arr(usage.hourly)
    var envs = {}, provs = {}
    daily.concat(hourly).forEach(function (r) { envs[r.env] = true; provs[r.provider] = true })
    _src = usage
    _views = {}
    _viewCount = 0
    _norm = {
        usage: usage, hours: arr(usage.hours), days: arr(usage.days), hourly: hourly, daily: daily,
        sessions: arr(usage.sessions), envs: envs, provs: provs,
        projects: arr(usage.projects), hourlyProjects: arr(usage.hourlyProjects)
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
        modelSessions: 0, modelPriced: 0, modelIncluded: 0,
        reasoning: 0, subagents: 0, messages: 0, tools: 0, workSessions: 0, savings: null, cachedUnpriced: 0 }
}
// `perModel` selects the per-model session counts (model rows); otherwise the distinct counts, which sum without
// double counting multi-model sessions. Fixtures without the model* fields fall back to the plain ones.
function add(a, r, perModel) {
    a.input += num(r.input); a.cacheRead += num(r.cacheRead); a.cacheWrite += num(r.cacheWrite); a.output += num(r.output)
    a.calls += num(r.calls)
    a.reasoning += num(r.reasoning)
    a.subagents += num(r.subagents)
    a.messages += num(r.messages)
    a.tools += num(r.tools)
    a.workSessions += num(r.workSessions)
    a.modelSessions += num(r.modelSessions !== undefined ? r.modelSessions : r.sessions)
    a.modelPriced += num(r.modelPriced !== undefined ? r.modelPriced : r.priced)
    a.modelIncluded += num(r.modelIncluded !== undefined ? r.modelIncluded : r.included)
    a.sessions += num(perModel && r.modelSessions !== undefined ? r.modelSessions : r.sessions)
    a.priced += num(perModel && r.modelPriced !== undefined ? r.modelPriced : r.priced)
    a.included += num(perModel && r.modelIncluded !== undefined ? r.modelIncluded : r.included)
    if (nn(r.costUsd) !== null) a.cost = (a.cost === null ? 0 : a.cost) + r.costUsd
    if (nn(r.cacheSavingsUsd) !== null) a.savings = (a.savings === null ? 0 : a.savings) + r.cacheSavingsUsd
    else if (nn(r.cachedUnpriced) === null && num(r.cacheRead) > 0) a.cachedUnpriced++
    if (nn(r.cachedUnpriced) !== null) a.cachedUnpriced += num(r.cachedUnpriced)
}
/** Derived fields shared by every aggregate. Cost null = nothing priced (never 0); "included" when only plan sessions. */
function finish(a) {
    a.prompt = a.input + a.cacheRead + a.cacheWrite
    a.tokens = a.prompt + a.output
    a.uncached = a.input + a.cacheWrite
    a.unpriced = Math.max(0, a.sessions - a.priced - a.included)
    a.modelUnpriced = Math.max(0, a.modelSessions - a.modelPriced - a.modelIncluded)
    a.costPartial = a.cost !== null && (a.unpriced > 0 || a.modelUnpriced > 0)
    a.onlyIncluded = a.cost === null && a.included > 0 && a.unpriced === 0
    a.savingsPartial = a.savings !== null && a.cachedUnpriced > 0
    a.cacheHit = a.prompt > 0 ? a.cacheRead / a.prompt : null
    a.workKnown = a.workSessions > 0
    a.workPartial = a.workKnown && a.workSessions < a.sessions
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
function isDate(s) { return typeof s === "string" && /^\d{4}-\d{2}-\d{2}$/.test(s) }
/** "YYYY-MM-DD" shifted by k days (UTC arithmetic, so DST never moves the date). */
function addDays(date, k) {
    var t = new Date(Date.UTC(Number(date.slice(0, 4)), Number(date.slice(5, 7)) - 1, Number(date.slice(8, 10)) + k))
    return t.getUTCFullYear() + "-" + pad2(t.getUTCMonth() + 1) + "-" + pad2(t.getUTCDate())
}
function weekday(date) { return new Date(Date.UTC(Number(date.slice(0, 4)), Number(date.slice(5, 7)) - 1, Number(date.slice(8, 10)))).getUTCDay() }
/** Chart grain for a day range spanning `span` days: "day" | "week" | "month". */
function grainFor(span) { return span <= DAY_SPAN_MAX ? "day" : span <= WEEK_SPAN_MAX ? "week" : "month" }
/** Group key of a date for a grain: the date itself, the Monday of its ISO week, or "YYYY-MM". */
function groupKey(date, grain) {
    if (grain === "month") return date.slice(0, 7)
    if (grain === "week") return addDays(date, -((weekday(date) + 6) % 7))
    return date
}
/** Day metadata for index b; indices before the first recorded day are synthesised (young installs, 90d heatmap). */
function dayAt(n, b) {
    if (b >= 0 && b < n.days.length) return n.days[b]
    var first = n.days[0] || {}
    if (!isDate(first.date)) return { date: "", startS: 0 }
    return { date: addDays(first.date, b), startS: num(first.startS) + b * 86400 }
}
/** "Oct 1" in the payload's newest year, "Oct 1, 2025" otherwise. */
function dateText(date, refYear) {
    if (!isDate(date)) return ""
    return dayLabel(date) + (refYear && date.slice(0, 4) !== refYear ? ", " + date.slice(0, 4) : "")
}

/** One muted line for "All time": "Since Oct 1 · Claude Code since Nov 13 · Monolith keeps all of it from Dec 16 on". "" when the payload carries
 *  no usable `coverage` (pre-r3 cores), so the caller can hide the line. Sources that were not found are left out. */
function coverageText(payload) {
    var u = usageOf(payload)
    if (!u) return ""
    var cov = obj(u.coverage), days = arr(u.days)
    var last = days.length ? obj(days[days.length - 1]).date : ""
    var refYear = isDate(last) ? last.slice(0, 4) : ""
    var keys = COVERAGE_ORDER.concat(Object.keys(cov).filter(function (k) { return COVERAGE_ORDER.indexOf(k) < 0 }).sort())
    var found = keys.map(function (k) { var c = obj(cov[k]); return { key: k, first: isDate(c.firstDay) ? c.firstDay : "", note: typeof c.note === "string" ? c.note.trim() : "" } })
        .filter(function (c) { return c.first !== "" })
    if (!found.length) return ""
    // "monolith" is when Monolith's own ledger started recording, not a data source: it closes the line.
    var kept = found.filter(function (c) { return c.key === "monolith" })[0]
    found = found.filter(function (c) { return c.key !== "monolith" })
    if (!found.length) return ""
    var earliest = found.reduce(function (m, c) { return c.first < m ? c.first : m }, found[0].first)
    var parts = ["Since " + dateText(earliest, refYear)]
    found.forEach(function (c) {
        if (c.first === earliest && c.note === "") return
        var label = SOURCE_LABEL[c.key] || c.key
        // "Claude Code keeps ~30 days of logs" -> "keeps ~30 days of logs" once the label already leads the clause
        var note = c.note.indexOf(label + " ") === 0 ? c.note.slice(label.length + 1) : c.note
        parts.push(label + " since " + dateText(c.first, refYear) + (note ? " (" + note + ")" : ""))
    })
    if (kept) parts.push("Monolith keeps all of it from " + dateText(kept.first, refYear) + " on")
    return parts.join(" · ")
}

function sessionRow(s) {
    var id = typeof s.id === "string" && s.id ? s.id : null
    var start = num(s.startedAtS), title = s.title || ""
    var cost = nn(s.costUsd), calls = num(s.calls)
    var input = num(s.input), output = num(s.output), cacheRead = num(s.cacheRead), cacheWrite = num(s.cacheWrite)
    var prompt = input + cacheRead + cacheWrite
    // Resume IDs are scoped to a source. Keep the drawer on the same session
    // when equal IDs from different sources swap positions during a refresh.
    var key = id || start + "|" + title
    return { key: s.source ? s.source + "|" + key : key, id: id, title: title, project: s.project || "",
        env: s.env, envLabel: envLabel(s.env), provider: s.provider, model: s.model || "", source: s.source || "",
        cost: cost, costPartial: s.costPartial === true, included: s.included === true,
        tokens: prompt + output, input: input, output: output, cacheRead: cacheRead, cacheWrite: cacheWrite,
        reasoning: num(s.reasoning), cacheSavings: nn(s.cacheSavingsUsd), cacheHit: prompt > 0 ? cacheRead / prompt : null,
        calls: calls, costPerCall: cost !== null && calls > 0 ? cost / calls : null,
        durationS: nn(s.durationS), startedAtS: start, models: arr(s.models),
        subagent: s.subagent === true, messages: nn(s.messages), tools: nn(s.tools) }
}

function sessionSummary(sessions, total, usage) {
    var priced = sessions.filter(function (s) { return s.cost !== null }).sort(function (a, b) { return b.cost - a.cost })
    var durations = sessions.filter(function (s) { return s.durationS !== null })
    var active = durations.length ? durations.reduce(function (sum, s) { return sum + s.durationS }, 0) : null
    var mid = Math.floor(priced.length / 2)
    var median = priced.length ? (priced[mid].cost + priced[Math.floor((priced.length - 1) / 2)].cost) / 2 : null
    var costPerCall = total.cost !== null && total.calls > 0 ? total.cost / total.calls : null
    return { count: sessions.length,
        avgCost: priced.length ? priced.reduce(function (sum, s) { return sum + s.cost }, 0) / priced.length : null,
        medianCost: median, maxCost: priced.length ? priced[0].cost : null, priciest: priced[0] || null,
        avgDurationS: durations.length ? active / durations.length : null, totalActiveS: active,
        costPerCall: costPerCall, costPerCallPartial: costPerCall !== null && total.costPartial,
        callsPerSession: total.sessions > 0 ? total.calls / total.sessions : null,
        priced: total.priced, included: total.included, unpriced: total.unpriced, empty: nn(usage.emptySessions),
        subagents: total.subagents, truncated: usage.sessionsTruncated === true }
}

// ---- the projection ----------------------------------------------------------------------------
/** filter: {env:"all"|…, provider:"all"|…, range:"24h"|"7d"|"30d"|"90d"|"all", metric:"cost"|"tokens"}. Returns null with no usable payload.
 *  Buckets carry `label` (tooltip / Day tab: "Oct 6", "Week of Oct 6", "Oct 2025") and `axis` (short x label). */
function view(payload, filter) {
    var u = usageOf(payload)
    if (!u) return null
    var n = normalized(u)
    var f = { env: filter && filter.env || "all", provider: filter && filter.provider || "all", range: filter && filter.range || "7d",
        metric: filter && filter.metric === "tokens" ? "tokens" : "cost" }
    if (RANGES.indexOf(f.range) < 0) f.range = "7d"
    var key = f.env + "|" + f.provider + "|" + f.range + "|" + f.metric
    if (_views[key]) return _views[key]

    var D = n.days.length
    var hourlyMode = f.range === "24h", allMode = f.range === "all"
    // N = days (or hours) in range; lo = first day index. Fixed ranges reach before day 0 on young installs (synthesised days).
    var N = hourlyMode ? 24 : allMode ? D : Number(f.range.slice(0, -1))
    var lo = hourlyMode ? 0 : D - N
    var grain = hourlyMode ? "hour" : allMode ? grainFor(D) : "day"
    var src = hourlyMode ? n.hourly : n.daily
    var rows = src.filter(function (r) { return r.b >= lo && r.b < (hourlyMode ? 24 : D) && pass(r, f) })

    // buckets (chart + Day tab); `slot[i]` maps hour/day offset i to its bucket (several days share one at week/month grain)
    var buckets = [], slot = []
    for (var i = 0; i < N; i++) {
        var b = lo + i
        if (hourlyMode) {
            var hs = num(n.hours[b])
            buckets.push({ b: b, ts: hs, label: hourLabel(hs), date: "", total: acc(), parts: {} })
            slot.push(buckets[buckets.length - 1])
            continue
        }
        var meta = dayAt(n, b), date = meta.date || ""
        var gk = grain === "day" || !date ? date + "#" + i : groupKey(date, grain)
        var last = buckets[buckets.length - 1]
        if (!last || last.key !== gk) {
            last = { key: gk, b: b, ts: num(meta.startS), date: date, grain: grain, total: acc(), parts: {},
                label: !date ? "" : grain === "month" ? MONTHS[Number(date.slice(5, 7)) - 1] + " " + date.slice(0, 4)
                    : grain === "week" ? "Week of " + dayLabel(gk) : dayLabel(date),
                axis: !date ? "" : grain === "month" ? MONTHS[Number(date.slice(5, 7)) - 1] + " '" + date.slice(2, 4)
                    : grain === "week" ? dayLabel(gk) : dayLabel(date) }
            buckets.push(last)
        }
        slot.push(last)
    }
    var total = acc(), byProv = {}, byModel = {}
    var rangeTotals = u.rowsTruncated === true ? obj(u.rangeTotals) : null
    var exactRows = rangeTotals && isList(rangeTotals[f.range]) ? arr(rangeTotals[f.range]).filter(function (r) { return pass(r, f) }) : null
    var hasExactRangeTotals = exactRows !== null
    if (hasExactRangeTotals) {
        exactRows.forEach(function (r) {
            add(total, r)
            var provider = byProv[r.provider] || (byProv[r.provider] = acc())
            add(provider, r)
            if (nn(r.input) === null || nn(r.cacheRead) === null || nn(r.cacheWrite) === null || nn(r.output) === null)
                provider.missingTokens = true
            if (nn(r.calls) === null) provider.missingCalls = true
            if (nn(r.sessions) === null) provider.missingSessions = true
        })
    }
    rows.forEach(function (r) {
        var bk = slot[r.b - lo]
        if (!bk) return
        add(bk.total, r)
        var p = bk.parts[r.provider] || (bk.parts[r.provider] = acc())
        add(p, r)
        if (!hasExactRangeTotals) {
            add(total, r)
            var provider = byProv[r.provider] || (byProv[r.provider] = acc())
            add(provider, r)
            // add() tolerates sparse old rows. A panel must never present an incomplete sum as a measured zero.
            if (nn(r.input) === null || nn(r.cacheRead) === null || nn(r.cacheWrite) === null || nn(r.output) === null)
                provider.missingTokens = true
            if (nn(r.calls) === null) provider.missingCalls = true
            if (nn(r.sessions) === null) provider.missingSessions = true
        }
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
    var byProject = Object.create(null)
    var projectRows = hourlyMode ? n.hourlyProjects : n.projects
    projectRows.forEach(function (r) {
        if (r.b < lo || r.b >= (hourlyMode ? 24 : D) || !pass(r, f)) return
        var project = r.project || ""
        add(byProject[project] || (byProject[project] = acc()), r)
    })
    var projects = Object.keys(byProject).map(function (k) {
        var a = finish(byProject[k])
        return { key: k, project: k, label: k || "No project", a: a,
            shareCost: costSum > 0 && a.cost !== null ? a.cost / costSum : 0,
            shareTokens: tokSum > 0 ? a.tokens / tokSum : 0 }
    }).sort(byMetric(f.metric))

    // Previous period for the delta: only when it lies entirely inside recorded history (never for 24h or All time).
    var prev = null, delta = { cost: null, tokens: null }
    var prevKey = f.range === "7d" ? "prev7d" : f.range === "30d" ? "prev30d" : ""
    if (hasExactRangeTotals && prevKey && isList(rangeTotals[prevKey])) {
        var paExact = acc()
        arr(rangeTotals[prevKey]).forEach(function (r) { if (pass(r, f)) add(paExact, r) })
        prev = finish(paExact)
        delta = { cost: pctChange(total.cost, prev.cost), tokens: pctChange(total.tokens, prev.tokens) }
    } else if (!hourlyMode && !allMode && 2 * N <= D) {
        var pa = acc()
        n.daily.forEach(function (r) { if (r.b >= D - 2 * N && r.b < D - N && pass(r, f)) add(pa, r) })
        prev = finish(pa)
        delta = { cost: pctChange(total.cost, prev.cost), tokens: pctChange(total.tokens, prev.tokens) }
    }

    // sessions in range (usage.sessions is capped; truncated flag is surfaced); All time keeps every listed session
    var since = hourlyMode ? num(n.hours[0]) : allMode ? -Infinity : num(dayAt(n, lo).startS)
    var sessions = n.sessions.filter(function (s) { return num(s.startedAtS) >= since && pass(s, f) })
        .map(sessionRow).sort(function (x, y) { return y.startedAtS - x.startedAtS })

    // Activity heatmap: the last 13 weeks (90 days + one leading blank), always daily, filters applied, whatever the range.
    var heat = []
    var dayAcc = [], h0 = D - HEAT_DAYS
    for (var d = 0; d < HEAT_DAYS; d++) dayAcc.push(acc())
    n.daily.forEach(function (r) { if (r.b >= h0 && r.b < D && pass(r, f)) add(dayAcc[r.b - h0], r) })
    var activeDays = 0, busiest = null, streak = 0, heatCost = 0, heatUnpriced = 0, heatModelUnpriced = 0
    dayAcc.forEach(function (a, d2) {
        finish(a)
        var day = dayAt(n, h0 + d2)
        heat.push({ date: day.date || "", label: day.date ? dayLabel(day.date) : "", cost: a.cost, tokens: a.tokens, sessions: a.sessions })
        heatUnpriced += a.unpriced
        heatModelUnpriced += a.modelUnpriced
        if (a.tokens > 0) activeDays++
        heatCost += a.cost || 0
        if (a.tokens > 0 && (!busiest || a.tokens > busiest.tokens)) busiest = heat[d2]
    })
    for (var s2 = HEAT_DAYS - 1; s2 >= 0 && heat[s2].tokens > 0; s2--) streak++
    var maxHeatCost = 0, maxHeatTokens = 0
    heat.forEach(function (h) { maxHeatCost = Math.max(maxHeatCost, h.cost || 0); maxHeatTokens = Math.max(maxHeatTokens, h.tokens) })

    var out = {
        filter: f, range: f.range, hourly: hourlyMode, grain: grain, buckets: buckets, total: total, providers: providers, models: models,
        prev: prev, delta: delta, sessions: sessions, sessionsTruncated: u.sessionsTruncated === true,
        sessionStats: sessionSummary(sessions, total, u), projects: projects,
        projectsTruncated: u.projectRowsTruncated === true,
        rowsTruncated: u.rowsTruncated === true, hasExactRangeTotals: hasExactRangeTotals, empty: rows.length === 0 && !hasExactRangeTotals,
        heat: heat, heatSummary: { activeDays: activeDays, busiest: busiest, streak: streak, cost: heatCost, unpriced: heatUnpriced, costPartial: heatCost > 0 && (heatUnpriced > 0 || heatModelUnpriced > 0),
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
function medianRatioText(session, stats) {
    return session && nn(session.cost) !== null && stats && stats.medianCost > 0
        ? (session.cost / stats.medianCost).toFixed(1) + "× median" : ""
}
function workText(a, field) { return a && a.workKnown && nn(a[field]) !== null ? String(a[field]) : F.DASH }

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
function normalizeAccounts(payload) {
    var account = obj(obj(payload).account)
    var rows = isList(account.accounts) ? arr(account.accounts).map(obj) : [account]
    var known = { anthropic: ["claude", "Claude"], "openai-codex": ["codex", "Codex"], antigravity: ["antigravity", "Antigravity"] }
    var ids = ["anthropic", "openai-codex", "antigravity"]
    rows.forEach(function (r) { if (typeof r.provider === "string" && ids.indexOf(r.provider) < 0 && arr(r.windows).length) ids.push(r.provider) })
    return ids.map(function (id) {
        var row = rows.filter(function (r) { return r.provider === id })[0] || {}
        var fam = known[id] || ["other", id]
        return { id: id, name: fam[1], family: fam[0], plan: typeof row.plan === "string" ? row.plan : "",
            windows: arr(row.windows).map(function (w) {
                w = obj(w)
                var label = typeof w.label === "string" && w.label.trim() ? w.label.trim() : "Window"
                var detail = typeof w.detail === "string" ? w.detail.trim() : ""
                var used = nn(w.used_percent), resetsAt = w.resets_at
                var reset = typeof resetsAt === "string" ? Date.parse(resetsAt) : NaN
                var len = windowSeconds(label)
                var left = used === null ? null : Math.max(0, Math.min(100, 100 - used))
                // Antigravity repeats the same window names for each model group.
                return { label: detail ? detail + " · " + label : label, detail: detail, window: label,
                    leftPct: left, usedPct: used, resetMs: isFinite(reset) ? reset : null, lenS: len }
            }) }
    })
}

/** Windows grouped by provider: leftPct = 100 - used, elapsed = fraction of the window already past (null when unknown). */
function limits(payload, nowMs) {
    return normalized(null, payload).map(function (group) {
        var windows = group.windows.map(function (w) {
            var reset = w.resetMs === null ? NaN : w.resetMs
            var secs = (reset - nowMs) / 1000
            return Object.assign({}, w, { resetText: resetIn(reset, nowMs), expired: secs <= 0,
                elapsed: w.lenS && isFinite(secs) ? Math.max(0, Math.min(1, 1 - secs / w.lenS)) : null })
        })
        return Object.assign({}, group, { windows: windows })
    })
}

// Compare the same cohort for all three panels, even while the chart is narrowed to one provider.
// Reuse view's cached provider aggregates, never the capped session list or per-model counts.
function providerSummaries(payload, filter, groups) {
    var v = view(payload, { range: filter.range, env: filter.env, metric: filter.metric })
    return PANEL_ORDER.map(function (key) {
        var p = v && v.providers.find(function (item) { return item.key === key })
        var a = p && (!v.rowsTruncated || v.hasExactRangeTotals) ? p.a : null
        var group = groups.find(function (item) { return item.family === key })
        return { key: key, name: providerLabel(key), accountId: group ? group.id : "", plan: group ? group.plan : "", windows: group ? group.windows : [],
            tokens: a && !a.missingTokens ? a.tokens : null,
            calls: a && !a.missingCalls ? a.calls : null,
            sessions: a && !a.missingSessions ? a.sessions : null }
    })
}

function remainingText(left) {
    if (nn(left) === null) return F.DASH
    if (left > 0 && left < 1) return "<1%"
    if (left < 100 && left > 99) return ">99%"
    return Math.round(left) + "%"
}

// ---- pace (replaces the round-1 "5-hour windows" chart) ----------------------------------------------
// A straight-line projection from the official window figures: used% so far / elapsed fraction = used% at reset.
// Below PACE_MIN_ELAPSED of a window the projection is noise, so it says so instead of guessing.
var PACE_MIN_ELAPSED = 0.1
/** {state, text, detail}: state "reset" (window over), "out" (limit hit), "over" (runs out before reset), "ok", "early", or "unknown". */
function pace(w, nowMs) {
    w = obj(w)
    var used = nn(w.usedPct), el = nn(w.elapsed), len = nn(w.lenS)
    if (used === null || el === null || len === null) return { state: "unknown", text: F.DASH, detail: "" }
    var detail = Math.round(used) + "% used · " + Math.round(el * 100) + "% of window gone"
    // The reset time has passed: the provider's figures describe a window that is already over.
    if (el >= 1) return { state: "reset", text: "window reset · awaiting new figures", detail: detail }
    if (used >= 100) return { state: "out", text: "limit reached · resets in " + w.resetText, detail: detail }
    if (el < PACE_MIN_ELAPSED) return { state: "early", text: "too early to project", detail: detail }
    var projected = used / el
    if (projected <= 100) return { state: "ok", text: "\u2248 " + Math.round(projected) + "% at reset", detail: detail }
    // at the current rate (used% per second) the remaining quota lasts (100 - used) / rate seconds
    var outS = (100 - used) / (used / (el * len))
    return { state: "over", text: "runs out in ~" + resetIn(nowMs + outS * 1000, nowMs) + " · resets in " + w.resetText, detail: detail }
}
/** Flat pace rows for the live windows that have a clock (finished windows are left out): [{key, family, name, label, state, text, detail}]. */
function paceRows(groups, nowMs) {
    var out = []
    arr(groups).forEach(function (g) {
        arr(g.windows).forEach(function (w) {
            if (w.elapsed === null || w.elapsed === undefined || w.usedPct === null || w.usedPct === undefined) return
            var p = pace(w, nowMs)
            if (p.state === "reset") return
            out.push({ key: g.id + "|" + w.label, family: g.family, name: g.name, label: w.label, state: p.state, text: p.text, detail: p.detail })
        })
    })
    return out
}

/** Provider colours (concept: Antigravity periwinkle, Claude coral, Codex white/grey; OpenRouter is a muted orchid,
 *  a desaturated shift of the OpenRouter indigo so it stays apart from Antigravity). Null = derive a Theme grey. */
function providerColor(k, light) {
    return k === "claude" ? "#e88c72" : k === "antigravity" ? "#929eff" : k === "openrouter" ? "#b58ad6"
        : k === "codex" ? (light ? "#34343c" : "#f3f3f7") : null
}
