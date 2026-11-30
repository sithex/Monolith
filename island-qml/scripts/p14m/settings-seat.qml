pragma ComponentBehavior: Bound
import QtQuick
import org.kde.layershell 1.0 as LayerShell
import com.monolith.island 1.0
import "../qml/views"
import "../qml/IconMotion.js" as Side

Window {
    id: win
    width: 1280; height: 800
    visible: true
    flags: Qt.FramelessWindowHint
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorLeft
    LayerShell.Window.exclusionZone: -1
    Component.onCompleted: {
        Backend.test_mode = "p11m";
        Theme.reduce_motion = false;
        Theme.animation_speed = 100;
    }
    SettingsView { id: wide; x: 20; y: 40; width: 700; height: 680 }
    SettingsView { id: compact; x: 800; y: 40; width: 390; height: 680 }
    property var targets: []
    property bool ready: false
    property int next: 0
    property bool announced: false
    property bool done: false
    property real first: -1
    property int frames: 0
    property real outside: 0
    property real error: 0

    function find(item, predicate, result) {
        if (predicate(item)) result.push(item);
        for (const child of item.children) find(child, predicate, result);
    }
    function discover(view) {
        const icons = [];
        find(view, item => item.visible && item.hoverPose !== undefined, icons);
        return icons.map(icon => {
            const owner = icon.parent.parent;
            const paths = [];
            find(icon, i => i.boundingRect !== undefined && String(i).startsWith("QQuickShape"), paths);
            return {icon, owner, paths, narrow: view === compact};
        });
    }
    FrameAnimation {
        running: !win.ready || win.next < win.targets.length
        onTriggered: {
            if (!win.ready) {
                const all = [...win.discover(wide), ...win.discover(compact)];
                if (all.length !== 16 || all.some(t => !t.paths.length || t.icon.appearTime < 1)) return;
                win.targets = all;
                win.ready = true;
            }
            if (win.next >= win.targets.length) return;
            const t = win.targets[win.next], i = t.icon, b = t.owner;
            if (!win.announced) {
                // Expose each compact tab (including the initially offscreen ones)
                // before input. The hover itself goes through KWin.
                const rail = b.parent.parent.parent;
                if (t.narrow && rail.contentX !== undefined)
                    rail.contentX = Math.max(0, Math.min(b.x, rail.contentWidth - rail.width));
                const p = b.mapToItem(null, b.width - 9, b.height / 2);
                console.log("P14M_TARGET", JSON.stringify({n:win.next, section:i.section,
                    x:Math.round(p.x), y:Math.round(p.y), h:b.height, size:i.width, narrow:t.narrow}));
                win.announced = true;
            }
            if (!i.hovered) {
                if (win.done) {
                    ++win.next;
                    win.announced = win.done = false;
                    win.frames = win.outside = win.error = 0;
                    win.first = -1;
                }
                return;
            }
            if (win.done) return;
            const gesture = i.gestureName ?? ({general:"settings", notifications:"bell", apps:"grid", terminal:"terminal"})[i.section] ?? "pop";
            const [expected, keys] = Side.hover(gesture);
            const [dx, dy, deg, s] = Side.sample(keys, i.hoverTime, true);
            const [ox, oy] = Side.origin(gesture);
            const a = deg * Math.PI / 180, c = Math.cos(a), sn = Math.sin(a), k = i.width / 56;
            const zero = i.mapToItem(b, 0, 0);
            for (const shape of t.paths) {
                const r = shape.mapToItem(b, shape.boundingRect);
                win.outside = Math.max(win.outside, -r.x, -r.y, r.x + r.width - b.width, r.y + r.height - b.height);
                const origin = shape.mapToItem(b, 0, 0);
                const end = shape.mapToItem(b, 56, 0);
                const x = shape.x - ox, y = shape.y - oy;
                win.error = Math.max(win.error,
                    Math.hypot(origin.x - zero.x - k * (ox + dx + s * (x*c - y*sn)), origin.y - zero.y - k * (oy + dy + s * (x*sn + y*c))),
                    Math.hypot(end.x-origin.x-i.width*s*c, end.y-origin.y-i.width*s*sn));
            }
            const now = Date.now();
            if (win.first < 0) win.first = now - i.hoverTime * expected;
            ++win.frames;
            console.log("P14M_SEAT_FRAME", win.next, now, i.hoverTime, JSON.stringify(i.hoverPose), win.outside, win.error);
            if (i.hoverTime >= 1) {
                const dt = now - win.first;
                console.log("P14M_SEAT_DONE", JSON.stringify({n:win.next, dt, expected,
                    frames:win.frames, outside:win.outside, error:win.error}));
                win.done = true;
            }
        }
    }
}
