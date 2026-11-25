pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// P6 shared view state: latest-value topics from Backend events plus a tiny request/reply helper.
// One instance lives in IslandSurface; views receive it through ViewPager's `viewData`.
Item {
    id: root

    property var media: null
    property var lyrics: null
    property var launcher: ({ items: [], editing: false })
    property var approval: null
    property var popups: []
    property var notifications: []
    property var timer: null
    property var scratchpad: null
    property var clipboardStatus: null
    property bool lyricsEnabled: false
    property bool ready: false
    property int stateRev: 0

    property var pending: ({})

    function call(command, args, cb) {
        const id = Backend.invoke(command, JSON.stringify(args || {}));
        if (cb)
            pending[id] = cb;
        return id;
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
            approval = p;
            break;
        case "notification-popups":
            popups = p.items || [];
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
            break;
        case "timer-changed":
            timer = p;
            break;
        case "scratchpad-changed":
            scratchpad = p;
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
            lyricsEnabled = !!(snap.settings && snap.settings.lyricsEnabled);
            if (snap.apps) {
                timer = snap.apps.timer;
                scratchpad = snap.apps.scratchpad;
            }
            ready = true;
        });
        call("launcher_get", {}, function (ok, l) {
            if (ok && l)
                launcher = l;
        });
        call("approval_get", {}, function (ok, a) {
            if (ok)
                approval = a;
        });
        call("notification_popup", { op: { type: "list" } }, function (ok, r) {
            if (ok && r && r.items)
                popups = r.items;
        });
    }
}
