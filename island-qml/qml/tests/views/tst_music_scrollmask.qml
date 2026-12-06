pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"

// The lyrics scroll mask keeps an offscreen layer only while the lyrics stage is visible.
Item {
    id: host
    width: 760
    height: 600

    QtObject {
        id: vd
        property bool lyricsEnabled: true
        property var mixer: ({ available: true, sinks: [], streams: [{ index: 12, appName: "other-app", binary: "/usr/bin/spotify", pid: null, volumePercent: 55, muted: false }], defaultSink: "" })
        property var media: ({
            player: "spotify", title: "Midnight City", artist: "M83", album: "Hurry Up",
            playing: false, positionMs: 24000, durationMs: 243000, artUrl: "",
            canControl: true, busName: "org.mpris.MediaPlayer2.spotify", status: "paused",
            rate: 1.0, sampledAtMs: Date.now(), trackId: "/t/1",
            canSeek: true, canGoNext: true, canGoPrevious: true,
            volumePercent: 64, volumeWritable: false, pid: null
        })
        property var lyrics: ({
            rev: 1, status: "synced", trackKey: "k", activeIndex: 1, plain: null,
            lines: [
                { timeMs: 0, text: "Line zero" },
                { timeMs: 10000, text: "Active line" },
                { timeMs: 20000, text: "Distant line" },
                { timeMs: 30000, text: "Very distant line" }
            ]
        })
        function call(cmd, args) {}
        function applyOp(cmd, opObj, prop, key, sticky) {}
    }

    MusicView {
        id: mv
        width: 760
        height: 560
        viewData: vd
    }

    function walk(item, pred, out) {
        if (pred(item)) out.push(item);
        const ch = item.children || [];
        for (let i = 0; i < ch.length; ++i)
            walk(ch[i], pred, out);
        return out;
    }

    TestCase {
        name: "MusicViewScrollMaskLayer"
        when: windowShown

        function find() {
            const sc = host.walk(mv, it => it.showThumb !== undefined && it.topPad !== undefined && it.botPad !== undefined, []);
            compare(sc.length, 1, "one lyrics scroller");
            const mk = host.walk(mv, it => it.children && it.children.length === 1 && it.children[0].gradient
                && it.children[0].gradient.stops.length === 4 && it.layer !== undefined, []);
            compare(mk.length, 1, "one scrollMask");
            return { scroller: sc[0], mask: mk[0] };
        }

        function test_mask_layer_follows_stage() {
            mv.showLyrics = true;
            wait(50);
            verify(mv.stage, "stage on");
            let f = find();
            compare(f.mask.layer.enabled, true, "mask layer on with stage");
            compare(f.scroller.layer.enabled, true, "scroller effect active with stage");
            verify(f.scroller.layer.effect !== null, "OpacityMask instantiated");
            verify(f.scroller.layer.effect.maskSource !== null, "effect has a mask source");
            // ready in the same binding evaluation: both flags come from lyricsStage.visible, never stale relative to each other
            mv.showLyrics = false;
            verify(!mv.stage, "stage off");
            compare(f.mask.layer.enabled, false, "mask layer off without stage");
            compare(f.scroller.layer.enabled, false, "scroller effect off without stage");
            mv.showLyrics = true;
            compare(f.mask.layer.enabled, true, "mask layer back on");
            compare(f.scroller.layer.enabled, true, "scroller effect back on");
            verify(f.mask.layer.enabled === f.scroller.layer.enabled);
        }
    }
}
