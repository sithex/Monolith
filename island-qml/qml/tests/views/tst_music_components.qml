pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"

Rectangle {
    id: host
    width: 760
    height: 600
    color: "black"

    property var calls: []
    property string settingRow: ""

    QtObject {
        id: fixture
        property bool lyricsEnabled: true
        property var mixer: null
        readonly property var paused: ({
            player: "Spotify", title: "Midnight City", artist: "M83", album: "Hurry Up",
            playing: false, status: "paused", positionMs: 24000, durationMs: 243000, artUrl: "",
            canControl: true, busName: "org.mpris.MediaPlayer2.spotify", trackId: "/t/1",
            canSeek: true, canGoNext: true, canGoPrevious: true, volumePercent: 64, volumeWritable: true
        })
        readonly property var lines: Array.from({ length: 12 }, (_, i) => ({
            timeMs: 10000 * i, text: "Lyric line " + i
        }))
        property var media: paused
        property var lyrics: synced(1)

        function synced(index) {
            return { status: "synced", activeIndex: index, lines: lines, plain: null };
        }

        function call(cmd, args) {
            host.calls = host.calls.concat([{ cmd: cmd, args: args }]);
        }

        function applyOp(cmd, opObj, prop, key, sticky) {}
    }

    MusicView {
        id: music
        width: host.width
        height: implicitHeight
        viewData: fixture
        onOpenSetting: rowId => host.settingRow = rowId
    }

    function find(item, predicate) {
        if (predicate(item))
            return item;
        for (const child of item.children) {
            const match = find(child, predicate);
            if (match)
                return match;
        }
        return null;
    }

    TestCase {
        name: "MusicViewComponents"
        when: windowShown

        function init() {
            Theme.reduce_motion = true;
            fixture.media = fixture.paused;
            fixture.lyrics = fixture.synced(1);
            music.showLyrics = true;
            host.calls = [];
            host.settingRow = "";
            mouseMove(host, 1, host.height - 1);
        }

        function named(label) {
            return host.find(music, it => it.Accessible && it.Accessible.name === label);
        }

        function test_activity_indicator_and_equalizer_shortcut() {
            const indicator = host.find(music, it => it.children.some(child => child.boxH !== undefined));
            verify(indicator !== null);
            const bars = indicator.children.filter(child => child.boxH !== undefined);
            compare(bars.length, 5);
            compare(bars.map(bar => bar.boxH), [3, 3, 3, 3, 3]);
            verify(waitForRendering(indicator));
            const point = bars[0].mapToItem(host, 1, 6);
            const x = Math.round(point.x);
            const y = Math.round(point.y);
            const paused = grabImage(host).blue(x, y);

            fixture.media = Object.assign({}, fixture.paused, { playing: true, status: "playing" });
            compare(bars.map(bar => bar.boxH), [16, 16, 16, 16, 16]);
            verify(waitForRendering(indicator));
            tryVerify(() => grabImage(host).blue(x, y) > paused + 100, 1000, "playing bar draws above the paused dot");

            const shortcut = named("Equalizer settings");
            verify(shortcut !== null && shortcut.visible);
            mouseClick(shortcut);
            compare(host.settingRow, "equalizerEnabled");
        }

        function test_lyrics_follow_and_seek() {
            const scroller = host.find(music, it => it.topPad !== undefined && it.botPad !== undefined);
            verify(scroller !== null && scroller.visible);
            const line = host.find(scroller, it => it.text === "Lyric line 4");
            verify(line !== null);
            const previousY = scroller.contentY;
            fixture.lyrics = fixture.synced(4);
            tryVerify(() => scroller.contentY > previousY);
            compare(host.find(scroller, it => it.text === "Lyric line 4"), line);
            verify(line.visible && line.width > 0 && line.height > 0);
            tryCompare(line.parent.parent, "opacity", 1);

            mouseClick(line, 20, 10);
            compare(host.calls, [{ cmd: "media_control", args: { cmd: { type: "seek", positionMs: 40000 } } }]);
        }

        function test_transport_and_progress() {
            const play = named("Play");
            verify(play !== null && play.visible);
            verify(waitForRendering(play));
            const point = play.mapToItem(host, 29, 8);
            verify(grabImage(host).red(Math.round(point.x), Math.round(point.y)) > 200, "play disc draws its fill");

            mouseClick(play);
            compare(host.calls, [{ cmd: "media_control", args: { cmd: { type: "playPause" } } }]);
            const elapsed = host.find(music, it => it.text === "0:24");
            verify(elapsed !== null && elapsed.visible);

            fixture.media = Object.assign({}, fixture.paused, { positionMs: 61000, playing: true, status: "playing" });
            compare(elapsed.text, "1:01");
            compare(named("Pause"), play);
        }
    }
}
