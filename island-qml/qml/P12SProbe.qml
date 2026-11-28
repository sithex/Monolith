pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import com.monolith.island 1.0

// Private KWin probe (lane S, P12). Reports every interactive side button's window-space centre and its
// lit state transitions so an external seat can click each real button and assert the backend effect.
Item {
    id: probe
    required property Item sides
    required property Window win
    property bool announced: false
    property int tick: 0
    property bool ready: false
    property var lastLit: ({})

    function names(item: Item, out: var): var {
        if (item.objectName) out.push(item.objectName + ":" + (item.lit));
        for (const child of item.children)
            names(child, out);
        return out;
    }
    function faces(item: Item, out: var): var {
        if (item.objectName && item.objectName.indexOf("side-") === 0 && item.lit !== undefined)
            out.push(item);
        for (const child of item.children)
            faces(child, out);
        return out;
    }
    MouseArea {
        anchors.fill: parent
        enabled: false
    }
    FrameAnimation {
        running: true
        onTriggered: {
            if (Shell.mode !== "large") {
                if (Shell.mode === "still" && !Shell.animating && Shell.panel_w > 0 && !probe.ready) {
                    probe.ready = true;
                    console.log("P12S_READY");
                }
                probe.announced = false;
                probe.lastLit = ({});
                return;
            }
            if (++probe.tick % 60 === 0)
                console.log("P12S_DBG " + JSON.stringify({ mode: Shell.mode, anim: Shell.animating, sides: Shell.side_buttons_json.length }));
            if (Shell.animating)
                return;
            const faces = probe.faces(probe.sides, []);
            if (probe.tick % 60 === 1)
                console.log("P12S_DBG2 " + faces.length + " " + JSON.stringify(probe.names(probe.sides, [])) + " " + Shell.side_buttons_json.slice(0, 300));
            const ready = faces.length > 0 && faces.every(f => f.enabled);
            if (!ready)
                return;
            if (!probe.announced) {
                probe.announced = true;
                const list = faces.map(f => {
                    const c = f.mapToItem(null, f.width / 2, f.height / 2);
                    return { name: f.objectName.slice(5), x: Math.round(c.x + (1280 - probe.win.width) / 2), y: Math.round(c.y), lit: f.lit };
                });
                console.log("P12S_BUTTONS " + JSON.stringify(list));
            }
            for (const f of faces) {
                if (probe.lastLit[f.objectName] !== f.lit) {
                    probe.lastLit[f.objectName] = f.lit;
                    console.log("P12S_LIT " + f.objectName.slice(5) + " " + f.lit);
                }
            }
        }
    }
}
