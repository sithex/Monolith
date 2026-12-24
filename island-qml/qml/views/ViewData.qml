pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0
import "../notices/NoticeModel.js" as Notices

// P6 shared view state: latest-value topics from Backend events plus a tiny request/reply helper.
// One instance lives in IslandSurface; views receive it through ViewPager's `viewData`.
Item {
    id: root

    property var media: null
    property var lyrics: null
    property var launcher: ({ items: [], editing: false })
    property var approval: null
    function acceptApproval(snapshot) {
        if (!snapshot || typeof snapshot.rev !== "number") return;
        if (approval && ((snapshot.rev - approval.rev) | 0) < 0) return;
        approval = snapshot;
    }
    property var popups: []
    property real popupRevision: -1
    property var popupQueue: []
    property bool popupBusy: false

    // notifications.ts:34–53: events and command replies share one wrapping revision,
    // and no mutation (especially pause(false)) may overtake an earlier one.
    function acceptPopups(snapshot) {
        if (!snapshot || !Array.isArray(snapshot.items) || typeof snapshot.rev !== "number")
            return;
        if (popupRevision >= 0 && ((snapshot.rev - popupRevision) | 0) < 0)
            return;
        const ring = Notices.ringsBell(popupRevision < 0 ? null : popups, snapshot.items);
        popupRevision = snapshot.rev;
        popups = snapshot.items;
        if (ring)
            Notices.pingIcon("bell");
    }
    function changePopup(op, done) {
        popupQueue.push({ op: op, done: done });
        pumpPopup();
    }
    function pumpPopup() {
        if (popupBusy || popupQueue.length === 0)
            return;
        popupBusy = true;
        const next = popupQueue.shift();
        call("notification_popup", { op: next.op }, function (ok, reply) {
            if (ok)
                acceptPopups(reply);
            popupBusy = false;
            if (next.done)
                next.done(ok, reply);
            pumpPopup();
        });
    }
    property var notifications: []
    property var notificationService: null
    signal openNotificationSettings
    signal openSetting(string rowId)

    function acceptNotificationService(status) {
        if (!status || status.service !== "notifications" || typeof status.rev !== "number")
            return;
        if (notificationService && ((status.rev - notificationService.rev) | 0) < 0)
            return;
        notificationService = status;
    }
    property var timer: null
    property var scratchpad: null
    property var scratchpadQueue: []
    property bool scratchpadBusy: false
    property var scratchpadDrafts: ({})
    property string scratchpadError: ""
    readonly property string scratchpadEditError:
        Object.values(scratchpadDrafts).find(draft => draft.error)?.error ?? ""

    function acceptScratchpad(snapshot) {
        if (!snapshot || !Array.isArray(snapshot.notes) || typeof snapshot.rev !== "number")
            return;
        if (!scratchpad || ((snapshot.rev - scratchpad.rev) | 0) > 0)
            scratchpad = snapshot;
    }
    function refreshScratchpad() {
        call("scratchpad_get", {}, function(ok, reply) {
            if (ok)
                acceptScratchpad(reply);
        });
    }
    function changeScratchpad(op) {
        scratchpadError = "";
        if (op.type === "edit") {
            const drafts = Object.assign(Object.create(null), scratchpadDrafts);
            drafts[op.id] = { op: op, error: "" };
            scratchpadDrafts = drafts;
            const last = scratchpadQueue[scratchpadQueue.length - 1];
            if (last?.type === "edit" && last.id === op.id)
                scratchpadQueue.pop();
        }
        scratchpadQueue.push(op);
        pumpScratchpad();
    }
    function pumpScratchpad() {
        if (scratchpadBusy || !scratchpadQueue.length)
            return;
        scratchpadBusy = true;
        const next = scratchpadQueue.shift();
        call("scratchpad_command", { op: next }, function(ok, reply) {
            if (ok)
                acceptScratchpad(reply);
            const draft = scratchpadDrafts[next.id];
            if ((next.type === "edit" && draft?.op === next) || (next.type === "delete" && ok && draft)) {
                const drafts = Object.assign(Object.create(null), scratchpadDrafts);
                if (ok)
                    delete drafts[next.id];
                else
                    drafts[next.id] = { op: next, error: reply?.message || "Could not save note" };
                scratchpadDrafts = drafts;
            } else if (!ok && next.type !== "edit") {
                scratchpadError = reply?.message || "Could not update notes";
            }
            scratchpadBusy = false;
            pumpScratchpad();
        });
    }
    property var clipboardStatus: null
    property var mixer: null
    property var brightness: null
    property var downloads: null
    property var transfers: null
    property var shelf: null
    property var autoclicker: null
    property var toggles: null
    property var tiles: null
    property string autoclickerTab: "basic"
    // Real settings (settings_get at start, then settings-changed events). Read-only here: P7 owns the Settings UI.
    property var settings: ({})
    property bool islandDnd: false
    property bool gameMode: false
    readonly property bool lyricsEnabled: !!settings.lyricsEnabled
    readonly property bool popupsEnabled: settings.notificationsEnabled !== false && !islandDnd && !settings.dnd && !gameMode
    // Popups visible right now: notifications-model's filter (master switch, DND, game mode, per-app rules with popup off).
    readonly property var shownPopups: {
        if (!popupsEnabled)
            return [];
        const rules = settings.notificationAppRules || [];
        const off = new Set(rules.filter(r => r.popup === false).map(r => r.app));
        return popups.filter(p => !off.has(p.notification.appName));
    }
    property bool ready: false
    property int stateRev: 0

    // What a page should show when it opens next: { view, ... }. That page takes it once.
    property var landing: null
    function takeLanding(view) {
        if (!landing || landing.view !== view)
            return null;
        const target = landing;
        landing = null;
        return target;
    }

    property var pending: ({})

    function call(command, args, cb) {
        const id = Backend.invoke(command, JSON.stringify(args || {}));
        if (cb)
            pending[id] = cb;
        return id;
    }
    // Send `command` { op } and store the reply (the new topic snapshot) in property `prop`.
    // With a `key`, commands for the same key are latest-wins: one in flight, only the newest waits
    // (a dragged slider sends at most one command at a time and always ends on its final value).
    property var lanes: ({})
    // `sticky` ops (a slider's final value, a release) are never replaced by later ones.
    function applyOp(command, opObj, prop, key, sticky) {
        const send = function () {
            call(command, { op: opObj }, function (ok, r) {
                if (ok && r)
                    root[prop] = r;
                if (key) {
                    const lane = root.lanes[key];
                    const next = lane && lane.queue.length > 0 ? lane.queue.shift() : null;
                    if (next)
                        next.send();
                    else
                        delete root.lanes[key];
                }
            });
        };
        if (!key)
            return send();
        const lane = lanes[key];
        if (!lane) {
            lanes[key] = { queue: [] };
            return send();
        }
        const q = lane.queue;
        if (q.length > 0 && !q[q.length - 1].sticky)
            q.pop();
        q.push({ send: send, sticky: !!sticky });
    }
    function op(command, opObj, cb) {
        return call(command, { op: opObj }, cb);
    }

    function applyEvent(name, p) {
        switch (name) {
        case "media-changed":
            media = p.nowPlaying;
            break;
        case "lyrics-changed":
            lyrics = p;
            break;
        case "launcher-changed":
            launcher = p;
            break;
        case "approval-changed":
            acceptApproval(p);
            break;
        case "notification-popups":
            acceptPopups(p);
            break;
        case "service-status":
            acceptNotificationService(p);
            break;
        case "notification-snapshot":
            notifications = p.items || [];
            break;
        case "notification-received":
            notifications = [p].concat(notifications.filter(n => n.id !== p.id));
            break;
        case "notification-closed":
            notifications = notifications.filter(n => n.id !== p.id);
            break;
        case "island-state-changed":
            if (p.rev !== undefined)
                stateRev = p.rev;
            if (p.dnd !== undefined)
                islandDnd = !!p.dnd;
            if (p.gameMode !== undefined)
                gameMode = !!p.gameMode;
            break;
        case "settings-changed":
            settings = p;
            break;
        case "mixer-changed":
            mixer = p;
            break;
        case "brightness-changed":
            brightness = p;
            break;
        case "downloads-changed":
            downloads = p;
            break;
        case "transfers-changed":
            transfers = p;
            break;
        case "shelf-changed":
            shelf = p;
            break;
        case "autoclicker-changed":
            autoclicker = p;
            break;
        case "toggles-changed":
            toggles = p;
            break;
        case "tiles-changed":
            tiles = p;
            break;
        case "timer-changed":
            timer = p;
            break;
        case "scratchpad-changed":
            acceptScratchpad(p);
            break;
        default:
            break;
        }
    }

    Connections {
        target: Backend

        function onResult(requestId, ok, payloadJson) {
            const cb = root.pending[requestId];
            if (!cb)
                return;
            delete root.pending[requestId];
            let parsed = null;
            try {
                parsed = JSON.parse(payloadJson);
            } catch (e) {
                parsed = null;
            }
            cb(ok, parsed);
        }

        function onEvent(name, payloadJson) {
            if (name === "terminal-event")
                return;
            try {
                root.applyEvent(name, JSON.parse(payloadJson));
            } catch (e) {
                console.warn("ViewData: bad event " + name + ": " + e);
            }
        }
    }

    Component.onCompleted: {
        // Other harness modes (p3-bridge) count every request id themselves; stay out of their way.
        if (Backend.test_mode !== "" && Backend.test_mode !== "p6-render")
            return;
        call("island_bootstrap", {}, function (ok, snap) {
            if (!ok || !snap)
                return;
            media = snap.media;
            lyrics = snap.lyrics;
            if (snap.state && snap.state.rev !== undefined)
                stateRev = snap.state.rev;
            notifications = snap.notifications || [];
            acceptNotificationService(snap.capabilities?.notificationsStatus);
            if (snap.settings)
                settings = snap.settings;
            if (snap.state && snap.state.dnd !== undefined)
                islandDnd = !!snap.state.dnd;
            if (snap.state && snap.state.gameMode !== undefined)
                gameMode = !!snap.state.gameMode;
            if (snap.apps) {
                timer = snap.apps.timer;
                acceptScratchpad(snap.apps.scratchpad);
                mixer = snap.apps.mixer;
                brightness = snap.apps.brightness;
                downloads = snap.apps.downloads;
                transfers = snap.apps.transfers;
                shelf = snap.apps.shelf;
                autoclicker = snap.apps.autoclicker;
                toggles = snap.apps.toggles;
                tiles = snap.apps.tiles;
            }
            ready = true;
        });
        call("settings_get", {}, function (ok, st) {
            if (ok && st)
                settings = st;
        });
        call("launcher_get", {}, function (ok, l) {
            if (ok && l)
                launcher = l;
        });
        call("approval_get", {}, function (ok, a) {
            if (ok)
                acceptApproval(a);
        });
        changePopup({ type: "list" });
    }
}
