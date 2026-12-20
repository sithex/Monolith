.pragma library
.import "P8AgentLiveModel.js" as AL
// Process-wide Agent Live feed (AgentLiveView.tsx module state): one log cursor and one in-flight read shared by
// the Live and Usage pages, so switching pages never re-reads the whole log or runs two ticks at once.

var feed = null
var inFlight = null
// A pick made before the first read created the feed.
var earlyPin = null

/** `deps` = {poll(req) -> Promise, blocks(op) -> Promise}; refreshed per tick so it never points at a destroyed page. */
function liveFeed(deps) {
    if (!feed) {
        feed = new AL.AgentLiveFeed(deps)
        feed.pinned = earlyPin
        earlyPin = null
    } else feed.deps = deps
    return feed
}

/** AgentLiveView.tsx tickOnce: wait out a previous page's read, re-check cancellation, then run one feed tick. */
function tickOnce(deps, page, current) {
    function go() {
        if (inFlight) return inFlight.catch(function () { return undefined }).then(go)
        if (!current()) return Promise.reject(new Error("Agent Live read cancelled"))
        var p = liveFeed(deps).tick(page, current)
        inFlight = p
        var clear = function () { if (inFlight === p) inFlight = null }
        p.then(clear, clear)
        return p
    }
    return go()
}

function blocks() { return feed && feed.blocks ? feed.blocks : [] }

/** Live picker: pin a session id, or "" / null for Auto. Process-wide, like the feed, so it survives page reloads. */
function setPinned(id) {
    var pin = typeof id === "string" && id !== "" ? id : null
    if (feed) feed.pinned = pin
    else earlyPin = pin
}
