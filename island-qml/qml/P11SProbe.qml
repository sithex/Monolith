pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import com.monolith.island 1.0

// Private KWin probe. Drive the real clock and side controls with one external seat.
Item {
    id: probe
    required property Item surface
    required property Item sides
    required property Window win
    property int epoch: -1
    property bool begun: false
    property bool captured: false
    property bool litSeen: false
    property bool hoverSeen: false
    property bool pressedSeen: false
    property var pager: null
    property var glyph: null
    property var face: null

    function find(item: Item, predicate: var): var {
        if (predicate(item)) return item;
        for (const child of item.children) {
            const match = find(child, predicate);
            if (match) return match;
        }
        return null;
    }
    function bubble(): var {
        return JSON.parse(Shell.side_buttons_json || "[]").find(b => b.id === "caffeine");
    }
    MouseArea {
        anchors.fill: parent
        enabled: false // never intercept test input
    }
    Connections {
        target: Shell
        function onModeChanged() {
            if (Shell.mode === "large" && probe.begun && probe.epoch === -1) {
                probe.epoch = 0;
                console.log("P11S_MODE " + JSON.stringify({wall: Date.now(), w: Shell.panel_w, h: Shell.panel_h}));
            }
        }
    }
    FrameAnimation {
        running: true
        onTriggered: {
            if (!probe.begun && Shell.mode === "still" && !Shell.animating && Shell.panel_w > 0) {
                probe.begun = true;
                console.log("P11S_READY " + JSON.stringify({ x: 640, y: 20, speed: Theme.animation_speed,
                    w: Shell.panel_w, h: Shell.panel_h }));
            }
            if (probe.epoch < 0 || Shell.mode !== "large") return;
            probe.epoch++;
            if (!probe.pager) probe.pager = probe.find(probe.surface, i => "closingWidth" in i && "opened" in i);
            const b = probe.bubble();
            if (!b) return;
            if (!probe.glyph) probe.glyph = probe.find(probe.sides, i => "tintColor" in i && i.name === "coffee");
            if (!probe.face && probe.glyph)
                probe.face = probe.find(probe.sides, i => i.objectName === "side-coffee");
            if (probe.epoch < 100)
                console.log("P11S_FRAME " + JSON.stringify({ wall: Date.now(), frame: probe.epoch,
                    w: Shell.panel_w, h: Shell.panel_h, tw: Shell.target_w, th: Shell.target_h,
                    opacity: probe.pager?.opacity, contentScale: probe.pager?.effectiveScale,
                    progress: (b.scale - .4) / .6, interactive: b.interactive }));
            if (!probe.captured && !Shell.animating && b.interactive && probe.glyph) {
                probe.captured = true;
                const mid = probe.glyph.mapToItem(null, probe.glyph.width / 2, probe.glyph.height / 2);
                Qt.callLater(function() {
                    if (Shell.grab_window_png("p11s-rest.png"))
                        console.log("P11S_REST " + JSON.stringify({ cx: mid.x, cy: mid.y,
                            x: Math.round(mid.x + (1280 - probe.win.width) / 2), y: Math.round(mid.y),
                            d: b.width, lit: probe.glyph.active }));
                });
            }
            if (!probe.captured || !probe.glyph) return;
            if (probe.glyph.active !== probe.litSeen) {
                probe.litSeen = probe.glyph.active;
                Qt.callLater(function() {
                    Shell.grab_window_png(probe.litSeen ? "p11s-lit.png" : "p11s-unlit.png");
                    console.log(probe.litSeen ? "P11S_LIT" : "P11S_UNLIT");
                });
            }
            if (!probe.hoverSeen && probe.glyph.scale > 1.05) {
                probe.hoverSeen = true;
                console.log("P11S_HOVER");
            }
            if (!probe.pressedSeen && probe.hoverSeen && probe.glyph.scale < .94) {
                probe.pressedSeen = true;
                console.log("P11S_DOWN");
            }
            if (probe.face && (probe.face.hovered || probe.face.down))
                console.log("P11S_FEEDBACK " + JSON.stringify({ wall: Date.now(), face: probe.face.scale,
                    glyph: probe.glyph.scale, hoverT: probe.glyph.hoverTime, pose: probe.glyph.hoverPose,
                    pressed: probe.face.down, hot: probe.face.hovered }));
        }
    }
}
