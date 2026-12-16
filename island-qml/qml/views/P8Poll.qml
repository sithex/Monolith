import QtQuick
import com.monolith.island 1.0

// Single-flight, visible-only reader. Invalidate replies across visible lifetimes.
Item {
    id: root
    visible: false
    required property string command
    required property bool active
    property int interval: 2000
    property var args: ({})
    property var value: null
    property int samples: 0
    property string error: ""
    readonly property bool busy: requestId !== 0
    property int requestId: 0
    property int epoch: 0
    property int requestEpoch: 0
    // Identical replies are neither parsed nor assigned: `value` keeps its object identity, so nothing downstream recomputes.
    property string lastPayloadJson: ""
    // Optional freshness guard: returns ms to wait before another read is worthwhile (<= 0 = read now). A read with
    // `args.force` ignores it. The wait is one single-shot timer; nothing runs while the poll is inactive.
    property var deferMs: null
    signal received()

    function read() {
        if (!active || busy) return;
        if (deferMs && !args.force) {
            const wait = deferMs();
            if (wait > 0) {
                defer.interval = Math.max(250, Math.round(wait));
                defer.restart();
                return;
            }
        }
        defer.stop();
        requestEpoch = epoch;
        requestId = Backend.invoke(command, JSON.stringify(args));
    }
    onActiveChanged: {
        epoch++;
        tick.stop();
        defer.stop();
        if (active) Qt.callLater(read);
    }
    Component.onCompleted: read()

    Timer {
        id: defer
        onTriggered: root.read()
    }
    Timer {
        id: tick
        interval: root.interval
        onTriggered: root.read()
    }
    Connections {
        target: Backend
        function onResult(requestId, ok, payloadJson) {
            if (requestId !== root.requestId) return;
            root.requestId = 0;
            if (!root.active) return;
            if (root.epoch !== root.requestEpoch) {
                root.read();
                return;
            }
            if (ok && payloadJson === root.lastPayloadJson && root.value !== null) {
                root.samples++;
                root.error = "";
                root.received();
                if (root.interval > 0) tick.restart();
                return;
            }
            let data = {};
            try { data = JSON.parse(payloadJson); } catch (e) {
                root.error = "Invalid response payload";
                if (root.interval > 0) tick.restart();
                return;
            }
            if (ok) {
                root.samples++;
                root.lastPayloadJson = payloadJson;
                root.value = data;
                root.received();
            }
            root.error = ok ? "" : (data.message || "Request failed");
            if (root.interval > 0) tick.restart();
        }
    }
}
