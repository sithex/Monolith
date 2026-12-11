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
    property color dim: "#888888"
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
    property string scheme_label: "Hermes skin"
    property string schemes_json: JSON.stringify([
        { id: "skin", label: "Hermes skin", group: "monolith", dots: ["#222222", "#dddddd", "#dddddd"], surface: "#242428", accent: "#479dff", text: "#eeeeef" },
        { id: "green", label: "Green", group: "monolith", dots: ["#1c3a20", "#80ff36", "#d8e2d7"], surface: "#121c15", accent: "#80ff36", text: "#d8e2d7" },
        { id: "neutral", label: "Neutral black", group: "monolith", dots: ["#1c1c1e", "#479dff", "#ffffff"], surface: "#111111", accent: "#479dff", text: "#eeeeef" },
        { id: "ocean", label: "Ocean", group: "monolith", dots: ["#123a6b", "#2f86ff", "#d8ecff"], surface: "#0c1a2c", accent: "#4aa8ff", text: "#e3eefb" },
        { id: "custom", label: "Custom", group: "monolith", dots: ["#121c15", "#80ff36", "#d8e2d7"], surface: "#121c15", accent: "#80ff36", text: "#d8e2d7" },
        { id: "catppuccin-latte", label: "Catppuccin Latte", group: "community", dots: ["#e6e9ef", "#1e66f5", "#4c4f69"], surface: "#e6e9ef", accent: "#1e66f5", text: "#4c4f69" }
    ])
    property string font_family: "Noto Sans"
    property string mono_family: "monospace"
    property string lastAlbumSeed: ""
    property var selectSchemeHook: null
    signal theme_synced()

    function applyTestScheme(id) {
        const s = String(id || "skin");
        scheme_id = s;
        if (s === "green" || s === "custom") {
            is_light = false;
            background = "#080d0a";
            surface = "#121c15";
            raised = "#19251c";
            border = "#3d6243";
            dim = "#8a9c8d";
            text = "#d8e2d7";
            primary = "#e7eee4";
            accent = "#80ff36";
            error = "#ff7272";
            island_border = "#3d6243";
            notch_text = "#d8e2d7";
            v_fill = "#0bffffff";
            v_fill_hi = "#1fffffff";
            v_fill_soft = "#0bffffff";
            v_stroke = "#10ffffff";
            v_stroke_hi = "#29ffffff";
            v_hover = "#17ffffff";
            v_track = "#24ffffff";
            text_secondary = "#b8ffffff";
            text_hint = "#a3ffffff";
            panel_clock_color = "#121c15";
            notch_border_color = "#80ff36";
        } else if (s === "catppuccin-latte") {
            is_light = true;
            background = "#eff1f5";
            surface = "#e6e9ef";
            raised = "#dce0e8";
            border = "#bcc0cc";
            dim = "#6c6f85";
            text = "#4c4f69";
            primary = "#313344";
            accent = "#1e66f5";
            error = "#d20f39";
            island_border = "#bcc0cc";
            notch_text = "#4c4f69";
            v_fill = "#0b4c4f69";
            v_fill_hi = "#1f4c4f69";
            v_fill_soft = "#0b4c4f69";
            v_stroke = "#174c4f69";
            v_stroke_hi = "#2e4c4f69";
            v_hover = "#174c4f69";
            v_track = "#294c4f69";
            text_secondary = "#b8000000";
            text_hint = "#a3000000";
            panel_clock_color = "#e6e9ef";
            notch_border_color = "#1e66f5";
        } else if (s === "ocean") {
            is_light = false;
            background = "#050d18";
            surface = "#0c1a2c";
            raised = "#14243a";
            border = "#1b3150";
            dim = "#8299b4";
            text = "#e3eefb";
            primary = "#bfe0ff";
            accent = "#4aa8ff";
            error = "#ff8b8b";
            island_border = "#1b3150";
            notch_text = "#e3eefb";
            v_fill = "#0bffffff";
            v_fill_hi = "#1fffffff";
            v_fill_soft = "#0bffffff";
            v_stroke = "#10ffffff";
            v_stroke_hi = "#29ffffff";
            v_hover = "#17ffffff";
            v_track = "#24ffffff";
            text_secondary = "#b8ffffff";
            text_hint = "#a3ffffff";
            panel_clock_color = "#0c1a2c";
            notch_border_color = "#4aa8ff";
        } else {
            is_light = false;
            background = "#000000";
            surface = "#242428";
            raised = "#1c1c20";
            border = "#303034";
            dim = "#888888";
            text = "#eeeeef";
            primary = "#479dff";
            accent = "#479dff";
            error = "#ff6b6b";
            island_border = "#26ffffff";
            notch_text = "#eeeeef";
            v_fill = "#14ffffff";
            v_fill_hi = "#1fffffff";
            v_fill_soft = "#0dffffff";
            v_stroke = "#1fffffff";
            v_stroke_hi = "#33ffffff";
            v_hover = "#1affffff";
            v_track = "#33ffffff";
            text_secondary = "#b8ffffff";
            text_hint = "#a3ffffff";
            panel_clock_color = "#1c1c20";
            notch_border_color = "#303034";
        }
        theme_synced();
    }

    function select_scheme(id) {
        if (selectSchemeHook) {
            selectSchemeHook(id);
            return;
        }
        applyTestScheme(id);
    }
    function set_album_seed(hex) {
        lastAlbumSeed = String(hex || "");
        theme_synced();
    }
}
