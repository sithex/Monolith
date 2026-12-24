pragma Singleton
import QtQuick

// Test stub of the Rust Shell singleton for p11m tests.
QtObject {
    property string lastView: ""
    property string view: "launcher"
    property bool view_navigated: false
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
        if (navigateOnSelect)
            navigate_to(lastView);
    }
    signal prepare_page_transition(real x, real y, string kind, bool dragged)
    // Mirrors the Rust bridge: a view change while Large announces a marker first.
    property var pendingHint: null
    property bool navigateOnSelect: false
    function hint_navigation(kind, x, y) { pendingHint = { kind: kind, x: x, y: y }; }
    function navigate_to(next, kind = "forward", x = -1, y = -1, dragged = false) {
        const hint = pendingHint;
        pendingHint = null;
        view_navigated = mode === "large" && view !== next;
        if (view_navigated) {
            if (hint)
                prepare_page_transition(hint.x, hint.y, hint.kind, false);
            else
                prepare_page_transition(x, y, kind, dragged);
        }
        mode = "large";
        view = next;
        view_navigated = false;
        if (dragged)
            stage_offset_x = 0;
    }
    function run_side_action(wire, x = 0, y = 0, side = "bottom") {
        const action = JSON.parse(wire);
        const next = action.type === "settings" ? "settings" : action.view;
        navigate_to(next, side, x, y);
    }
    function view_icon(v) { return "grid"; }
    property string view_label: view
    property int collapseCount: 0
    function collapse() { collapseCount++; }
    property string view_labels_json: "{}"
    property var intents: []
    function dispatch_intent(wire) { intents = intents.concat([JSON.parse(wire)]); }
    function open_home() {}
    function go_back() { navigate_to("terminal", "back"); }
    function pin_island() {}
    property int clickCount: 0
    function play_click(force) { clickCount++; }
    function release_caches() {}
    function set_pointer_inside(inside) {}
    function report_hover_size(w, h) {}
    function report_content_size(w, h, valid) {}
    function report_palette_open(open) { palette_open = open; }
    function report_extension(id, shown, x, y, width, height) {}
    property real dragPressX: 0
    function begin_drag(x, y, t) { dragPressX = x; }
    function update_drag(x, y, t) { stage_offset_x = x - dragPressX; }
    // Mirrors the bridge: a committed swipe keeps the release offset until the view changes.
    function end_drag(x, y, cancelled) {
        const dx = stage_offset_x;
        if (cancelled || Math.abs(dx) < 60) {
            stage_offset_x = 0;
            return;
        }
        navigate_to(dx < 0 ? "scratchpad" : "calendar", dx < 0 ? "next" : "prev", -1, -1, true);
    }
    function next_view(d) { navigate_to(d > 0 ? "scratchpad" : "calendar", d > 0 ? "next" : "prev"); }
    function handle_wheel_delta(dx, dy) {}
    property bool scheme_wipe_host: false
    signal scheme_wipe_requested(string schemeId)
    signal scheme_wipe_ready(string schemeId)
    function register_scheme_wipe_host(active) { scheme_wipe_host = !!active; }
    function request_scheme_wipe(schemeId) {
        if (!scheme_wipe_host)
            return false;
        scheme_wipe_requested(String(schemeId || ""));
        return true;
    }
    function notify_scheme_wipe_ready(schemeId) {
        scheme_wipe_ready(String(schemeId || ""));
    }
}
