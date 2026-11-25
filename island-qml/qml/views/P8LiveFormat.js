.pragma library
// Presentation helpers shared by P8AgentLive and P8ClaudeCode. Ports of AgentLiveParts.tsx (number formatting,
// status text), AgentLiveUsage.tsx (hCost) and ClaudeCodeCard.tsx (vsCost, vsStatusText, delta). Pure, no Theme.

var NBSP = "\u00a0"
var DASH = "\u2014"
// review M6: every API-equivalent $ figure is an estimate, never money spent
var EST_TIP = "Hermes list-price estimate; subscription \u2014 not money spent"
var VS_EST_TIP = "Claude Code list-price estimate from its transcripts; subscription \u2014 not money spent"
var VS_EST_OUT = "incl. estimated subagent output (Claude Code writes subagent usage before the reply ends)"
var API_EQUIV_NOTE = "$ = API-equivalent (informational \u2014 subscription)"

// AI palette from ai-stats.css (.ai-dashboard) and agent-live.css; these are literals in the CSS, not theme tokens.
var CLAUDE = "#d97757", CODEX = "#7b93f0", AMBER = "#f5a400"
var GREEN = "#5fbf7f", RED = "#ef5b5b", GOLD = "#e2b25a", PURPLE = "#b08cf0", BLUE = "#6c8fb3"

var STATUS_TEXT = { idle: "idle", thinking: "thinking", tool: "running tool", waiting: "waiting for you",
    compacting: "compacting", error: "error", running: "running", done: "done" }

function isNum(x) { return typeof x === "number" && isFinite(x) }

function tok(n) {
    if (!isNum(n)) return DASH
    if (n >= 1e9) return (n / 1e9).toFixed(2) + "B"
    if (n >= 1e6) return (n / 1e6).toFixed(n >= 1e8 ? 0 : 2) + "M"
    if (n >= 1e4) return (n / 1e3).toFixed(0) + "k"
    if (n >= 1e3) return (n / 1e3).toFixed(1) + "k"
    return String(Math.round(n))
}
function usd(n) {
    if (!isNum(n)) return DASH
    if (n >= 100) return "$" + n.toFixed(0)
    if (n >= 10) return "$" + n.toFixed(1)
    return "$" + n.toFixed(2)
}
function pct(n, d) { return isNum(n) ? n.toFixed(d || 0) + NBSP + "%" : DASH }
function dur(ms) {
    if (!isNum(ms) || ms < 0) return DASH
    if (ms < 1000) return Math.round(ms) + NBSP + "ms"
    var s = Math.round(ms / 1000)
    if (s < 60) return s + NBSP + "s"
    var m = Math.floor(s / 60)
    if (m < 60) return m + "m " + String(s % 60).padStart(2, "0") + "s"
    var h = Math.floor(m / 60)
    if (h < 48) return h + "h " + String(m % 60).padStart(2, "0") + "m"
    return Math.floor(h / 24) + "d " + (h % 24) + "h"
}
// latency figures keep their precision (TTFB 1150 ms must not read "1 s", QA nit 2)
function msFine(ms) {
    return !isNum(ms) || ms < 0 ? DASH : ms < 10000 ? Math.round(ms) + NBSP + "ms" : (ms / 1000).toFixed(1) + NBSP + "s"
}
function clockAt(t, now) {
    if (!isNum(t)) return DASH
    var d = new Date(t), hm = String(d.getHours()).padStart(2, "0") + ":" + String(d.getMinutes()).padStart(2, "0")
    if (d.toDateString() === new Date(now).toDateString()) return hm
    return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][d.getDay()] + " " + hm
}
function ago(t, now) { return isNum(t) ? dur(now - t) + " ago" : DASH }
function band(p) { return p >= 80 ? "r" : p >= 50 ? "a" : "g" }
function bandColor(b) { return b === "r" ? RED : b === "a" ? AMBER : b === "peak" ? CLAUDE : GREEN }
function waitText(w) {
    if (!w) return null
    return w.kind === "approval" ? "Waiting for your approval" : w.kind === "clarify" ? "Waiting for your answer"
        : w.kind === "sudo" ? "Waiting for a sudo password" : "Waiting for you (" + (w.kind === undefined || w.kind === null ? "input" : w.kind) + ")"
}

// family tint (.al-f-*): opus/other = claude, fable, sonnet, haiku
function familyTint(family) {
    return family === "fable" ? GOLD : family === "sonnet" ? "#c58bdf" : family === "haiku" ? "#6fc3a6" : CLAUDE
}
// status dot (.al-st-*)
function dotColor(status, hint) {
    switch (status) {
    case "thinking": case "running": return CLAUDE
    case "tool": return CODEX
    case "waiting": return AMBER
    case "compacting": return PURPLE
    case "error": case "failed": case "interrupted": return RED
    case "warm": case "done": case "completed": case "ok": return GREEN
    case "cold": return BLUE
    default: return hint
    }
}
function dotPulses(status) { return status === "thinking" || status === "running" || status === "tool" }

// History figures (QA m5): {cost, calls, unpriced, estOut}; "\u2014" = no call has a price
function hCost(x) {
    if (isNum(x.calls) && x.calls > 0 && (x.unpriced || 0) >= x.calls) return DASH
    return (x.estOut > 0 ? "~" : "") + usd(x.cost) + (x.unpriced > 0 ? "+" : "")
}

var VS_STATUS = { working: "working", waiting: "waiting for you", idle: "idle" }
var VS_DOT = { working: "tool", waiting: "waiting", idle: "idle" }
var STATUS_TIP = {
    exact: "Status from Claude Code\u2019s session file; tool = name only, never its input",
    estimate: "Status inferred from the transcript (no session file)",
    quiet: "No transcript write for over 2 min: idle, permission prompt, or long tool run (cannot tell)",
    stale: "Session file says busy but no activity for 10 min: possibly a crash",
    unknown: "Unknown session status word"
}
function vsCost(s) {
    return isNum(s.cost) ? (s.outEstimated ? "~" : "") + usd(s.cost) + (s.costPartial ? "+" : "") : DASH
}
function vsStatusText(s) {
    if (s.statusProv === "quiet" || s.statusProv === "stale") return "idle?"
    if (s.statusProv === "unknown") return s.statusRaw || "?"
    var text = s.statusRaw || VS_STATUS[s.status] || s.status || DASH
    if (s.status === "waiting" && s.waitingFor) text += ": " + s.waitingFor
    if (s.tool) text += " \u00b7 " + s.tool
    return text + (s.statusProv === "estimate" ? " (estimated)" : "")
}
function delta(a, b) {
    if (!isNum(a) || !isNum(b) || b === 0) return ""
    var d = (a - b) / b * 100
    return (d >= 0 ? " \u25b2" : " \u25bc") + Math.abs(d).toFixed(0) + NBSP + "%"
}

var PROV_LABEL = { official: "official", exact: "exact", estimate: "est.", stale: "stale" }
var PROV_TIP = {
    official: "Official: Anthropic plan usage (via the Hermes plugin)",
    exact: "Exact: Hermes counters (state.db / plugin)",
    estimate: "Estimate: derived (API list prices, agent.log, cache TTL guess)",
    stale: "Official plan data, but older than 15 min: no alerts, pace not shown"
}

// Glyph paths on the 16x16 viewBox (AgentLiveParts.tsx PATHS), flattened to SVG path data. `fill` = solid glyph.
var GLYPHS = {
    claude: { fill: true, d: "m8 0 1.7 5.9L16 8l-6.3 1.7L8 16l-1.7-6.3L0 8l6.3-2.1Z" },
    codex: { d: "m5 3-4 5 4 5m6-10 4 5-4 5M9.5 1 6.5 15" },
    now: { d: "M0 9h4l2-7 3 12 2-7 2 2h3" },
    models: { d: "M5 3h6a2 2 0 0 1 2 2v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2ZM6 0v3m4-3v3m-4 10v3m4-3v3M0 6h3m-3 4h3m10-4h3m-3 4h3M6 6h4v4H6Z" },
    project: { d: "M1 4h5l2 2h7v8H1Zm0 0V2h5l2 2h7v2" },
    trend: { d: "M2 14V8h2v6m2 0V4h2v10m2 0V1h2v13m2 0V6h1v8" },
    activity: { fill: true, d: "M2 1h2v3H2Zm5 0h2v3H7Zm5 0h2v3h-2ZM2 6h2v3H2Zm5 0h2v3H7Zm5 0h2v3h-2ZM2 11h2v3H2Zm5 0h2v3H7Zm5 0h2v3h-2Z" },
    flame: { fill: true, d: "M8 1c1 4 5 5 5 9a5 5 0 0 1-10 0c0-2 1-4 3-5 0 3 1 3 1 3 2-3 1-5 1-7Z" },
    context: { d: "M3.5 3h9a2 2 0 0 1 2 2v6a2 2 0 0 1-2 2h-9a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2ZM4 6h5M4 8h8M4 10h3" },
    cache: { d: "M2 3.5a6 2 0 1 0 12 0a6 2 0 1 0-12 0M2 3.5v9c0 1.1 2.7 2 6 2s6-.9 6-2v-9M2 8c0 1.1 2.7 2 6 2s6-.9 6-2" },
    turn: { d: "M2 8a6 6 0 1 0 12 0a6 6 0 1 0-12 0M8 4.5V8l2.5 1.5" },
    spend: { d: "M2 8a6 6 0 1 0 12 0a6 6 0 1 0-12 0M10 5H7a1.5 1.5 0 0 0 0 3h2a1.5 1.5 0 0 1 0 3H6m2-8v10" },
    agents: { d: "M2.8 5a2.2 2.2 0 1 0 4.4 0a2.2 2.2 0 1 0-4.4 0M9.7 6.5a1.8 1.8 0 1 0 3.6 0a1.8 1.8 0 1 0-3.6 0M1 13c.5-2.5 2-3.6 4-3.6s3.5 1.1 4 3.6m1-3c2.2-.4 4 .6 4.5 3" },
    blocks: { d: "M2 14V9h2.5v5m2 0V4h2.5v10m2 0V7h2.5v7" },
    top: { d: "M2 4h12M2 8h9M2 12h6" }
}
function glyph(kind) { return GLYPHS[kind] || GLYPHS.now }

// Sparkline points (AgentLiveParts.tsx Spark): [{x, y}] in a width x height box, or null when < 2 values.
function sparkPoints(values, width, height) {
    if (!Array.isArray(values) || values.length < 2) return null
    var vals = values.map(function (v) { return isNum(v) ? v : 0 }), max = Math.max.apply(null, vals.concat([1e-9]))
    return vals.map(function (v, i) {
        return { x: i / (vals.length - 1) * (width - 2) + 1, y: height - 1 - v / max * (height - 2) }
    })
}
