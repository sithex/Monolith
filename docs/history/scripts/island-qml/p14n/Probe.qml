import QtQuick
import QtQuick.Window
import com.monolith.island 1.0
import "views"

Window {
    id: win
    visibility: Window.FullScreen
    color: Theme.backdrop
    property int phase: 0
    property real samples: 0
    property double copiedAt: 0
    property var picked: ({id: "picked", appName: "Colour picker", title: "Copied #12ab34", body: "The colour is on your clipboard.", source: "alert", urgency: "low", actions: [], canInvokeActions: false, progress: null, receivedAt: 0})
    function log(tag, obj) { console.log("P14N " + tag + " " + JSON.stringify(obj)); }
    function named(o, n) {
        if (o.objectName === n) return o;
        for (const child of o.children || []) {
            const hit = named(child, n);
            if (hit) return hit;
        }
        return null;
    }
    function rect(o) {
        const p = o.mapToItem(scene, 0, 0);
        return [p.x, p.y, o.width, o.height];
    }
    function clicked() {
        log("DISMISS", {phase, at: Date.now(), delay: copiedAt ? Date.now() - copiedAt : null});
        copiedAt = 0;
        host.active = false;
        Qt.callLater(() => { phase++; if (phase < 4) host.active = true; });
    }
    Rectangle {
        id: scene
        color: Theme.background
        radius: 22
        width: 420
        height: 42 + (host.item ? host.item.height : 0) + 12
        x: 200
        y: 100
        Loader {
            id: host
            x: 10; y: 42; width: 400
            sourceComponent: NotificationCard {
                popup: true
                row: ({ item: Object.assign({}, win.picked, {id: "picked-" + win.phase}), count: 1 })
                onDismissRequested: win.clicked()
            }
        }
    }
    Connections {
        target: Backend
        function onResult(id, ok, data) { win.copiedAt = Date.now(); }
    }
    property int readyPhase: -1
    property int downPhase: -1
    property int hoveredPhase: -1
    property int resultPhase: -1
    property int capturePhase: -1
    property int resultFrame: -1
    FrameAnimation {
        running: win.phase < 4
        onTriggered: {
            const c = host.item;
            if (!c) return;
            const s = win.named(c, "colour-card-swatch");
            const a = win.named(c, "copy-hex");
            const b = win.named(c, "copy-rgb");
            if (!s || !a || !b) {
                win.log("FAIL", "Colour card missing swatch or copy buttons");
                Qt.exit(2);
                return;
            }
            if (win.phase === 0 && s.springTime > 0 && win.samples !== s.springTime) {
                win.samples = s.springTime;
                win.log("FRAME", [s.springTime * 1000, s.scale, s.radius, s.opacity]);
            }
            if (win.readyPhase !== win.phase && s.scale === 1 && s.opacity === 1 && a.width > 50) {
                win.readyPhase = win.phase;
                const button = win.phase === 1 ? b : a;
                const p = button.mapToItem(win.contentItem, button.width/2, button.height/2);
                const bg = s.mapToItem(win.contentItem, s.width/2, s.height/2);
                win.log("READY", {phase:win.phase, at:Date.now(), target:[Math.round(p.x),Math.round(p.y)], bg:[Math.round(bg.x),Math.round(bg.y)], card:win.rect(c), swatch:win.rect(s), hex:win.rect(a), rgb:win.rect(b)});
                scene.grabToImage(r => { r.saveToFile("start-" + win.phase + ".png"); });
            }
            const button = win.phase === 1 ? b : a;
            if (button.hovered && win.hoveredPhase !== win.phase) {
                win.hoveredPhase = win.phase;
                win.log("HOVER", {phase:win.phase, at:Date.now()});
            }
            if (button.down && win.downPhase !== win.phase) {
                win.downPhase = win.phase;
                win.log("DOWN", {phase:win.phase, at:Date.now()});
            }
            const error = win.named(c, "colour-card-error");
            if ((button.text === "Copied" || (error && error.visible)) && win.resultPhase !== win.phase) {
                win.resultPhase = win.phase;
                win.resultFrame = currentFrame;
                win.log("RESULT", {phase:win.phase, at:Date.now(), copied:button.text === "Copied", failed:error.visible,
                    card:win.rect(c), swatch:win.rect(s), hex:win.rect(a), rgb:win.rect(b), error:error.visible ? win.rect(error) : null});
                // Record click timing on the first result frame, but wait for
                // the scene's own height binding to catch up before grabbing it.
            }
            const paintSettled = !button.copySelected || button.background.color === Qt.color(Theme.accent);
            if (win.resultPhase === win.phase && win.capturePhase !== win.phase && currentFrame > win.resultFrame
                    && paintSettled && scene.height >= c.y + c.height + 12) {
                win.capturePhase = win.phase;
                const name = "result-" + win.phase + ".png";
                scene.grabToImage(r => { r.saveToFile(name); });
            }
        }
    }
}
