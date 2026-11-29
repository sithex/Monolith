pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../qml/views"

Item {
    id: host
    width: 724; height: 600
    QtObject {
        id: fixture
        property bool lyricsEnabled: true
        property var media: ({ player: "fixture", busName: "fixture", title: "Fixture", artists: [], artUrl: "", playing: false,
            canControl: true, canSeek: true, durationMs: 100000, positionMs: 0, volume: 1 })
        property var lyrics: ({ status: "synced", lines: [], activeIndex: null })
        function call(name, payload) { return 0; }
    }
    MusicView { id: music; width: host.width; height: implicitHeight; viewData: fixture }
    property var scroll: null
    property var frames: []
    property bool recording: false
    FrameAnimation {
        running: host.recording
        onTriggered: host.frames.push([elapsedTime * 1000, host.scroll.contentY, Date.now()])
    }
    function find(item, predicate) {
        if (predicate(item)) return item;
        for (const child of item.children) {
            const found = find(child, predicate);
            if (found) return found;
        }
        return null;
    }
    function emitIndex(index) {
        const lines = Array.from({ length: 20 }, (_, n) => ({ text: `Lyric line ${n}`, timeMs: n * 1500 }));
        fixture.lyrics = { status: "synced", lines, activeIndex: index };
    }
    TestCase {
        name: "LyricsParity"
        when: windowShown
        function initTestCase() {
            host.scroll = host.find(music, item => item.topPad !== undefined);
            verify(host.scroll !== null);
        }
        function line(n) { return host.find(host.scroll.contentItem, item => item.blurPx !== undefined && item.index === n); }
        function button(li) { return li.children.find(item => item.hot !== undefined); }
        function ease(p) {
            let low = 0, high = 1;
            for (let i = 0; i < 18; ++i) {
                const t = (low + high) / 2, q = 1 - t;
                if (3 * q*q*t*.42 + 3*q*t*t*.58 + t*t*t < p) low = t;
                else high = t;
            }
            const t = (low + high) / 2;
            return t*t*(3-2*t);
        }
        function test_follow_curve() {
            Theme.reduce_motion = true;
            host.emitIndex(1);
            tryVerify(() => host.scroll.contentY > 0);
            Theme.reduce_motion = false;
            const start = host.scroll.contentY;
            const li = line(6);
            const target = Math.round(host.scroll.topPad + li.y - host.scroll.height * .3);
            const duration = Math.min(200, Math.abs(target - start));
            host.frames = [];
            host.recording = true;
            const t0 = Date.now();
            host.emitIndex(6);
            tryVerify(() => Math.abs(host.scroll.contentY - target) <= 1, 1500);
            const t1 = Date.now();
            host.recording = false;
            let best = 1;
            for (let delay = 0; delay <= 35; ++delay) {
                let err = 0;
                for (const f of host.frames) {
                    const u = Math.max(0, Math.min(1, (f[0] - delay) / duration));
                    err += Math.pow((f[1]-start)/(target-start)-ease(u), 2);
                }
                best = Math.min(best, Math.sqrt(err / host.frames.length));
            }
            console.log("P14M_LYRIC_SCROLL", JSON.stringify({start, target, duration, elapsed:t1-t0, rmse:best, frames:host.frames}));
            verify(host.frames.length > 5, "not enough rendered frames");
            verify(host.frames[host.frames.length - 1][0] <= duration + 48 && best < .09, "WebKit follow curve");
            verify(line(6) === li, "line delegate survives replacement JSON snapshot");
        }
        function test_line_pitch_and_distance() {
            Theme.reduce_motion = false;
            host.emitIndex(0);
            const pitch = 14 + 1.24 * (host.width * .033);
            tryVerify(() => line(1) && line(1).y > line(0).y);
            console.log("P14M_LYRIC_PITCH", pitch, line(1).y - line(0).y);
            verify(Math.abs(line(1).y - line(0).y - pitch) <= 1);
            for (let i = 0; i <= 5; ++i) {
                const li = line(i), want = Math.min(4, i) * .5;
                tryCompare(li, "blurPx", want);
                tryCompare(button(li), "opacity", i === 0 ? 1 : .3);
                if (i > 0) tryCompare(li, "scale", .965);
                console.log("P14M_LYRIC_LINE", i, li.blurPx, button(li).opacity, li.scale);
            }
            Theme.reduce_motion = true;
            tryCompare(line(1), "blurPx", 0);
            tryCompare(line(1), "scale", 1);
        }
    }
}
