pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

Item {
    id: root
    visible: false
    width: 0
    height: 0

    property var pending: ({})
    readonly property string testMode: String(Backend.test_mode || "")
    readonly property bool bootstrapAllowed: testMode === "" || testMode.indexOf("p7-") === 0 || testMode === "p8-render"

    signal backendEvent(string name, var payload)

    function invoke(command, argsObj, onDone) {
        const reqId = Backend.invoke(command, JSON.stringify(argsObj || {}));
        root.pending[reqId] = onDone || null;
        return reqId;
    }

    function errorMessage(err) {
        if (!err) return "Request failed";
        if (typeof err === "string") return err;
        if (err.message) return String(err.message);
        return JSON.stringify(err);
    }

    Connections {
        target: Backend

        function onResult(requestId, ok, payloadJson) {
            const cb = root.pending[requestId];
            if (cb === undefined) {
                return;
            }
            delete root.pending[requestId];
            if (!cb) {
                return;
            }
            let parsed = null;
            try {
                parsed = JSON.parse(payloadJson || "null");
            } catch (e) {
                cb(false, { message: "Invalid JSON response: " + e });
                return;
            }
            cb(ok, parsed);
        }

        function onEvent(name, payloadJson) {
            let parsed = null;
            try {
                parsed = JSON.parse(payloadJson || "null");
            } catch (e) {
                return;
            }
            root.backendEvent(name, parsed);
        }
    }
}
