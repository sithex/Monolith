pragma Singleton
import QtQuick

// Test stub of the Rust Theme singleton: just the properties the owned views read.
QtObject {
    property color accent: "#479dff"
    property color text: "#eeeeef"
    property color text_secondary: "#b8ffffff"
    property color text_hint: "#a3ffffff"
    property color background: "#000000"
    property color raised: "#1c1c20"
    property color surface: "#242428"
    property color primary: "#479dff"
    property color error: "#ff6b6b"
    property color border: "#303034"
    property color v_track: "#33ffffff"
    property color v_fill: "#14ffffff"
    property color v_fill_hi: "#1fffffff"
    property color v_fill_soft: "#0dffffff"
    property color v_hover: "#1affffff"
    property color v_stroke: "#1fffffff"
    property color v_stroke_hi: "#33ffffff"
    property real animation_speed: 100
    property bool reduce_motion: true
    property bool is_light: false
    property bool translucent: true
    property string scheme_id: "skin"
    property string font_family: "Noto Sans"
    property string mono_family: "monospace"
    property string lastAlbumSeed: ""
    function select_scheme(id) {
        scheme_id = String(id || "skin");
    }
    function set_album_seed(hex) {
        lastAlbumSeed = String(hex || "");
    }
}
