import QtQuick
import QtQuick.Window
import com.monolith.island 1.0
import "notices"
import "views"

Window {
    id: win
    visibility: Window.FullScreen
    color: Theme.backdrop
    property var popups: []
    property real started: 0
    property real motionStarted: 0
    property real wallStarted: 0
    property int stage: 0
    property int wire: 0
    property var ops: []
    readonly property var entries: [
        item("c", "Colour picker", "Copied #12ab34", "The colour is on your clipboard.", "alert", "low", [], null),
        item("m", "Mail", "New message from Sam", "First line\nSecond line", "system", "normal",
             [{key: "open", label: "Open"}, {key: "inline-reply", label: "Reply"}], 4200),
        item("s", "Calendar", "Standup in 5 minutes", null, "system", "critical", [], null),
        item("f", "Colour picker", "Couldn't pick a colour", "Fixture picker failure", "alert", "low", [], 4000)
    ]
    function item(id, app, title, body, source, urgency, actions, remaining) {
        return {notification: {id, appName:app, title, body, source, urgency, actions, canInvokeActions: !!actions.length},
                ttlMs:6500, remainingMs:remaining, paused:remaining !== null};
    }
    function log(label, obj) { console.log("P14N_STACK " + label + " " + JSON.stringify(obj)); }
    function fail(message) { log("FAIL", message); Qt.exit(1); }
    function cards(parent) { return parent.children.filter(x => typeof x.uid === "string"); }
    function findFraction(node) {
        if (typeof node.fraction === "number") return node;
        for (const child of node.children || []) {
            const bar = findFraction(child);
            if (bar) return bar;
        }
        return null;
    }
    property real resumeAt: 0
    TextMetrics {
        id: fullText
        font.family: Theme.font_family
        font.pixelSize: 13
        text: "+1 more · Open history"
    }
    Text {
        id: nativeLabel
        visible: false
        font: fullText.font
        text: fullText.text
        renderType: Text.NativeRendering
    }
    Text {
        id: hintedLabel
        visible: false
        font.family: Theme.font_family
        font.pixelSize: 13
        font.hintingPreference: Font.PreferFullHinting
        text: fullText.text
        renderType: Text.NativeRendering
    }
    QtObject {
        id: data
        property var settings: ({})
        readonly property var shownPopups: win.popups
        function changePopup(op, done) {
            win.ops.push(op);
            win.log("OP", {op, at: Date.now()});
            if (done) done(true, null);
        }
    }
    NoticeController { id: notice }
    Rectangle {
        id: scene
        width: 420
        height: stack.y + stack.height + 12
        radius: 22
        x: 430; y: 36
        color: Theme.background
        HoverNotice {
            id: stack
            showStack: true
            viewData: data
            notices: notice
            width: 400
            x: 10; y:42
        }
    }
    FrameAnimation {
        running: win.stage < 6
        onTriggered: {
            if (stack.stackItem === undefined) { win.fail("shared notification stack missing"); return; }
            if (!stack.stackItem) return;
            const rows = win.cards(stack.stackItem);
            // FrameAnimation's monotonic clock is sampled on the same tick as Qt
            // animations; Date.now() can batch several callback timestamps on a stall.
            const now = elapsedTime * 1000;
            const wall = Date.now();
            if (win.started === 0) win.started = now;
            if (now - win.started > 10000) { win.fail("timeout in stage " + win.stage); return; }
            if (win.stage === 0) {
                win.stage++;
                win.motionStarted = now;
                win.wallStarted = wall;
                win.popups = win.entries;
            } else if (win.stage === 1 && rows.length === 3) {
                const visual = rows[0].children.find(x => x.notificationId === rows[0].uid);
                win.log("ENTER", [now - win.motionStarted, visual.opacity, visual.y, visual.scale]);
                win.log("ENTER_WALL", wall - win.wallStarted);
                if (rows.some(x => x.phase !== 1)) return;
                if (!win.ops.some(x => x.id === "f" && x.type === "pause" && x.paused)) { win.fail("overflow did not pause"); return; }
                win.stage++;
                const overflow = stack.stackItem.children.find(x => typeof x.text === "string" && x.text.includes("Open history"));
                if (!overflow) { win.fail("overflow button missing"); return; }
                win.log("FONT", {defaultAdvance: fullText.advanceWidth, native: nativeLabel.implicitWidth, hinted: hintedLabel.implicitWidth});
                const pos = overflow.mapToItem(scene, 0, 0);
                win.log("READY", {target: [scene.x + stack.x + 175, scene.y + stack.y + rows[1].y + 16],
                                   overflow: [pos.x, pos.y, overflow.width, overflow.height],
                                   rects: rows.map(r => [stack.x, stack.y + r.y, r.width, r.height])});
                scene.grabToImage(r => r.saveToFile("stack.png"));
            } else if (win.stage === 2 && win.ops.some(x => x.id === "m" && x.paused)) {
                win.stage++;
                win.log("HELD", {});
            } else if (win.stage === 3 && win.ops.some(x => x.id === "m" && x.paused === false)) {
                if (win.resumeAt === 0) {
                    win.resumeAt = wall;
                    win.popups = win.popups.map(p => p.notification.id === "m" ? Object.assign({}, p, {paused: false}) : p);
                    win.log("RESUME", {at: wall, remainingMs: 4200});
                    return;
                }
                const bar = win.findFraction(rows[1]);
                if (!bar || bar.fraction >= 4200 / 6500) {
                    if (wall - win.resumeAt > 300) win.fail("countdown never resumed at unchanged remainingMs");
                    return;
                }
                win.log("TICK", {at: wall, fraction: bar.fraction, delay: wall - win.resumeAt});
                win.stage++;
                win.motionStarted = now;
                win.wallStarted = wall;
                win.popups = win.entries.slice(1);
            } else if (win.stage === 4) {
                const exit = rows.find(r => r.uid === "c");
                const visual = exit ? exit.children.find(x => x.notificationId === exit.uid) : null;
                win.log("EXIT", [now - win.motionStarted, visual ? visual.opacity : 0, visual ? visual.y : -8, visual ? visual.scale : .97]);
                win.log("EXIT_WALL", wall - win.wallStarted);
                if (exit || rows.length !== 3 || rows.some(x => x.phase !== 1)) return;
                if (!win.ops.some(x => x.id === "f" && x.paused === false)) { win.fail("promoted card remained paused"); return; }
                win.stage++;
                stack.open = true;
            } else if (win.stage === 5 && rows.length === 1 && rows[0].phase === 1) {
                win.stage++;
                if (rows[0].height !== 40 || rows[0].uid !== "m") { win.fail("wrong open banner"); return; }
                win.log("PASS", {bannerHeight: rows[0].height, id: rows[0].uid});
                Qt.exit(0);
            }
        }
    }
}
