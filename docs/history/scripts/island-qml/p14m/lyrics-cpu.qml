import QtQuick
import org.kde.layershell 1.0 as LayerShell
import com.monolith.island 1.0
import "../qml/views"

Window {
    id: win
    width: 760; height: 640
    visible: true
    color: "#101012"
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.exclusionZone: -1
    property int remaining: 60
    readonly property var lines: Array.from({length: 30}, (_, n) => ({text: "Lyric line " + n + " on the stage", timeMs: n * 2200}))
    QtObject {
        id: data
        property bool lyricsEnabled: true
        property var media: ({ title: "Lyric benchmark", busName: "fixture", player: "fixture", playing: false,
            artist: "Fixture", album: "", artUrl: "", durationMs: 90000, positionMs: 0, canControl: true, canSeek: true })
        property var lyrics: ({ status: "synced", lines: win.lines, activeIndex: 3 })
        function call(name, payload) {}
    }
    MusicView { id: music; width: 724; height: implicitHeight; viewData: data }
    Component.onCompleted: { Backend.test_mode = "p11m"; Theme.reduce_motion = false; }
    FrameAnimation {
        running: true
        onTriggered: {
            if (music.stage && music.implicitHeight > 0) {
                running = false;
                step.start();
            }
        }
    }
    Timer {
        id: step
        repeat: true
        interval: 520
        onTriggered: {
            --win.remaining;
            if (win.remaining === 59) console.log("P14M_CPU_BEGIN scrolling");
            if (win.remaining === 29) {
                console.log("P14M_CPU_END scrolling");
                music.visible = false;
                console.log("P14M_CPU_BEGIN hidden");
            }
            if (win.remaining === 0) {
                console.log("P14M_CPU_END hidden");
                Qt.quit();
            } else {
                data.lyrics = { status: "synced", lines: win.lines, activeIndex: 3 + (59 - win.remaining) % 18 };
            }
        }
    }
}
