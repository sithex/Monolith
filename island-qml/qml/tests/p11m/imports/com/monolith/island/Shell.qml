pragma Singleton
import QtQuick

// Test stub of the Rust Shell singleton for p11m tests.
QtObject {
    property string lastView: ""
    property string view: "launcher"
    property bool view_from_side_button: false
    property string mode: "large"
    property string hover_cause: ""
    property real panel_x: 0
    property real panel_y: 0
    property real panel_w: 760
    property real panel_h: 640
    property real target_w: 760
    property real target_h: 640
    property real viewport_w: 1280
    property real viewport_h: 800
    property real radius: 28
    property real glass_open: 1.0
    property real hand_off_fade: 0.0
    property real notch_progress: 0.0
    property bool is_notching: false
    property string notch_path: ""
    property bool arrived: false
    property bool animating: false
    property bool has_native_pill: false
    property real native_pill_w: 150
    property real native_pill_h: 36
    property bool edge_strip_active: false
    property real edge_strip_x: 0
    property real edge_strip_w: 0
    property bool palette_open: false
    property bool game_mode: false
    property bool dnd: false
    property int unread: 0
    property string panel_anchor: ""
    property bool is_home: true
    property string back_label: ""
    property bool swipe_navigation: true
    property real stage_offset_x: 0
    property string side_buttons_json: "[]"
    function select_view(v) {
        lastView = String(v || "");
    }
    signal prepare_side_page(real x, real y, string side)
    function run_side_action(wire, x = 0, y = 0, side = "bottom") {
        const action = JSON.parse(wire);
        const next = action.type === "settings" ? "settings" : action.view;
        view_from_side_button = mode === "large" && view !== next;
        if (view_from_side_button)
            prepare_side_page(x, y, side);
        mode = "large";
        view = next;
        view_from_side_button = false;
    }
    function view_icon(v) { return "grid"; }
    property string view_label: view
    function collapse() {}
    function open_home() {}
    function go_back() { view = "terminal"; }
    function pin_island() {}
    property int clickCount: 0
    function play_click(force) { clickCount++; }
    function release_caches() {}
    function set_pointer_inside(inside) {}
    function report_hover_size(w, h) {}
    function report_content_size(w, h, valid) {}
    function report_palette_open(open) {}
    function report_extension(id, shown, x, y, width, height) {}
    function begin_drag() {}
    function update_drag(dx) {}
    function end_drag(x, y, cancelled) {
        if (!cancelled)
            view = "scratchpad";
    }
    function handle_wheel_delta(dx, dy) {}
}
