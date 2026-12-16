.pragma library

// Last good `ai_usage` payload. A `.pragma library` script is shared engine-wide, so it survives the page being
// recreated: the page renders this immediately and refreshes behind it ("never a Loading placeholder when any
// data exists"). Memory only; nothing is written to disk.
var payload = null
var receivedMs = 0

function put(value, nowMs) {
    if (!value || typeof value !== "object") return
    payload = value
    receivedMs = nowMs
}
function get() { return payload }

/** Age of the data in ms: since the core fetched it (fetchedAt) when known, else since it arrived here. */
function ageMs(value, nowMs) {
    var at = value && typeof value.fetchedAt === "string" ? Date.parse(value.fetchedAt) : NaN
    return isFinite(at) ? Math.max(0, nowMs - at) : (receivedMs > 0 ? Math.max(0, nowMs - receivedMs) : -1)
}

/** Small muted freshness text for the top bar. */
function statusText(value, busy, nowMs) {
    if (!value) return busy ? "Loading…" : ""
    if (busy) return "Refreshing…"
    var a = ageMs(value, nowMs)
    if (a < 0) return ""
    var s = Math.floor(a / 1000)
    var t = s < 45 ? "just now" : s < 3600 ? Math.max(1, Math.round(s / 60)) + "m ago" : Math.floor(s / 3600) + "h ago"
    return "updated " + t
}
