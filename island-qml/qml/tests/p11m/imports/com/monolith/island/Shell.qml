pragma Singleton
import QtQuick

// Test stub of the Rust Shell singleton for p11m tests.
QtObject {
    property string lastView: ""
    property string mode: "large"
    property real panel_x: 0
    property real panel_y: 0
    property real panel_w: 760
    property real panel_h: 640
    property real viewport_w: 1280
    property real viewport_h: 800
    property string side_buttons_json: "[]"
    function select_view(v) {
        lastView = String(v || "");
    }
}
