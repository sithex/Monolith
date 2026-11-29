pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"

// P13-M: Now Playing content size vs Tauri (media.css + NowPlaying.tsx), rects measured from the Tauri DOM in
// the parity harness at a 702 px pane (scripts/p13m-capture.py --renderer tauri --probe; see P13M-STATE.md),
// all relative to .now-playing:
//   lyrics off / no stage : height 273.9  header 0..115.4  progress 129.4+24.5  transport 167.9+62  volume 243.9+30
//   volume row            : range x 57.8 w 527.3, percent x 597 w 63, lyrics toggle x 672 w 30
//   enabled + notFound    : height 311.1  note line y 287.9 h 23.2, "Turn off" x 633.5 w 68.5 h 23.2
Item {
    id: host
    width: 702
    height: 700

    QtObject {
        id: vd
        property bool lyricsEnabled: false
        property var mixer: ({ available: true, sinks: [], streams: [], defaultSink: "" })
        property var media: ({
            player: "Spotify", title: "Midnight City", artist: "M83", album: "Hurry Up, We're Dreaming",
            playing: false, positionMs: 24500, durationMs: 243000, artUrl: "",
            canControl: true, busName: "org.mpris.MediaPlayer2.spotify", status: "paused",
            rate: 1.0, sampledAtMs: Date.now(), trackId: "/t/1",
            canSeek: true, canGoNext: true, canGoPrevious: true,
            volumePercent: 64, volumeWritable: true, pid: null
        })
        property var lyrics: ({ rev: 1, status: "notFound", trackKey: "0123456789abcdef", activeIndex: null, plain: null, lines: [] })
        function call(cmd, args) {}
        function applyOp(cmd, opObj, prop, key, sticky) {}
    }

    MusicView {
        id: mv
        width: 702
        viewData: vd
    }

    function walk(item, pred, out) {
        if (pred(item))
            out.push(item);
        const ch = item.children || [];
        for (let i = 0; i < ch.length; ++i)
            walk(ch[i], pred, out);
        return out;
    }

    TestCase {
        name: "MusicSize"
        when: windowShown

        function textItem(str) {
            const r = host.walk(mv, it => it.text === str && it.visible, []);
            return r.length ? r[0] : null;
        }
        function rect(it) {
            const p = it.mapToItem(mv, 0, 0);
            return [p.x, p.y, it.width, it.height];
        }
        function near(got, want, tol, what) {
            for (let i = 0; i < 4; ++i)
                if (want[i] !== null && Math.abs(got[i] - want[i]) > tol)
                    fail(what + " rect " + JSON.stringify(got) + " vs Tauri " + JSON.stringify(want) + " (tol " + tol + ")");
        }
        function rows() {
            const cols = host.walk(mv, it => it.spacing === 14 && it.width === 702, []);
            return cols.length ? cols[0].children.filter(c => c.visible).map(c => [c.x, c.y, c.width, c.height]) : [];
        }

        function test_off_matches_tauri() {
            vd.lyricsEnabled = false;
            wait(100);
            const h = mv.implicitHeight;
            const r = rows();
            near(r[0], [0, 0, 702, 115.4], 1, "header");
            near(r[1], [0, 129.4, 702, 24.5], 1, "progress");
            near([r[2][0], r[2][1] - 2, r[2][2], r[2][3] + 4], [null, 167.9, null, 62], 1.5, "transport (incl. 2+2 margins)");
            near(rect(textItem("Midnight City")), [126, 35, 576, 26.4], 1, "title");
            near(rect(textItem("M83")), [126, 68.4, 576, 21], 1, "artist");
            near(rect(textItem("Hurry Up, We're Dreaming")), [126, 98.4 - 4, 576, 21], 1.5, "album line box");
            near(rect(textItem("64%")), [597, null, 63, null], 1, "percent");
            verify(Math.abs(h - 273.9) <= 2, "off: implicitHeight " + h + " vs Tauri 273.9");
        }

        function test_note_matches_tauri() {
            vd.lyricsEnabled = true;
            wait(100);
            const h = mv.implicitHeight;
            const b = host.walk(mv, it => it.text === "Turn off" && it.visible, []);
            verify(b.length >= 1, "Turn off shown");
            const btn = b[0];
            near(rect(btn), [633.5, 287.9 + 0, 68.5, 23.2], 1.5, "Turn off button");
            verify(Math.abs(h - 311.1) <= 2, "note: implicitHeight " + h + " vs Tauri 311.1");
        }
    }
}
