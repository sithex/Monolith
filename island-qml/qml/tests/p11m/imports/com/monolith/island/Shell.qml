pragma Singleton
import QtQuick

// Test stub of the Rust Shell singleton for p11m tests.
QtObject {
    property string lastView: ""
    function select_view(v) {
        lastView = String(v || "");
    }
}
