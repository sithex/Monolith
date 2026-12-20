import QtQuick

// Port of visible-poller.ts createVisiblePoller: one retained poller, never two reads in flight.
// `running` is setVisible; a resume during an old in-flight read refreshes right after it drains instead of
// accepting its stale result. `reader()` returns a Promise; `delayFn()` is called after each accepted result.
Item {
    id: root
    visible: false
    property bool running: false
    property var reader: null
    property var delayFn: null
    property int fixedInterval: 1500
    property bool busy: false
    property int generation: 0
    property int requests: 0
    signal accepted(var value)
    signal failed(string message)

    function poll() {
        if (!running || busy || !reader) return
        busy = true
        const epoch = generation
        requests++
        let p
        try { p = reader() } catch (e) { p = Promise.reject(e) }
        p.then(function (v) { finish(epoch, true, v) }, function (e) { finish(epoch, false, e) })
    }
    function finish(epoch, ok, value) {
        busy = false
        if (running && epoch === generation) {
            if (ok) accepted(value)
            else failed(String(value))
        }
        if (running && epoch !== generation) poll()
        else if (running) {
            tick.interval = Math.max(1, delayFn ? delayFn() : fixedInterval)
            tick.restart()
        }
    }
    /** Read again now: a read in flight is discarded (its epoch no longer matches) and re-run once it drains. */
    function refresh() {
        generation++
        tick.stop()
        if (running && !busy) poll()
    }
    onRunningChanged: {
        generation++
        tick.stop()
        if (running) Qt.callLater(poll)
    }
    Component.onDestruction: { generation++; tick.stop() }
    Timer { id: tick; repeat: false; onTriggered: root.poll() }
}
