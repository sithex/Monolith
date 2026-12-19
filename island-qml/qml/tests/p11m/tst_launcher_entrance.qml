pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"

Item {
    width: 550
    height: 300

    LauncherView {
        id: launcher
        anchors.fill: parent
        viewData: ({ launcher: { editing: false, items: [
            "terminal", "monitor", "ai", "agents", "settings", "music"
        ].map(id => ({ id, view: id, enabled: true, known: true })) } })
    }

    TestCase {
        name: "LauncherEntrance"
        when: windowShown

        function init() {
            // The shared Shell starts on the launcher. Start off-page so
            // forceActive really enters the page and starts the wave.
            Shell.view = "terminal";
            launcher.forceActive = false;
            Theme.reduce_motion = false;
            verify(!launcher.pageActive);
        }
        function cleanup() {
            launcher.forceActive = false;
            Theme.reduce_motion = true;
            Shell.view = "launcher";
        }
        function face(id) {
            return launcher.tileById(id).children[0];
        }
        function test_tilesRippleIntoTheirExistingSlots() {
            const first = launcher.tileById("ai");
            const edge = launcher.tileById("terminal");
            const last = launcher.tileById("music");
            const slot = Qt.point(first.x, first.y);
            const gridHeight = launcher.implicitHeight;
            launcher.forceActive = true;
            verify(face("ai").opacity < 1, "Apps should start with an entrance pose");
            verify(face("ai").scale < 1);
            verify(face("music").mapToItem(last, 50, 43).y < 43);
            tryVerify(() => face("ai").opacity > 0.1, 300);
            verify(face("ai").opacity > face("terminal").opacity, "Center tiles lead the row");
            verify(face("terminal").opacity >= face("music").opacity, "Lower rows trail the first");
            compare(first.x, slot.x);
            compare(first.y, slot.y);
            compare(launcher.implicitHeight, gridHeight);
            compare(launcher.tileIdAt(edge.x + 50, edge.y + 43, ""), "terminal");
            tryCompare(face("music"), "opacity", 1, 700);
            tryCompare(face("music"), "scale", 1, 700);
            compare(face("music").mapToItem(last, 50, 43), Qt.point(50, 43));
            launcher.forceActive = false;
            launcher.forceActive = true;
            verify(face("ai").opacity < 1, "Reopening replays the entrance");
        }
        function test_tilesStillTravelAfterPanelReveal() {
            launcher.forceActive = true;
            // A little past the point where the parent reveal is mostly opaque.
            launcher.entranceMs = 215;
            const center = launcher.tileById("ai");
            const edge = launcher.tileById("terminal");
            verify(face("ai").opacity > 0.5, "First tile is clearly visible");
            verify(face("ai").mapToItem(center, 50, 43).y < 27, "Visible tile still has a noticeable drop");
            verify(face("terminal").mapToItem(edge, 50, 43).x > 65, "Outer tiles visibly spread away from center");
            verify(face("music").opacity < 0.15, "Later tiles haven't filled the whole grid yet");
        }
        function test_clickFollowsMovingTile() {
            Shell.lastView = "";
            launcher.forceActive = true;
            launcher.entranceMs = 320;
            verify(face("music").opacity > 0.25, "Music is visible before clicking");
            const p = face("music").mapToItem(launcher, 28, 4);
            compare(launcher.tileIdAt(p.x, p.y, ""), "terminal", "The moving face overlaps the row above");
            mouseClick(launcher, p.x, p.y);
            compare(Shell.lastView, "music");

            const corner = face("music").mapToItem(launcher, 1, 1);
            mouseClick(launcher, corner.x, corner.y);
            compare(Shell.lastView, "terminal", "The transparent corner leaves the card beneath clickable");
        }
        function test_reducedMotionSkipsTileTransforms() {
            Theme.reduce_motion = true;
            launcher.forceActive = true;
            compare(face("music").opacity, 1);
            compare(face("music").scale, 1);
            compare(face("music").mapToItem(launcher.tileById("music"), 50, 43), Qt.point(50, 43));
        }
    }
}
