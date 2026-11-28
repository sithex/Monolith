pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import com.monolith.island 1.0

// Private KWin probe (lane S, P12): per frame, the visual island rect the QML draws versus the blur and
// input regions KWin currently holds for the window.
Item {
    id: probe
    required property Window win
    property bool begun: false
    property int frame: 0
    function bbox(rects: var): var {
        if (!rects || rects.length === 0) return null;
        let x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
        for (const r of rects) { x0 = Math.min(x0, r[0]); y0 = Math.min(y0, r[1]); x1 = Math.max(x1, r[0] + r[2]); y1 = Math.max(y1, r[1] + r[3]); }
        return [x0, y0, x1 - x0, y1 - y0];
    }
    FrameAnimation {
        running: true
        onTriggered: {
            if (Shell.mode === "still" && !Shell.animating && !probe.begun) {
                probe.begun = true;
                console.log("P12S_EDGE_READY");
            }
            if (!probe.begun || (Shell.mode === "still" && !Shell.animating && probe.frame === 0)) return;
            probe.frame++;
            const dbg = JSON.parse(Shell.window_debug_json(0, 0, 0, 0));
            console.log("P12S_EDGE " + JSON.stringify({ f: probe.frame, wall: Date.now(), mode: Shell.mode, anim: Shell.animating,
                panel: [Shell.panel_x, Shell.panel_y, Shell.panel_w, Shell.panel_h], blur: probe.bbox(dbg.blurRects),
                nblur: dbg.blurRects.length, mask: dbg.maskBbox }));
        }
    }
}
