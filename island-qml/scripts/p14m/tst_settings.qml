pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../qml/views/settings"
import "../qml/IconMotion.js" as Side

Item {
    id: host
    width: 240
    height: 100
    Rectangle {
        id: button
        x: 15; y: 20; width: 150; height: 36
        SettingsSectionIcon {
            id: icon
            x: 10; anchors.verticalCenter: parent.verticalCenter
            hovered: owner.containsMouse
        }
        MouseArea { id: owner; anchors.fill: parent; hoverEnabled: true }
    }
    property var samples: []
    property var ink: null
    property bool sample: false
    FrameAnimation {
        running: host.sample
        onTriggered: {
            const item = host.ink;
            const p = item.mapToItem(button, 0, 0);
            const q = item.mapToItem(button, 56, 0);
            const center = item.mapToItem(button, 28, 28);
            const bounds = item.mapToItem(button, item.boundingRect ?? Qt.rect(0, 0, 56, 56));
            host.samples.push({ms: Date.now(), animMs: elapsedTime * 1000, u: icon.hoverTime, pose: icon.hoverPose, p, q, center, bounds});
        }
    }
    function pathItem(item) {
        // Both the baseline wrapper and the fixed hierarchy lead to the Shape.
        if (item.boundingRect !== undefined && String(item).startsWith("QQuickShape"))
            return item;
        for (const child of item.children) {
            const found = pathItem(child);
            if (found) return found;
        }
        return null;
    }
    TestCase {
        name: "SettingsFrameParity"
        when: windowShown
        function test_sections_data() {
            return Object.entries({general: "settings", appearance: "pop", notch: "pop",
                companion: "pop", notifications: "bell", apps: "grid", terminal: "terminal", advanced: "pop"})
                .map(x => ({ tag: x[0], section: x[0], gesture: x[1] }));
        }
        function test_sections(data) {
            mouseMove(host, 1, 1);
            Theme.reduce_motion = false;
            icon.section = data.section;
            tryCompare(icon, "appearTime", 1, 1500);
            host.ink = host.pathItem(icon);
            verify(host.ink !== null);
            const rest = host.ink.mapToItem(button, 28, 28);
            const g = Side.hover(data.gesture), pivot = Side.origin(data.gesture);
            host.samples = [];
            host.sample = true;
            const t0 = Date.now();
            mouseMove(button, 90, 18);
            tryCompare(icon, "hovered", true);
            tryCompare(icon, "hoverTime", 1, 1600);
            const injectionElapsed = Date.now() - t0;
            host.sample = false;
            const moving = host.samples.filter(f => f.u > .05 && f.u < .97);
            verify(moving.length >= 8, "insufficient in-flight samples");
            const first = moving[0], last = moving[moving.length-1];
            const elapsed = (last.animMs - first.animMs) / (last.u - first.u);
            let drift = 0, outside = 0, matrixError = 0;
            for (const f of host.samples) {
                const want = Side.sample(g[1], f.u, true);
                const [dx, dy, degrees, scale] = want;
                const r = degrees * Math.PI / 180, c = Math.cos(r), s = Math.sin(r);
                const x = 28 + (rest.x - 20) * 56 / 20 - pivot[0];
                const y = 28 + (rest.y - 18) * 56 / 20 - pivot[1];
                const wantX = 10 + (pivot[0] + dx + scale * (x * c - y * s)) * 20 / 56;
                const wantY = 8 + (pivot[1] + dy + scale * (x * s + y * c)) * 20 / 56;
                drift = Math.max(drift, Math.hypot(f.center.x - wantX, f.center.y - wantY));
                matrixError = Math.max(matrixError, Math.hypot(f.q.x - f.p.x - 20 * scale * c, f.q.y - f.p.y - 20 * scale * s));
                const b = f.bounds;
                outside = Math.max(outside, -b.x, -b.y, b.x + b.width - button.width, b.y + b.height - button.height);
            }
            console.log("P14M_SETTINGS", data.section, JSON.stringify({elapsed, injectionElapsed, expected:g[0], frames:host.samples.length, drift, matrixError, outside}));
            console.log("P14M_SETTINGS_FRAMES", data.section, JSON.stringify(host.samples));
            verify(host.samples.length > 10);
            verify(Math.abs(elapsed - g[0]) <= 17, "hover duration " + elapsed);
            verify(drift < .1 && matrixError < .1 && outside < .5, `center drift ${drift}, matrix ${matrixError}, outside ${outside}`);
            Theme.reduce_motion = true;
            compare(icon.hoverPose, [0, 0, 0, 1]);
            mouseMove(host, 1, 1);
            compare(icon.hoverPose, [0, 0, 0, 1]);
        }
    }
}
