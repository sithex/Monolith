pragma Singleton
import QtQuick

// Test stub of the Rust Backend singleton for p11m tests.
QtObject {
    property string test_mode: "p11m"
    signal invokeResult(int id, bool ok, string payload)
    signal result(int requestId, bool ok, string payloadJson)
    signal event(string name, string payloadJson)
    signal invoked(int requestId, string command, var args)
    property int _next: 1
    property var invokeHook: null
    function invoke(cmd, jsonArgs) {
        const id = _next++;
        if (invokeHook)
            invokeHook(id, cmd, jsonArgs);
        invoked(id, cmd, JSON.parse(jsonArgs));
        return id;
    }
    function finish_test(ok, msg) {}
}
