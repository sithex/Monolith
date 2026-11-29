pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"

// P12-M: NowPlaying polish & motion checks:
// - controls.css:25-32: solid play/pause disc, bare skip glyphs, quiet transparent 11px Turn off button
// - media.css:28-30 & motion-media.css:7-10: play/pause opacity + scale 0.55 crossfade curves (200ms vs 120ms reduced)
// - tokens/album.ts: pickAlbumColour HSL binning (distinct dominant color seed)
// - lyrics stage blur/hover-clear and line seek click, and gear button -> Shell.select_view('settings')
Item {
    id: host
    width: 760
    height: 600

    // var-typed aliases: the test stubs add lastAlbumSeed / lastView, the real singletons do not (qmllint)
    readonly property var dynTheme: Theme
    readonly property var dynShell: Shell
    property var calls: []
    property var ops: []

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
        function call(cmd, args) {
            host.calls = host.calls.concat([{ cmd: cmd, args: args }]);
        }
        function applyOp(cmd, opObj, prop, key, sticky) {
            host.ops = host.ops.concat([{ cmd: cmd, op: opObj, prop: prop, key: key, sticky: !!sticky }]);
        }
    }

    MusicView {
        id: mv
        width: 760
        height: 560
        viewData: vd
    }

    function walk(item, pred, out) {
        if (!out) out = [];
        if (pred(item)) out.push(item);
        const ch = item.children || [];
        for (let i = 0; i < ch.length; ++i)
            walk(ch[i], pred, out);
        return out;
    }

    function easeOutVal(p) {
        if (p <= 0) return 0;
        if (p >= 1) return 1;
        let lo = 0, hi = 1;
        for (let k = 0; k < 20; ++k) {
            const u = 0.5 * (lo + hi);
            const x = 3 * (1 - u) * (1 - u) * u * 0.23 + 3 * (1 - u) * u * u * 0.32 + u * u * u;
            if (x < p) lo = u; else hi = u;
        }
        const u = 0.5 * (lo + hi);
        return 1 - Math.pow(1 - u, 3);
    }

    TestCase {
        name: "MusicView"
        when: windowShown

        function init() {
            Theme.reduce_motion = false;
            Theme.animation_speed = 100;
            host.dynTheme.lastAlbumSeed = "";
            host.dynShell.lastView = "";
            host.calls = [];
            host.ops = [];
            vd.lyricsEnabled = true;
            vd.media = Object.assign({}, vd.media, { playing: false, status: "paused", artUrl: "" });
            wait(50);
        }

        function cleanup() {
            Theme.reduce_motion = true;
        }

        function test_transport_variants_and_quiet_turn_off() {
            // Find transport buttons (skip 48x46, main 58x58) and "Turn off" TextButton (26px tall, transparent quiet).
            const mainBtns = host.walk(mv, it => it.width === 58 && it.height === 58 && it.allowed === true);
            const skipBtns = host.walk(mv, it => it.width === 48 && it.height === 46 && it.allowed === true);
            verify(mainBtns.length === 1, "one 58x58 main transport button");
            verify(skipBtns.length === 2, "two 48x46 skip buttons (Tauri probe: min-width 48, height 46)");
            const mainRect = host.walk(mainBtns[0], it => it.radius === 29 && it.color !== undefined)[0];
            const skipRect = host.walk(skipBtns[0], it => it.radius === 23 && it.color !== undefined)[0];
            verify(mainRect !== undefined && skipRect !== undefined);
            verify(Qt.colorEqual(mainRect.color, Theme.text), "main disc solid Theme.text");
            verify(Qt.colorEqual(skipRect.color, "transparent"), "skip button bare transparent");

            // Check s.binary fallback matched "/usr/bin/spotify" -> volume 55% from stream!
            compare(mv.volume, 55, "playerStream matches binary basename");

            const turnOffBtns = host.walk(mv, it => it.quiet === true && it.text === "Turn off");
            verify(turnOffBtns.length >= 1, "quiet Turn off button present");
            verify(Qt.colorEqual(turnOffBtns[0].color, "transparent"), "Turn off quiet bg is transparent");
        }

        function test_play_pause_crossfade_curve() {
            const mainBtns = host.walk(mv, it => it.width === 58 && it.height === 58 && it.activeFocusOnTab !== undefined);
            const glyphs = host.walk(mainBtns[0], it => it.glyphSize === 28);
            compare(glyphs.length, 2, "play + pause 28px glyphs inside main disc");
            const playG = glyphs[0], pauseG = glyphs[1];
            compare(playG.opacity, 1);
            compare(pauseG.opacity, 0);
            verify(Math.abs(pauseG.scale - 0.55) < 0.01);

            const t0 = Date.now();
            vd.media = Object.assign({}, vd.media, { playing: true, status: "playing" });
            const samples = [];
            for (let f = 0; f < 16; ++f) {
                wait(16);
                samples.push({ dt: Date.now() - t0, po: playG.opacity, ps: playG.scale, xo: pauseG.opacity, xs: pauseG.scale });
            }
            verify(playG.opacity < 0.05 && pauseG.opacity > 0.95, "settled play->pause crossfade");
            verify(Math.abs(pauseG.scale - 1.0) < 0.03 && Math.abs(playG.scale - 0.55) < 0.03, "settled scales");
            let sq = 0;
            for (const s of samples) {
                const e = host.easeOutVal(Math.max(0, Math.min(1, s.dt / 200)));
                sq += Math.pow(s.xo - e, 2) + Math.pow((s.xs - (0.55 + 0.45 * e)) / 0.45, 2);
            }
            const rmse = Math.sqrt(sq / (2 * samples.length));
            verify(rmse < 0.18, "play->pause crossfade curve matches 200ms ease-out (rmse=" + rmse + ")");

            // Reduced motion: opacity only in 120ms, scale stays 1.
            Theme.reduce_motion = true;
            vd.media = Object.assign({}, vd.media, { playing: false, status: "paused" });
            wait(180);
            compare(pauseG.opacity, 0);
            compare(playG.opacity, 1);
            compare(pauseG.scale, 1);
            compare(playG.scale, 1);
        }

        function test_lyrics_seek_and_settings_jump() {
            // Find lyric line for timeMs=20000 and click it -> seeks player
            const seekTexts = host.walk(mv, it => it.text === "Distant line");
            verify(seekTexts.length === 1);
            mouseClick(seekTexts[0], 20, 10);
            verify(host.calls.some(c => c.cmd === "media_control" && c.args.cmd.type === "seek" && c.args.cmd.positionMs === 20000),
                   "clicking lyric line seeks to 20000ms");

            // Click settings gear -> opens settings view
            const gears = host.walk(mv, it => it.Accessible && it.Accessible.name === "Lyrics settings");
            verify(gears.length === 1);
            mouseClick(gears[0], 14, 14);
            compare(host.dynShell.lastView, "settings");
        }

        function test_artwork_corners_are_rounded() {
            // media.css:3-4: .artwork 108x108 with --radius-lg (10px) clipping the cover image.
            const redPng = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC";
            vd.lyricsEnabled = false;
            vd.media = Object.assign({}, vd.media, { artUrl: redPng });
            wait(500);
            const frames = host.walk(mv, it => it.width === 108 && it.height === 108 && it.radius === 10 && it.clip === true);
            compare(frames.length, 1, "artwork frame found");
            const img = grabImage(frames[0].parent);
            const red = (x, y) => img.red(x, y) > 200 && img.green(x, y) < 60;
            // grabImage paints on an opaque white backdrop: a rounded corner shows white, a square one shows the cover.
            verify(!red(1, 1) && !red(106, 1) && !red(1, 106) && !red(106, 106), "all four corners are cut round, not painted with the cover");
            verify(red(10, 54) && red(54, 1) && red(54, 106), "edge midpoints carry the cover");
            verify(img.red(54, 54) > 200 && img.green(54, 54) < 60, "centre shows the cover (r=" + img.red(54, 54) + " g=" + img.green(54, 54) + ")");
        }

        function test_album_sampler_hsl_bins() {
            // Vivid red 1x1 PNG data URL -> pickAlbumColour must emit red hex seed (#..)
            const redPng = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC";
            vd.media = Object.assign({}, vd.media, { artUrl: redPng });
            tryVerify(() => host.dynTheme.lastAlbumSeed !== "", 1000, "album seed emitted");
            verify(/^#ff0[0-9a-f]0[0-9a-f]$/i.test(host.dynTheme.lastAlbumSeed) || host.dynTheme.lastAlbumSeed.toLowerCase() === "#ff0000",
                   "red artwork binned to red seed (got " + host.dynTheme.lastAlbumSeed + ")");
        }
    }
}
