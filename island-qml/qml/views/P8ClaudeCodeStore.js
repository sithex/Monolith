.pragma library
.import "P8ClaudeCodeModel.js" as CC
// Process-wide Claude Code feed (ClaudeCodeView.tsx module state): one cursor set, one in-flight read.

var feed = null
var inFlight = null
function claudeFeed() { if (!feed) feed = new CC.ClaudeCodeFeed(); return feed }

function snapOf(page) {
    var f = claudeFeed()
    return { live: f.liveView(), sessions: page === "history" ? f.sessions() : null, progress: f.progress(), at: f.now || Date.now(), more: f.more }
}
function loadedSnap(page) { return feed && feed.loaded ? snapOf(page) : null }

/** ClaudeCodeView.tsx tickOnce. `raw(req)` -> Promise of the claude_code_raw payload. */
function tickOnce(raw, page, current) {
    function go() {
        if (inFlight) return inFlight.catch(function () { return undefined }).then(go)
        if (!current()) return Promise.reject(new Error("Claude Code read cancelled"))
        var f = claudeFeed()
        var p = raw(f.request())
        inFlight = p
        var clear = function () { if (inFlight === p) inFlight = null }
        p.then(clear, clear)
        return p.then(function (data) {
            if (!current()) throw new Error("Claude Code read cancelled")
            f.ingest(data)
            return snapOf(page)
        })
    }
    return go()
}
