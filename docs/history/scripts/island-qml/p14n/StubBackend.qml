pragma Singleton
import QtQuick

Item {
    id: root
    property int sequence: 0
    property string test_mode: "p14n-component"
    property var pending: []
    signal result(int requestId, bool ok, string payloadJson)
    signal event(string name, string payloadJson)
    function invoke(name, payload) {
        const id = ++sequence;
        console.log("P14N CALL " + JSON.stringify({name, args:JSON.parse(payload), at:Date.now()}));
        Qt.callLater(() => root.result(id, id !== 3, "null"));
        return id;
    }
}
