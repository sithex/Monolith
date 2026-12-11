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
    property string page_transition: "iris"
    property real page_transition_speed: 100
    property bool reduce_motion: true
    property string hour_format: "h12"
    property bool show_date: true
    property color notch_text: "#eeeeef"
    property bool is_light: false
    property bool translucent: true
    property real glass_strength: 1.0
    property color panel_clock_color: "#1c1c20"
    property color island_border: "#26ffffff"
    property bool notch_border_enabled: false
    property color notch_border_color: "#303034"
    property real notch_border_opacity: 0.4
    property real notch_border_width: 1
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
