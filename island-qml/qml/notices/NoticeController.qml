import QtQuick
import com.monolith.island 1.0
import "NoticeModel.js" as Model

// Non-visual state for the hover preview and the error notice (Tauri PreviewNotice.tsx and the
// Island.tsx error state). Owns the renderer's view of the actor state (rev-guarded, event-driven,
// seeded from island_bootstrap), the notification titles the preview needs, a one-at-a-time intent
// queue (island-state-core.ts) and the 8 s error lifetime.
//
// Terminal and notification routing is unchanged: the actor decides what a view change means; this
// only sends selectView / dismissPreview through island_dispatch, so PTY and notification history
// are never touched by a preview.
Item {
    id: root
    visible: false

    // Latest accepted IslandState ({rev, mode, view, hoverCause, terminalStarted, ...}) or null.
    property var islandState: null
    // {type: "notification", id} while a notification preview is on screen, else null.
    property var previewEvent: null
    property int storeVersion: 0
    property var store: Model.createStore()
    property string errorText: ""
    property var mutedNotice: null
    property var muteQueue: []
    property bool muteBusy: false
    property var popupPauseOwners: new Map()

    // The backend takes a boolean, not a lease. A departing hover stack must
    // not resume a popup already held by the newly mounted open banner.
    function setPopupPaused(data, owner, id, paused) {
        const owners = popupPauseOwners.get(id) || new Set();
        const wasPaused = owners.size > 0;
        if (paused) owners.add(owner);
        else owners.delete(owner);
        const stillPaused = owners.size > 0;
        if (stillPaused) popupPauseOwners.set(id, owners);
        else popupPauseOwners.delete(id);
        if (wasPaused !== stillPaused)
            data.changePopup({type: "pause", id, paused: stillPaused}, (ok, error) => {
                if (!ok) root.fail(error);
            });
    }

    // notification-mute.ts / notification-rules.ts. Keep this outside either lazy
    // presentation: moving from hover to open does not lose the Undo window.
    function mutePopup(data, app, id) {
        queueMute(data, app, id, null);
    }
    function undoMute(data) {
        if (mutedNotice)
            queueMute(data, mutedNotice.app, "", mutedNotice);
    }
    function queueMute(data, app, id, restore) {
        muteQueue.push({data, app, id, restore});
        pumpMute();
    }
    function finishMute() {
        muteBusy = false;
        pumpMute();
    }
    function pumpMute() {
        if (muteBusy || !muteQueue.length) return;
        const op = muteQueue.shift();
        muteBusy = true;
        op.data.call("settings_get", {}, function(ok, settings) {
            if (!ok || !settings) {
                root.fail(settings || "Could not read notification settings");
                root.finishMute();
                return;
            }
            const rules = (settings.notificationAppRules || []).slice();
            const index = rules.findIndex(r => r.app === op.app);
            const previous = index < 0 ? null : rules[index];
            const next = op.restore ? op.restore.previous
                : Object.assign({urgency: "app", soundId: ""}, previous,
                                {app: op.app, popup: false, sound: false});
            if (index >= 0) rules.splice(index, 1, ...(next ? [next] : []));
            else if (next) rules.push(next);
            op.data.call("settings_patch", {patch: {notificationAppRules: rules}}, function(saved, result) {
                if (saved && Backend.test_mode === "p12s-probe")
                    console.log("P14N_LIVE_RULES " + JSON.stringify({at: Date.now(), rules: result.notificationAppRules}));
                if (!saved) root.fail(result || "Could not save notification settings");
                else if (op.restore) {
                    if (root.mutedNotice === op.restore) root.mutedNotice = null;
                } else {
                    root.mutedNotice = {app: op.app, previous};
                    muteExpiry.restart();
                    op.data.changePopup({type: "dismiss", id: op.id}, function(ok, error) {
                        if (!ok) root.fail(error);
                    });
                }
                root.finishMute();
            });
        });
    }
    Timer {
        id: muteExpiry
        interval: 6500
        onTriggered: root.mutedNotice = null
    }
    onMutedNoticeChanged: { if (!mutedNotice) muteExpiry.stop(); }

    readonly property bool seeded: islandState !== null
    readonly property real rev: islandState ? islandState.rev : 0
    readonly property bool terminalStarted: islandState ? islandState.terminalStarted === true : false
    // The notification being previewed, or null (falls back to the terminal preview, as in Tauri).
    readonly property var notification: {
        const version = storeVersion;
        return previewEvent && version >= 0 ? Model.find(store, previewEvent.id) : null;
    }
    readonly property string label: Model.previewLabel(notification, terminalStarted)
    readonly property string subtitle: Model.previewSubtitle(notification)
    readonly property string target: Model.previewTarget(notification)

    property var queue: []
    property int inflight: 0
    property int bootRequest: 0

    function acceptState(next) {
        const accepted = Model.acceptState(islandState, next);
        if (accepted === islandState) return false;
        islandState = accepted;
        previewEvent = Model.nextPreviewEvent(previewEvent, accepted);
        return true;
    }
    function seedNotifications(rows) {
        if (!Array.isArray(rows)) return;
        let changed = false;
        for (const row of rows) changed = Model.applyReceived(store, row) || changed;
        if (changed) storeVersion++;
    }
    function fail(error) {
        errorText = Model.errorMessage(error);
    }
    function clearError() {
        errorText = "";
    }

    // Serialized: the next intent leaves only after the previous one settled (ok or error).
    function dispatch(intent) {
        queue = queue.concat([intent]);
        pump();
    }
    function pump() {
        if (inflight !== 0 || queue.length === 0) return;
        const intent = queue[0];
        queue = queue.slice(1);
        inflight = Backend.invoke("island_dispatch", JSON.stringify({intent: intent}));
    }
    function selectView(view) {
        dispatch({type: "selectView", view: view});
    }
    // Dismisses only the preview the user saw (its rev); a stale click cannot close a newer state.
    function dismissPreview() {
        if (!seeded) return;
        dispatch({type: "dismissPreview", rev: rev});
    }
    function openPreview() {
        if (!seeded) return;
        selectView(target);
    }

    Timer {
        interval: Model.ERROR_MS
        running: root.errorText !== ""
        onTriggered: root.clearError()
    }

    // Subscribe first (Connections below), then bootstrap: the rev guard keeps the newest state.
    Component.onCompleted: {
        if (Backend.test_mode === "" || Backend.test_mode === "p8-render")
            bootRequest = Backend.invoke("island_bootstrap", "{}");
    }

    function parseOr(payloadJson, fallback) {
        try {
            return JSON.parse(payloadJson);
        } catch (e) {
            return fallback;
        }
    }

    Connections {
        target: Backend
        function onEvent(name, payloadJson) {
            if (name !== "island-state-changed" && name !== "notification-received"
                    && name !== "notification-closed" && name !== "notification-snapshot")
                return;
            const data = root.parseOr(payloadJson, null);
            if (data === null) return;
            if (name === "island-state-changed") {
                root.acceptState(data);
            } else if (name === "notification-received") {
                if (Model.applyReceived(root.store, data)) root.storeVersion++;
            } else if (name === "notification-closed") {
                if (Model.applyClosed(root.store, data)) root.storeVersion++;
            } else if (name === "notification-snapshot") {
                if (Model.applySnapshot(root.store, data)) root.storeVersion++;
            }
        }
        function onResult(requestId, ok, payloadJson) {
            if (requestId === root.bootRequest) {
                root.bootRequest = 0;
                const data = root.parseOr(payloadJson, null);
                if (!ok) root.fail(data || "Could not load island state");
                else if (data) {
                    root.acceptState(data.state);
                    root.seedNotifications(data.notifications);
                }
            } else if (requestId === root.inflight) {
                root.inflight = 0;
                if (!ok) root.fail(root.parseOr(payloadJson, null) || "Request failed");
                root.pump();
            }
        }
    }
}
