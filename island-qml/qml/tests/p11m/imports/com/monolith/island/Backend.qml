pragma Singleton
import QtQuick

// Test stub of the Rust Backend singleton for p11m tests.
QtObject {
    property string test_mode: "p11m"
    signal invokeResult(int id, bool ok, string payload)
    signal result(int requestId, bool ok, string payloadJson)
    signal event(string name, string payloadJson)
    property int _next: 1
    function invoke(cmd, jsonArgs) {
        return _next++;
    }
    function finish_test(ok, msg) {}
}
