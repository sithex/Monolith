pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0
import "../ThemeCache.js" as ThemeCache
import "launcher" as Launcher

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

    // One clock for the entrance, independent of the slot springs and drag hit boxes.
    // Delays are in unscaled milliseconds; speed stretches the whole wave equally.
    property real entranceMs: 560
    property bool entranceReady: false
    readonly property bool entranceRunning: entrance.running
    NumberAnimation {
        id: entrance
        target: root
        property: "entranceMs"
        from: 0
        to: 560
        duration: Math.round(to / root.speed)
    }
    // A page transition replaces the entrance when one is about to play.
    readonly property bool pageTransitionPlays: Shell.view_navigated && Theme.page_transition !== "none"
    function startEntrance() {
        if (entranceReady && pageActive && !quiet && !editing && !pageTransitionPlays) {
            entranceMs = 0;
            entrance.restart();
        } else if (pageTransitionPlays) {
            finishEntrance();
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
            allIds = ids;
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

    readonly property int cols: columns(stage.col.width)
    readonly property int shownCount: drawnShown.length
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
    readonly property real shownOriginX: stage.shownArea.x + (stage.shownArea.width - gridWidth) / 2 + stage.col.x
    readonly property real shownOriginY: stage.shownArea.y + stage.col.y
    readonly property real hiddenOriginX: stage.hiddenSection.x + stage.hiddenArea.x + (stage.hiddenArea.width - gridWidth) / 2 + stage.col.x
    readonly property real hiddenOriginY: stage.hiddenSection.y + stage.hiddenArea.y + hiddenGridTop + stage.col.y

    implicitHeight: stage.col.implicitHeight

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

    function sideEntranceSections() {
        if (editing)
            return [];
        const rows = Array.from({ length: shownRows }, () => []);
        drawnShown.forEach((id, index) => {
            const tile = tileById(id);
            if (tile)
                rows[Math.floor(index / cols)].push(tile.faceItem);
        });
        return rows;
    }
    function tileById(id) {
        return stage.tileById(id);
    }
    // Pointer picks the topmost visible face during the entrance. Drag placement
    // still uses the stationary grid slots below.
    function pointerTileAt(x, y) {
        return stage.pointerTileAt(x, y);
    }
    function tileIdAt(x, y, skip) {
        return stage.tileIdAt(x, y, skip);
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
        const top = editing ? stage.toolbar.y + stage.col.y : stage.shownArea.y + stage.col.y;
        return Qt.rect(stage.col.x, top, stage.col.width, stage.shownArea.y + stage.col.y + stage.shownArea.height - top);
    }
    function hiddenRect() {
        return Qt.rect(stage.hiddenSection.x + stage.hiddenArea.x + stage.col.x, stage.hiddenSection.y + stage.hiddenArea.y + stage.col.y, stage.hiddenArea.width, stage.hiddenArea.height);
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
        if (it && it.known) {
            const t = tileById(id);
            if (t) {
                const c = t.mapToItem(null, t.width / 2, t.height / 2);
                Shell.hint_navigation("forward", c.x, c.y);
            }
            Shell.select_view(viewOf(it));
        }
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
    // Leaving the page or the grid mid-gesture drops the lift (Launcher.tsx:125-129).
    onPageActiveChanged: {
        if (pageActive) {
            startEntrance();
        } else {
            entrance.stop();
            stage.stopLongPress();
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

    Launcher.LauncherStage {
        id: stage
        view: root
    }
}
