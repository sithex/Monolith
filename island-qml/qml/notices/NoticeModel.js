.pragma library

// Pure logic for the hover preview and error notice (ports PreviewNotice.tsx, the Island.tsx
// error state, island-state-core.ts rev guards and notifications-core.ts bookkeeping).
// No QML imports so scripts/test-notices.mjs can exercise it under node.

var ERROR_MS = 8000;
var NOTIFICATION_CAPACITY = 200;
var TOMBSTONE_CAPACITY = 256;

// NotificationCards.tsx:16–19,195–199. The first accepted snapshot is a seed;
// moving an id that was already anywhere in the queue to the front is not an arrival.
function pickedHex(n) {
    if (n.source !== "alert" || n.appName !== "Colour picker") return "";
    var match = /^Copied (#[0-9a-f]{6})$/i.exec(n.title || "");
    return match ? match[1].toLowerCase() : "";
}

function ringsBell(previous, items) {
    if (!previous || !items.length) return false;
    var top = items[0].notification;
    return !pickedHex(top) && !previous.some(p => p.notification.id === top.id);
}

// Icon.tsx:47–69 dispatches to every mounted icon. Only reactive glyphs
// subscribe, and Icon.play itself ignores hidden and reduced-motion instances.
var iconListeners = [];

function watchIcon(icon) {
    iconListeners.push(icon);
}

function unwatchIcon(icon) {
    var index = iconListeners.indexOf(icon);
    if (index >= 0) iconListeners.splice(index, 1);
}

function pingIcon(name) {
    for (var icon of iconListeners)
        if (icon.name === name) icon.play("ping");
}

// island-state-core.ts revBefore: wrapping u32 "strictly older".
function revBefore(a, b) {
    return ((a - b) | 0) < 0;
}

// notifications-core.ts notificationRevNewer: strict wrapping-u32 ordering.
function revNewer(rev, previous) {
    var distance = (rev - previous) >>> 0;
    return distance > 0 && distance < 0x80000000;
}

// The actor's state only advances to a strictly newer rev; replies never regress it.
function acceptState(current, next) {
    if (!next || typeof next.rev !== "number") return current;
    if (current && !revBefore(current.rev, next.rev)) return current;
    return next;
}

// PreviewNotice's event ref: forgotten once the island leaves hover, replaced only by a
// notification cause (pointer/panelPill/alert keep the last notification while hovering).
function nextPreviewEvent(previous, state) {
    if (!state || state.mode !== "hover") return null;
    var cause = state.hoverCause;
    if (cause && cause.type === "notification") return {type: cause.type, id: cause.id};
    return previous || null;
}

function previewTarget(item) {
    if (!item) return "terminal";
    return item.appName === "Agents" ? "agents" : "notifications";
}

function previewLabel(item, terminalStarted) {
    if (item) return item.title;
    return terminalStarted ? "Resume terminal" : "Open terminal";
}

function previewSubtitle(item) {
    return (item ? item.appName : "Your session, one click away") + " \u2197";
}

// Island.tsx fail(): Error.message, else String(error). Backend errors are {code, message}.
function errorMessage(error) {
    if (error === null || error === undefined) return String(error);
    if (typeof error === "string") return error;
    if (typeof error.message === "string") return error.message;
    return String(error);
}

function createStore() {
    return {items: {}, tombstones: {}, tombstoneOrder: [], through: null};
}

function find(store, id) {
    return Object.prototype.hasOwnProperty.call(store.items, id) ? store.items[id] : null;
}

function count(store) {
    return Object.keys(store.items).length;
}

function evictOldest(store) {
    var oldest = null;
    for (var id in store.items) {
        if (oldest === null || store.items[id].receivedAt < store.items[oldest].receivedAt) oldest = id;
    }
    if (oldest !== null) delete store.items[oldest];
}

// notification-received, and bootstrap seeding (merge only: a seed never removes a row).
function applyReceived(store, notification) {
    if (!notification || typeof notification.id !== "string") return false;
    var id = notification.id;
    if (store.through !== null && !revNewer(notification.rev, store.through)) return false;
    var tomb = store.tombstones[id];
    if (tomb !== undefined && !revNewer(notification.rev, tomb)) return false;
    var active = find(store, id);
    if (active && !revNewer(notification.rev, active.rev)) return false;
    delete store.tombstones[id];
    store.items[id] = notification;
    if (count(store) > NOTIFICATION_CAPACITY) evictOldest(store);
    return true;
}

// notification-closed: an older close never removes a newer row; a stale one never resurrects.
function applyClosed(store, closed) {
    if (!closed || typeof closed.id !== "string") return false;
    var id = closed.id;
    if (store.through !== null && !revNewer(closed.rev, store.through)) return false;
    var active = find(store, id);
    if (active && !revNewer(closed.rev, active.rev)) return false;
    var tomb = store.tombstones[id];
    if (tomb !== undefined && !revNewer(closed.rev, tomb)) return false;
    delete store.items[id];
    if (tomb === undefined) store.tombstoneOrder.push(id);
    store.tombstones[id] = closed.rev;
    while (store.tombstoneOrder.length > TOMBSTONE_CAPACITY) {
        delete store.tombstones[store.tombstoneOrder.shift()];
    }
    return true;
}

// notification-snapshot: coalesced full ring; rows at or before its rev stop mattering.
function applySnapshot(store, snapshot) {
    if (!snapshot || !Array.isArray(snapshot.items)) return false;
    if (store.through !== null && !revNewer(snapshot.rev, store.through)) return false;
    store.items = {};
    store.tombstones = {};
    store.tombstoneOrder = [];
    store.through = snapshot.rev;
    var rows = snapshot.items.slice(0, NOTIFICATION_CAPACITY);
    for (var i = 0; i < rows.length; i++) store.items[rows[i].id] = rows[i];
    return true;
}
