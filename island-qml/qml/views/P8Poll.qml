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

    function read() {
        if (!active || busy) return;
        requestEpoch = epoch;
        requestId = Backend.invoke(command, JSON.stringify(args));
    }
    onActiveChanged: {
        epoch++;
        tick.stop();
        if (active) Qt.callLater(read);
    }
    Component.onCompleted: read()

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
            let data = {};
            try { data = JSON.parse(payloadJson); } catch (e) {
                root.error = "Invalid response payload";
                if (root.interval > 0) tick.restart();
                return;
            }
            if (ok) {
                root.samples++;
                root.value = data;
            }
            root.error = ok ? "" : (data.message || "Request failed");
            if (root.interval > 0) tick.restart();
        }
    }
}
