pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import com.monolith.island 1.0
import "notices"
import "views"
import "Fixtures.js" as Fixtures

// Matched component crops. This doesn't claim private-compositor presentation
// timing or that the app's real backend supplied the fixtures.
Window {
    id: win
    visibility: Window.FullScreen
    color: Theme.backdrop
    readonly property var cases: Object.keys(Fixtures.approvals).length ? Object.keys(Fixtures.approvals)
        : ["colour", "plain", "critical", "picker_failure", "banner"]
    property int index: 0
    property bool grabbing: false
    property real stableSince: 0
    property string lastRect: ""
    readonly property string stateName: cases[index] || ""
    function emit(label, value) { console.log("P14N_STATES " + label + " " + JSON.stringify(value)); }
    NoticeController { id: notice }
    QtObject {
        id: data
        readonly property var settings: ({})
        readonly property var shownPopups: Fixtures.popups[win.stateName] || []
        readonly property var approval: Fixtures.approvals[win.stateName] || null
        function changePopup(op, done) { if (done) done(true, null); }
    }
    Rectangle {
        id: scene
        width: win.stateName === "banner" ? 558 : 420
        height: stack.y + stack.height + (data.approval ? 14 : 12)
        x: (parent.width - width) / 2; y: 36
        radius: 22
        color: Theme.background
        HoverNotice {
            id: stack
            showStack: true
            open: win.stateName === "banner"
            viewData: data
            notices: notice
            width: scene.width - (data.approval ? 30 : 20)
            x: data.approval ? 15 : 10; y: 42
        }
    }
    FrameAnimation {
        running: win.index < win.cases.length
        onTriggered: {
            if (elapsedTime > 15) { win.emit("FAIL", win.stateName); Qt.exit(1); return; }
            if (win.grabbing) return;
            if (data.approval) {
                if (!stack.presentingApproval || (stack.prompt?.answerable && !stack.armed)) return;
                const rect = [stack.x, stack.y, stack.width, stack.height + 2];
                const tag = JSON.stringify([win.stateName, rect, stack.armed]);
                if (win.lastRect !== tag) {
                    win.lastRect = tag;
                    win.stableSince = currentFrame;
                } else if (rect[3] > 2 && currentFrame - win.stableSince >= 4) {
                    win.capture(rect);
                }
                return;
            }
            if (!stack.stackItem) return;
            const rows = stack.stackItem.children.filter(r => typeof r.uid === "string");
            if (rows.length !== 1 || rows[0].phase !== 1 || rows[0].departing || rows[0].uid !== data.shownPopups[0].notification.id)
                return;
            const card = rows[0].children.find(r => r.notificationId === rows[0].uid);
            if (!card || !card.height) return;
            const pos = card.mapToItem(scene, 0, 0);
            const rect = [pos.x, pos.y, card.width, card.height];
            const tag = JSON.stringify([win.stateName, rect]);
            if (win.lastRect !== tag) {
                win.lastRect = tag;
                win.stableSince = currentFrame;
                return;
            }
            // Wait for consecutive committed layouts and the swatch spring to settle.
            if (currentFrame - win.stableSince < 4) return;
            if (card.hex) {
                function find(node) {
                    if (node.objectName === "colour-card-swatch") return node;
                    for (const c of node.children) { const found = find(c); if (found) return found; }
                    return null;
                }
                const swatch = find(card);
                if (!swatch || swatch.scale !== 1 || swatch.opacity !== 1) return;
            }
            if (win.stateName === "banner") {
                function findBody(node) {
                    if (typeof node.text === "string" && node.text.startsWith("First line")) return node;
                    for (const c of node.children) { const found = findBody(c); if (found) return found; }
                    return null;
                }
                const body = findBody(card);
                if (!body || body.text !== "First line Second line" || body.font.pixelSize !== 13 || body.lineCount !== 1) {
                    win.emit("FAIL", {body: body?.text, font: body?.font.pixelSize, lines: body?.lineCount});
                    Qt.exit(1);
                    return;
                }
            }
            win.capture(rect);
        }
    }
    function capture(rect) {
        grabbing = true;
        const state = stateName;
        scene.grabToImage(r => {
            if (!r.saveToFile(state + ".png")) { win.emit("FAIL", state); Qt.exit(1); return; }
            win.emit("CAPTURE", {state, rect});
            win.index++;
            win.grabbing = false;
            if (win.index === win.cases.length) {
                win.emit("PASS", win.cases);
                Qt.exit(0);
            }
        });
    }
}
