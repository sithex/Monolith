pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"

// P12-M: every mixer strip, including the PipeWire filter streams (aux0,aux1 Soloist processing sink, the
// "Soloist output" stream with a media-name label, corked), must follow a vertical drag through the real
// MixerView while the backend echoes lagging values and replaces the whole mixer snapshot every 60 ms.
Item {
    id: host
    width: 760
    height: 600

    property var ops: []
    property int created: 0

    function snapshot(vols) {
        return {
            available: true, defaultSink: "alsa_output.usb", detail: "pactl-subscribe",
            sinks: [
                { index: 67, name: "alsa_output.usb", description: "USB PnP Sound Device", muted: false, volumePercent: vols.sink, channels: 2, state: "" },
                { index: 11763, name: "spotifast.soloist.7d92", description: "Spotifast Soloist processing", muted: false, volumePercent: 100, channels: 2, state: "" }
            ],
            streams: [
                { index: 11764, sinkIndex: 67, appName: "Soloist output", binary: null, pid: null, mediaName: "Soloist output", iconName: null, iconPng: null, muted: false, corked: true, volumePercent: vols.soloist },
                { index: 12135, sinkIndex: 11763, appName: "Spotify", binary: "spotify", pid: 1, mediaName: "Spotify", iconName: null, iconPng: null, muted: false, corked: true, volumePercent: vols.spotify }
            ],
            apps: []
        };
    }

    QtObject {
        id: vd
        property var vols: ({ sink: 40, soloist: 100, spotify: 100 })
        property var mixer: host.snapshot(vols)
        property var pendingEcho: []
        function call() {}
        function applyOp(cmd, opObj, prop, key, sticky) {
            host.ops = host.ops.concat([{ op: opObj, key: key, sticky: !!sticky }]);
            // the backend applies it 35 ms later and publishes a whole fresh snapshot
            pendingEcho = pendingEcho.concat([opObj]);
            echo.restart();
        }
    }
    Timer {
        id: echo
        interval: 35
        onTriggered: {
            const v = Object.assign({}, vd.vols);
            for (const o of vd.pendingEcho) {
                if (o.type === "sinkVolume")
                    v.sink = o.percent;
                else if (o.type === "streamVolume")
                    v[o.index === 11764 ? "soloist" : "spotify"] = o.percent;
            }
            vd.pendingEcho = [];
            vd.vols = v;
            vd.mixer = host.snapshot(v);
        }
    }
    // unrelated pactl events: a fresh identical snapshot while nobody changes anything
    Timer {
        interval: 60
        running: true
        repeat: true
        onTriggered: vd.mixer = host.snapshot(vd.vols)
    }

    MixerView {
        id: mv
        anchors.fill: parent
        viewData: vd
    }

    function faders(item, out) {
        for (const c of item.children) {
            if (c.holdTarget !== undefined && c.commit !== undefined)
                out.push(c);
            faders(c, out);
        }
        return out;
    }

    TestCase {
        name: "MixerStreams"
        when: windowShown

        function sorted() {
            const f = host.faders(mv, []);
            f.sort((a, b) => a.mapToItem(host, 0, 0).x - b.mapToItem(host, 0, 0).x);
            return f;
        }

        function init() {
            host.ops = [];
        }

        function drag(f, steps, dy) {
            const x0 = 26, y0 = 140;
            const grab = f.draft;
            mousePress(f, x0, y0);
            verify(f.dragging, "pressed");
            try {
                for (let i = 1; i <= steps; ++i) {
                    mouseMove(f, x0, y0 - i * dy);
                    wait(12);
                    const want = Math.max(0, Math.min(100, grab + (i * dy) / 144 * 100));
                    verify(f.dragging, "drag dropped at step " + i);
                    verify(Math.abs(f.draft - want) <= 1.5, "step " + i + ": draft " + f.draft + " vs pointer " + want);
                    verify(Math.abs(f.height - 160) < 0.5, "fader alive");
                }
            } finally {
                mouseRelease(f, x0, y0 - steps * dy);
            }
        }

        function test_layout_three_strips_distinct() {
            const f = sorted();
            compare(f.length, 3);
            for (let i = 1; i < f.length; ++i)
                verify(f[i].mapToItem(host, 0, 0).x - f[i - 1].mapToItem(host, 0, 0).x >= 52, "strips overlap");
        }

        function test_each_strip_drags_and_commits_its_own_target() {
            const names = ["Output", "Soloist output", "Spotify"];
            const want = [
                o => o.type === "sinkVolume" && o.name === "alsa_output.usb",
                o => o.type === "streamVolume" && o.index === 11764,
                o => o.type === "streamVolume" && o.index === 12135
            ];
            for (let k = 0; k < 3; ++k) {
                host.ops = [];
                const f = sorted()[k];
                // drag down from 100 / up from 40 so both directions are covered
                const start = f.draft;
                drag(f, 25, start > 60 ? -3 : 3);
                verify(host.ops.length > 2, names[k] + ": commits while dragging");
                for (const c of host.ops)
                    verify(want[k](c.op), names[k] + ": wrong op " + JSON.stringify(c.op));
                const last = host.ops[host.ops.length - 1];
                compare(last.sticky, true, names[k] + ": release is sticky/final");
                // after the echo settles the strip shows the committed value, and it is still the same item
                wait(300);
                compare(sorted()[k], f, names[k] + ": strip not re-created");
                verify(Math.abs(f.draft - last.op.percent) <= 1, names[k] + ": settled at " + f.draft);
                verify(Math.abs(f.value - last.op.percent) <= 1, names[k] + ": backend value " + f.value);
            }
        }
    }
}
