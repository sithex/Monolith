// qmllint disable missing-property
// (Repeater.itemAt returns a plain Item; the delegate members are read through it on purpose.)
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import com.monolith.island 1.0
import "../ThemeCache.js" as ThemeCache

// Launcher tile grid (originally from Tauri UI v5.4.1 (removed)).
// Hold a tile 450 ms: edit mode begins, every movable tile jiggles (+-1.5 deg, per-tile 220-280 ms
// period and phase, ease-in-out) and the held tile lifts straight into a drag. Neighbours slide to
// the live arrangement on the SPRING.ui spring; the lifted tile follows the pointer and lands on its
// slot with the pointer's velocity. Dropping on Hidden hides it. Done / Cancel / an empty tap leave.
Item {
    id: root
    required property var viewData
    // Tests host the grid outside the pager.
    property bool forceActive: false

    readonly property var tints: ({
        monitor: "#30d158", ai: "#bf5af2", agents: "#5e5ce6", settings: "#98989d",
        notifications: "#ff6961", clipboard: "#ac8e68", music: "#ff375f", timer: "#ff9f0a",
        calendar: "#ff453a", scratchpad: "#63e6e2", downloads: "#0a84ff", shelf: "#ac8e68",
        autoclicker: "#ff6482", updates: "#30b0c7", controls: "#98989d", mixer: "#da8fff",
        brightness: "#ffd60a", quickInfo: "#64d2ff"
    })
    readonly property var icons: ({
        terminal: "terminal", monitor: "monitor", ai: "spark", settings: "settings",
        notifications: "bell", clipboard: "clipboard", music: "music", timer: "timer",
        calendar: "calendar", scratchpad: "note", downloads: "download", controls: "controls",
        mixer: "volume", brightness: "sun", agents: "runs", updates: "download",
        quickInfo: "weather", shelf: "clipboard", autoclicker: "controls", launcher: "grid"
    })
    readonly property var labels: ThemeCache.viewLabels(Shell)
    readonly property bool editing: !!viewData.launcher.editing
    readonly property var items: viewData.launcher.items || []
    readonly property bool pageActive: forceActive || (Shell.mode === "large" && Shell.view === "launcher")
    readonly property real speed: Math.max(.5, Math.min(2, Theme.animation_speed / 100))
    readonly property bool quiet: Theme.reduce_motion
    readonly property string extraId: "__quickInfo"

    // One clock for the entrance, independent of the slot springs and drag hit boxes.
    // Delays are in unscaled milliseconds; speed stretches the whole wave equally.
    property real entranceMs: 560
    property bool entranceReady: false
    NumberAnimation {
        id: entrance
        target: root
        property: "entranceMs"
        from: 0
        to: 560
        duration: Math.round(to / root.speed)
    }
    function startEntrance() {
        if (entranceReady && pageActive && !quiet && !editing) {
            entranceMs = 0;
            entrance.restart();
        }
    }
    function finishEntrance() {
        entrance.stop();
        entranceMs = entrance.to;
    }
    onQuietChanged: if (quiet) finishEntrance()
    onEditingChanged: if (editing) finishEntrance()

    // Layout (surface.css .app-tile / .app-grid): 100x86 tiles, 8 px gaps.
    readonly property int tileW: 100
    readonly property int tileH: 86
    readonly property int gap: 8
    readonly property int hiddenGridTop: 34
    function viewOf(item) {
        return item.view || item.id;
    }
    function nameOf(item) {
        const v = viewOf(item);
        return labels[v] || v;
    }
    function send(opObj, cb) {
        viewData.op("launcher_command", opObj, cb);
    }
    // Launcher.tsx:70–83: cap at five; a short last row does not recenter or resize the tiles.
    function columns(w) {
        return Math.max(1, Math.min(5, Math.floor((w + 8 + 1) / 108)));
    }
    // Only Hermes home is pinned in place; Settings is `locked` (never hidden) but moves freely.
    function fixed(item) {
        return !!item && item.id === "terminal";
    }

    readonly property var byId: {
        const m = {};
        for (const it of items)
            m[it.id] = it;
        m[extraId] = { id: extraId, view: "quickInfo", locked: true, known: true, enabled: true };
        return m;
    }
    // Delegate model: only changes when the set of apps changes, so polls never re-create tiles.
    property var allIds: []
    property string allKey: ""
    function syncIds() {
        const ids = items.map(i => i.id).filter(id => id !== "system-tiles");
        const k = ids.join("\n");
        if (k !== allKey) {
            allKey = k;
            allIds = ids.concat([extraId]);
        }
    }
    onItemsChanged: {
        syncIds();
        syncArrangement();
    }

    // Local arrangement during a drag (iOS-style live reflow); otherwise it mirrors the backend preview.
    property var shownIds: []
    property var hiddenIds: []
    property string arrangeKey: ""
    function syncArrangement(force) {
        const s = items.filter(i => i.enabled).map(i => i.id);
        const h = items.filter(i => !i.enabled).map(i => i.id);
        const k = JSON.stringify([s, h]);
        if ((k !== arrangeKey || force) && dragId === "") {
            arrangeKey = k;
            shownIds = s;
            hiddenIds = h;
        }
    }
    Component.onCompleted: {
        syncIds();
        syncArrangement();
        entranceReady = true;
        startEntrance();
    }
    readonly property var drawnShown: shownIds.filter(id => id !== "system-tiles" && !!byId[id])
    readonly property var drawnHidden: hiddenIds.filter(id => id !== "system-tiles" && !!byId[id])

    readonly property int cols: columns(col.width)
    readonly property int shownCount: drawnShown.length + (editing ? 0 : 1)
    readonly property int shownRows: Math.ceil(shownCount / cols)
    readonly property int hiddenRows: Math.ceil(drawnHidden.length / cols)
    readonly property real gridWidth: cols * 108 - 8
    // Hidden section reveal: opacity 0 -> 1 and 8 px up over DUR.base (Launcher.tsx:283).
    property real hiddenReveal: editing ? 1 : 0
    Behavior on hiddenReveal {
        enabled: !root.quiet
        NumberAnimation {
            duration: Math.round(200 / root.speed)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [.23, 1, .32, 1, 1, 1]
        }
    }

    // Slot origins in this item's coordinates.
    readonly property real shownOriginX: shownArea.x + (shownArea.width - gridWidth) / 2 + col.x
    readonly property real shownOriginY: shownArea.y + col.y
    readonly property real hiddenOriginX: hiddenSection.x + hiddenArea.x + (hiddenArea.width - gridWidth) / 2 + col.x
    readonly property real hiddenOriginY: hiddenSection.y + hiddenArea.y + hiddenGridTop + col.y

    implicitHeight: col.implicitHeight

    // The Tauri look: faint tile fill, 7-8 % border, glyph tints kept (darkened on light tones).
    readonly property color tileFill: Theme.translucent ? (Theme.is_light ? Qt.alpha(Theme.text, 0.06) : Qt.rgba(1, 1, 1, 0.06)) : (Theme.is_light ? Qt.alpha(Theme.text, 0.035) : Theme.v_fill)
    readonly property color tileBorder: Theme.is_light ? Qt.alpha(Theme.text, 0.08) : Qt.rgba(1, 1, 1, Theme.translucent ? 0.08 : 0.07)
    function ink(view) {
        const t = tints[view];
        if (!t)
            return view === "terminal" ? Theme.accent : (Theme.is_light ? Qt.alpha(Theme.text, 0.85) : Qt.alpha("#ffffff", 0.85));
        return Theme.is_light ? Qt.darker(t, 1.45) : t;
    }

    // ---- gesture state --------------------------------------------------------------------------
    property string pressId: ""
    property real pressX: 0
    property real pressY: 0
    property bool pressArmed: false
    property bool suppressClick: false
    property string hoveredId: ""
    property string dragId: ""
    property string dragFrom: ""
    property string landId: ""
    property real grabX: 0
    property real grabY: 0
    property real ghostX: 0
    property real ghostY: 0
    property real ghostVX: 0
    property real ghostVY: 0
    property real ghostScale: 1
    property real ghostScaleV: 0
    property real landX: 0
    property real landY: 0
    property bool overHidden: false
    property real flingX: 0
    property real flingY: 0
    property real flingT: 0
    property real flingVX: 0
    property real flingVY: 0
    property real wiggleClock: 0
    readonly property bool wiggling: pageActive && editing && !quiet
    property bool springsBusy: false
    readonly property bool ghostShown: dragId !== "" || landId !== ""

    // Test hook: the grid reports every drag step (position of the lifted tile).
    signal dragSampled(string id, real x, real y, real scale)

    function tileById(id) {
        for (let i = 0; i < tiles.count; ++i) {
            const t = tiles.itemAt(i);
            if (t && t.tid === id)
                return t;
        }
        return null;
    }
    // Pointer picks the topmost visible face during the entrance. Drag placement
    // still uses the stationary grid slots below.
    function pointerTileAt(x, y) {
        if (!entrance.running)
            return tileIdAt(x, y, "");
        let hit = null;
        for (let i = tiles.count - 1; i >= 0; --i) {
            const t = tiles.itemAt(i);
            if (!t || !t.visible || t.zone === "none" || t.faceItem.opacity <= 0 || (hit && hit.z >= t.z))
                continue;
            const card = t.cardItem;
            const p = card.mapFromItem(stage, x, y);
            if (card.containsCard(p))
                hit = t;
        }
        return hit ? hit.tid : "";
    }
    function tileIdAt(x, y, skip) {
        for (let i = 0; i < tiles.count; ++i) {
            const t = tiles.itemAt(i);
            if (t && t.visible && t.zone !== "none" && t.tid !== skip && x >= t.x && x <= t.x + root.tileW && y >= t.y && y <= t.y + root.tileH)
                return t.tid;
        }
        return "";
    }
    function inside(r, x, y) {
        return x >= r.x && x <= r.x + r.width && y >= r.y && y <= r.y + r.height;
    }
    function place(list, id, index) {
        const next = list.filter(v => v !== id);
        next.splice(Math.max(0, Math.min(index, next.length)), 0, id);
        return next;
    }
    function clampShown(rest, index) {
        let lo = 0;
        while (lo < rest.length && rest[lo] === "terminal")
            lo++;
        return Math.max(lo, Math.min(index, rest.length));
    }
    function shownRect() {
        const top = editing ? toolbar.y + col.y : shownArea.y + col.y;
        return Qt.rect(col.x, top, col.width, shownArea.y + col.y + shownArea.height - top);
    }
    function hiddenRect() {
        return Qt.rect(hiddenSection.x + hiddenArea.x + col.x, hiddenSection.y + hiddenArea.y + col.y, hiddenArea.width, hiddenArea.height);
    }

    function pickUp(id, px, py) {
        const t = tileById(id);
        if (!t)
            return;
        landId = "";
        dragId = id;
        dragFrom = shownIds.indexOf(id) >= 0 ? "shown" : "hidden";
        grabX = px - t.x;
        grabY = py - t.y;
        ghostX = t.x;
        ghostY = t.y;
        ghostVX = ghostVY = 0;
        ghostScale = 1;
        ghostScaleV = 0;
        flingX = px;
        flingY = py;
        flingT = Date.now();
        flingVX = flingVY = 0;
        suppressClick = true;
        pressId = "";
        root.dragSampled(id, ghostX, ghostY, ghostScale);
    }
    function dragMove(mx, my) {
        ghostX = mx - grabX;
        ghostY = my - grabY;
        const now = Date.now(), dt = now - flingT;
        if (dt > 0) {
            flingVX = .7 * ((mx - flingX) / dt * 1000) + .3 * flingVX;
            flingVY = .7 * ((my - flingY) / dt * 1000) + .3 * flingVY;
            flingX = mx;
            flingY = my;
            flingT = now;
        }
        root.dragSampled(dragId, ghostX, ghostY, ghostScale);
        const it = byId[dragId];
        const s = shownIds, h = hiddenIds;
        if (inside(hiddenRect(), mx, my)) {
            if (it && it.locked)
                return;
            overHidden = true;
            if (h.indexOf(dragId) < 0) {
                shownIds = s.filter(v => v !== dragId);
                hiddenIds = h.concat([dragId]);
            }
            return;
        }
        overHidden = false;
        if (!inside(shownRect(), mx, my))
            return;
        const rest = s.filter(v => v !== dragId);
        const hitId = tileIdAt(mx, my, dragId);
        const hit = hitId !== "" && rest.indexOf(hitId) >= 0 ? tileById(hitId) : null;
        const index = clampShown(rest, hit ? rest.indexOf(hit.tid) + (mx > hit.x + root.tileW / 2 ? 1 : 0)
            : (s.indexOf(dragId) >= 0 ? s.indexOf(dragId) : rest.length));
        const next = place(s, dragId, index);
        if (next.join() !== s.join()) {
            shownIds = next;
            hiddenIds = h.filter(v => v !== dragId);
        }
    }
    function drop() {
        const id = dragId;
        if (id === "")
            return;
        const t = tileById(id);
        const wasShown = dragFrom === "shown";
        const s = shownIds.slice();
        const nowShown = s.indexOf(id) >= 0;
        if (t && pageActive && !quiet) {
            const still = Date.now() - flingT > 80;
            const cap = v => Math.max(-3000, Math.min(3000, v));
            landX = t.tx;
            landY = t.ty;
            ghostVX = still ? 0 : cap(flingVX) / 1000 * 1000;
            ghostVY = still ? 0 : cap(flingVY) / 1000 * 1000;
            landId = id;
            springsBusy = true;
        }
        dragId = "";
        overHidden = false;
        const serverShown = items.filter(i => i.enabled).map(i => i.id);
        if (wasShown && !nowShown) {
            send({ type: "disable", id: id });
        } else if (!wasShown && nowShown) {
            send({ type: "enable", id: id }, function (ok) {
                if (ok)
                    root.send({ type: "move", id: id, to: s.indexOf(id) });
            });
        } else if (nowShown && serverShown.indexOf(id) !== s.indexOf(id)) {
            send({ type: "move", id: id, to: s.indexOf(id) });
        }
    }
    function navigate(id) {
        const it = byId[id];
        if (it && it.known)
            Shell.select_view(viewOf(it));
    }

    // ---- motion: spring stepping + wiggle clock -------------------------------------------------
    // SPRING.ui = uiSpring(.28, .12): omega = 2*pi/visualDuration, zeta = 1 - bounce (motion-profile.ts:37-41).
    readonly property real omega: 2 * Math.PI / (.28 / speed)
    readonly property real zeta: .88
    function stepAxis(pos, vel, target, dt) {
        const a = zeta * omega, wd = omega * Math.sqrt(1 - zeta * zeta);
        const e = Math.exp(-a * dt), c = Math.cos(wd * dt), s = Math.sin(wd * dt);
        const d = pos - target;
        const nd = e * (d * (c + a / wd * s) + vel * s / wd);
        const nv = e * (vel * (c - a / wd * s) - d * (omega * omega / wd) * s);
        if (Math.abs(nd) < .2 && Math.abs(nv) < .5)
            return [target, 0, true];
        return [target + nd, nv, false];
    }
    // cubic-bezier(.77, 0, .175, 1) (--ease-in-out): invert x, read y.
    function easeInOut(t) {
        if (t <= 0 || t >= 1)
            return Math.max(0, Math.min(1, t));
        let lo = 0, hi = 1;
        for (let i = 0; i < 14; ++i) {
            const p = (lo + hi) / 2, q = 1 - p;
            if (3 * q * q * p * .77 * 0 + 3 * q * p * p * .175 + p * p * p < t)
                lo = p;
            else
                hi = p;
        }
        const p = (lo + hi) / 2, q = 1 - p;
        return 3 * q * p * p * 1 + p * p * p;
    }
    // @keyframes launcher-wiggle: -1.5deg -> +1.5deg -> -1.5deg over one period.
    function wiggleAngle(clock, period, phase) {
        const cycle = period / speed;
        const u = (((clock + (.001 + phase * period) / speed) / cycle) % 1 + 1) % 1;
        const h = u < .5 ? easeInOut(u * 2) : 1 - easeInOut((u - .5) * 2);
        return -1.5 + 3 * h;
    }
    FrameAnimation {
        running: root.pageActive && (root.wiggling || root.springsBusy || root.ghostShown)
        onTriggered: {
            const dt = Math.min(.05, frameTime);
            if (root.wiggling)
                root.wiggleClock += dt;
            let busy = false;
            for (let i = 0; i < tiles.count; ++i) {
                const t = tiles.itemAt(i);
                if (!t || !t.moving)
                    continue;
                const rx = root.stepAxis(t.px, t.vx, t.tx, dt), ry = root.stepAxis(t.py, t.vy, t.ty, dt);
                t.px = rx[0];
                t.vx = rx[1];
                t.py = ry[0];
                t.vy = ry[1];
                t.moving = !(rx[2] && ry[2]);
                busy = busy || rx[2] === false || ry[2] === false;
            }
            if (root.dragId !== "" || root.landId !== "") {
                const target = root.dragId !== "" && !root.quiet ? 1.08 : 1;
                const sr = root.stepAxis(root.ghostScale * 100, root.ghostScaleV, target * 100, dt);
                root.ghostScale = sr[0] / 100;
                root.ghostScaleV = sr[1];
                if (root.landId !== "") {
                    const gx = root.stepAxis(root.ghostX, root.ghostVX, root.landX, dt), gy = root.stepAxis(root.ghostY, root.ghostVY, root.landY, dt);
                    root.ghostX = gx[0];
                    root.ghostVX = gx[1];
                    root.ghostY = gy[0];
                    root.ghostVY = gy[1];
                    if (gx[2] && gy[2] && sr[2])
                        root.landId = "";
                }
                root.dragSampled(root.dragId !== "" ? root.dragId : root.landId, root.ghostX, root.ghostY, root.ghostScale);
            }
            root.springsBusy = busy;
        }
    }
    // Leaving the page or the grid mid-gesture drops the lift (Launcher.tsx:125-129).
    onPageActiveChanged: {
        if (pageActive) {
            startEntrance();
        } else {
            entrance.stop();
            longPress.stop();
            pressId = "";
            dragId = "";
            landId = "";
            overHidden = false;
            syncArrangement(true);
        }
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.pageActive && root.editing
        onActivated: root.send({ type: "cancel" })
    }

    Timer {
        id: longPress
        interval: 450
        repeat: false
        onTriggered: {
            const id = root.pressId;
            if (id === "")
                return;
            const item = root.byId[id];
            root.pressArmed = true;
            root.suppressClick = true;
            root.send({ type: "begin" });
            if (!root.fixed(item))
                root.pickUp(id, root.pressX, root.pressY);
        }
    }

    Item {
        id: stage
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: col.implicitHeight

        MouseArea {
            id: pointer
            anchors.fill: parent
            z: -1
            hoverEnabled: true
            preventStealing: true
            acceptedButtons: Qt.LeftButton
            readonly property var hovered: root.hoveredId !== "" ? root.byId[root.hoveredId] : null
            cursorShape: root.dragId !== "" ? Qt.ClosedHandCursor
                : (root.editing ? (root.hoveredId !== "" ? Qt.OpenHandCursor : Qt.ArrowCursor)
                : (root.hoveredId !== "" && root.tileById(root.hoveredId)?.zone !== "hidden" && !!hovered?.known ? Qt.PointingHandCursor : Qt.ArrowCursor))
            onPressed: m => {
                const id = root.pointerTileAt(m.x, m.y);
                root.pressX = m.x;
                root.pressY = m.y;
                root.suppressClick = false;
                root.pressArmed = false;
                root.pressId = id;
                if (id === "")
                    return;
                const t = root.tileById(id), item = root.byId[id];
                if (root.fixed(item) && root.editing) {
                    root.pressId = "";
                    return;
                }
                root.pressArmed = root.editing;
                if (!root.editing && t && t.zone === "shown")
                    longPress.restart();
            }
            onPositionChanged: m => {
                root.hoveredId = containsMouse ? root.pointerTileAt(m.x, m.y) : "";
                if (!pressed)
                    return;
                if (root.dragId !== "") {
                    root.dragMove(m.x, m.y);
                    return;
                }
                if (root.pressId === "" || Math.hypot(m.x - root.pressX, m.y - root.pressY) <= 6)
                    return;
                if (root.pressArmed && !root.fixed(root.byId[root.pressId])) {
                    longPress.stop();
                    root.pickUp(root.pressId, m.x, m.y);
                    root.dragMove(m.x, m.y);
                } else {
                    longPress.stop();
                    root.pressId = "";
                    root.suppressClick = true;
                }
            }
            onExited: root.hoveredId = ""
            onReleased: m => {
                longPress.stop();
                if (root.dragId !== "") {
                    root.drop();
                } else if (root.pressId !== "" && !root.suppressClick && !root.editing) {
                    const t = root.tileById(root.pressId);
                    if (t && (t.zone === "shown" || t.zone === "extra"))
                        root.navigate(root.pressId);
                } else if (root.pressId === "" && !root.suppressClick && root.editing
                           && !root.inside(root.hiddenRect(), m.x, m.y) && Math.hypot(m.x - root.pressX, m.y - root.pressY) <= 6) {
                    // Tap on empty space leaves edit mode like Done.
                    root.send({ type: "commit" });
                }
                root.pressId = "";
                root.suppressClick = false;
            }
            onCanceled: {
                longPress.stop();
                if (root.dragId !== "")
                    root.drop();
                root.pressId = "";
            }
        }

        Column {
            id: col
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: 10

            Row {
                id: toolbar
                visible: root.editing
                spacing: 6
                width: parent.width
                Text {
                    text: "Drag to arrange · drop in Hidden to hide"
                    color: Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 13
                    anchors.verticalCenter: parent.verticalCenter
                }
                Pill {
                    text: "Cancel"
                    onClicked: root.send({ type: "cancel" })
                }
                Pill {
                    text: "Done"
                    primary: true
                    onClicked: root.send({ type: "commit" })
                }
            }

            Item {
                id: shownArea
                width: parent.width
                height: root.shownRows > 0 ? root.shownRows * 94 - 8 : 0
            }

            Column {
                id: hiddenSection
                visible: root.hiddenReveal > 0 || root.editing
                width: parent.width
                opacity: root.hiddenReveal
                topPadding: (1 - root.hiddenReveal) * 8
                Rectangle {
                    id: hiddenArea
                    width: parent.width
                    height: Math.max(102, root.hiddenGridTop + (root.hiddenRows > 0 ? root.hiddenRows * 94 - 8 : 0) + 8)
                    radius: 16
                    color: root.overHidden ? Qt.alpha(Theme.text, 0.06) : Qt.alpha(Theme.text, Theme.is_light ? 0.025 : 0.025)
                    Behavior on color {
                        enabled: !root.quiet
                        ColorAnimation { duration: 200 }
                    }
                    // `.app-section-label`: 11 px caps with a hairline after the text.
                    Row {
                        x: (parent.width - root.gridWidth) / 2
                        y: 12
                        width: root.gridWidth
                        spacing: 8
                        Text {
                            id: sectionLabel
                            text: "HIDDEN APPS"
                            color: Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            font.letterSpacing: 0.4
                        }
                        Rectangle {
                            width: parent.width - sectionLabel.width - 8
                            height: 1
                            anchors.verticalCenter: sectionLabel.verticalCenter
                            color: Theme.v_stroke_hi
                        }
                    }
                    Loader {
                        anchors.fill: parent
                        active: root.overHidden
                        sourceComponent: DashedRect {
                            inset: .5
                            radius: 16
                            ink: Qt.alpha(Theme.text, .35)
                        }
                    }
                }
            }
        }

        // One tile per app, positioned on its slot by the spring (Launcher.tsx `layout` + SPRING.ui()).
        Item {
            id: tilesLayer
            anchors.fill: parent
            Repeater {
                id: tiles
                model: root.allIds
                delegate: Item {
                    id: tile
                    readonly property alias faceItem: face
                    readonly property alias cardItem: tileCard
                    // Later slots enter over earlier ones, matching pointerTileAt.
                    z: entrance.running ? Math.max(0, si) : 0
                    required property string modelData
                    readonly property string tid: modelData
                    readonly property var item: root.byId[tid]
                    readonly property bool isExtra: tid === root.extraId
                    readonly property int si: isExtra ? (root.editing ? -1 : root.drawnShown.length) : root.drawnShown.indexOf(tid)
                    readonly property int hi: isExtra ? -1 : root.drawnHidden.indexOf(tid)
                    readonly property string zone: isExtra ? (si >= 0 ? "extra" : "none") : (si >= 0 ? "shown" : (hi >= 0 ? "hidden" : "none"))
                    readonly property bool disabled: !item || !item.known || zone === "hidden"
                    readonly property int slotIndex: zone === "hidden" ? hi : si
                    readonly property real tx: (zone === "hidden" ? root.hiddenOriginX : root.shownOriginX) + (slotIndex % root.cols) * 108
                    readonly property real ty: (zone === "hidden" ? root.hiddenOriginY : root.shownOriginY) + Math.floor(slotIndex / root.cols) * 94
                    property real px: tx
                    property real py: ty
                    property real vx: 0
                    property real vy: 0
                    property bool moving: false
                    property bool placed: false
                    readonly property bool wiggle: root.editing && !root.fixed(item) && !isExtra && root.dragId !== tid && root.landId !== tid
                    readonly property real period: .22 + periodSample * .06
                    // Sampled once per tile, never per render (launcher-motion.ts wiggleTiming).
                    readonly property real periodSample: Math.random()
                    readonly property real phase: Math.random()
                    readonly property bool lifted: root.dragId === tid || root.landId === tid
                    readonly property bool hot: root.hoveredId === tid && !disabled && root.dragId === ""

                    width: root.tileW
                    height: root.tileH
                    x: px
                    y: py + (zone === "hidden" ? (1 - root.hiddenReveal) * 8 : 0)
                    visible: zone === "shown" || zone === "extra" || (zone === "hidden" && root.hiddenReveal > 0)
                    opacity: lifted ? 0 : (zone === "hidden" ? root.hiddenReveal : 1)

                    onTxChanged: retarget()
                    onTyChanged: retarget()
                    function retarget() {
                        if (!placed || root.quiet || !root.pageActive || !visible) {
                            px = tx;
                            py = ty;
                            vx = vy = 0;
                            moving = false;
                            return;
                        }
                        moving = true;
                        root.springsBusy = true;
                    }
                    Component.onCompleted: {
                        px = tx;
                        py = ty;
                        placed = true;
                    }
                    onVisibleChanged: if (visible) retarget()

                    // The wave lives on the face, not the slot used by the drag and click logic.
                    Item {
                        id: face
                        anchors.fill: parent
                        readonly property real columnOffset: tile.si % root.cols - (root.cols - 1) / 2
                        readonly property real row: Math.floor(tile.si / root.cols)
                        // Let the shell make room before the tiles fan into it.
                        readonly property real delay: 140 + Math.min(160, row * 84 + Math.abs(columnOffset) * 34)
                        readonly property real progress: root.quiet || root.editing || tile.si < 0 ? 1
                            : Math.max(0, Math.min(1, (root.entranceMs - delay) / 260))
                        readonly property real remaining: 1 - progress
                        readonly property real travel: remaining * remaining
                        opacity: 1 - Math.pow(1 - Math.min(1, progress * 1.55), 3)
                        // A small overshoot on scale only; no bounce on position or layout.
                        scale: 1 - 0.22 * remaining * remaining * (1 - 2.7 * progress)
                        transform: Translate {
                            x: -Math.max(-72, Math.min(72, face.columnOffset * 27)) * face.travel
                            y: -(46 + Math.min(22, face.row * 10)) * face.travel
                        }
                        rotation: tile.wiggle && root.wiggling ? root.wiggleAngle(root.wiggleClock, tile.period, tile.phase) : 0
                        transformOrigin: Item.Center

                        TileCard {
                            id: tileCard
                            anchors.fill: parent
                            item: tile.item
                            hot: tile.hot
                            disabledLook: tile.disabled
                            hovered: tile.hot
                            scale: feedback.pressScale
                            ButtonFeedback {
                                id: feedback
                                anchors.fill: parent
                                down: root.pressId === tile.tid && root.dragId === ""
                                corner: 12
                            }
                            Loader {
                                // Reduced motion: no jiggle, a dashed inset outline marks edit mode instead.
                                anchors.fill: parent
                                active: root.quiet && root.editing && !root.fixed(tile.item) && !tile.isExtra
                                sourceComponent: DashedRect {
                                    inset: 3.5
                                    radius: 9
                                    ink: Theme.v_stroke_hi
                                }
                            }
                        }

                        // Edit-mode badge: hide (grey minus) / show (green plus), tween(DUR.fast) in/out.
                        Item {
                            id: badge
                            readonly property bool wanted: root.editing && !!tile.item && !tile.item.locked && !tile.isExtra
                            property real p: wanted ? 1 : 0
                            Behavior on p {
                                enabled: !root.quiet
                                NumberAnimation {
                                    duration: Math.round(150 / root.speed)
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: [.23, 1, .32, 1, 1, 1]
                                }
                            }
                            visible: p > 0
                            opacity: p
                            scale: root.quiet ? 1 : .9 + .1 * p
                            x: -6
                            y: -6
                            width: 22
                            height: 22
                            z: 3
                            Rectangle {
                                anchors.centerIn: parent
                                width: 26
                                height: 26
                                radius: 13
                                color: Theme.background
                            }
                            Rectangle {
                                id: badgeDisc
                                anchors.fill: parent
                                radius: 11
                                readonly property color base: tile.zone === "shown" ? Qt.rgba(120 / 255, 120 / 255, 128 / 255, .9) : "#30d158"
                                color: badgeHover.hovered ? Qt.lighter(base, 1.15) : base
                                Text {
                                    anchors.centerIn: parent
                                    text: tile.zone === "shown" ? "−" : "+"
                                    color: "#ffffff"
                                    font.pixelSize: 15
                                    font.weight: Font.DemiBold
                                }
                            }
                            HoverHandler {
                                id: badgeHover
                                cursorShape: Qt.PointingHandCursor
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: badge.wanted
                                onClicked: root.send({ type: tile.zone === "shown" ? "disable" : "enable", id: tile.tid })
                            }
                        }
                    }
                }
            }
        }

        // Ghost of the lifted tile (`.drag-ghost`): follows the pointer, scales 1.08, lands with velocity.
        Loader {
            active: root.ghostShown
            z: 10
            sourceComponent: Item {
                x: root.ghostX
                y: root.ghostY
                width: root.tileW
                height: root.tileH
                Item {
                    anchors.fill: parent
                    scale: root.ghostScale
                    RectangularShadow {
                        anchors.fill: parent
                        offset.y: 16
                        radius: 12
                        blur: 40
                        color: Qt.rgba(0, 0, 0, .5)
                    }
                    TileCard {
                        anchors.fill: parent
                        item: root.byId[root.dragId !== "" ? root.dragId : root.landId]
                        ghost: true
                    }
                }
            }
        }
    }

    // ---- components -----------------------------------------------------------------------------
    component DashedRect: Shape {
        id: dashed
        property real inset: .5
        property real radius: 12
        property color ink: "white"
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: "transparent"
            strokeColor: dashed.ink
            strokeWidth: 1
            strokeStyle: ShapePath.DashLine
            dashPattern: [3, 3]
            PathRectangle {
                x: dashed.inset
                y: dashed.inset
                width: dashed.width - 2 * dashed.inset
                height: dashed.height - 2 * dashed.inset
                radius: dashed.radius
            }
        }
    }

    component TileCard: Rectangle {
        id: card
        function containsCard(p: point): bool {
            if (!contains(p))
                return false;
            const dx = Math.max(0, radius - Math.min(p.x, width - p.x));
            const dy = Math.max(0, radius - Math.min(p.y, height - p.y));
            return dx * dx + dy * dy <= radius * radius;
        }
        property var item
        property bool hot: false
        property bool hovered: false
        property bool disabledLook: false
        property bool ghost: false
        readonly property string view: item ? root.viewOf(item) : ""
        radius: 12
        color: ghost ? Qt.lighter(Theme.background, Theme.is_light ? 1 : 1.35)
            : (hot ? Theme.v_fill_hi : root.tileFill)
        border.width: 1
        border.color: ghost ? root.tileBorder : (hot ? (Theme.is_light ? Qt.alpha(Theme.text, 0.12) : Qt.rgba(1, 1, 1, 0.14)) : root.tileBorder)
        Column {
            anchors.centerIn: parent
            spacing: 10
            opacity: card.disabledLook ? .45 : 1
            IslandIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: root.icons[card.view] || "grid"
                size: 24
                tintColor: root.ink(card.view)
                hovered: card.hovered
            }
            Text {
                width: 92
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                text: card.item ? root.nameOf(card.item) : ""
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: 11
                font.weight: Font.Medium
                lineHeightMode: Text.FixedHeight
                lineHeight: 13.2
            }
        }
    }
}
