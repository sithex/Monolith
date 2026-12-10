pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views" as Views
import "../../views/launcher" as Launcher

Rectangle {
    id: host
    width: 640
    height: 600
    color: "black"

    property var ops: []

    function makeViewData(editing, items) {
        return {
            launcher: { rev: 1, editing: editing, items: items },
            view: "launcher",
            op: function (cmd, opObj, cb) {
                host.ops = host.ops.concat([{ cmd: cmd, op: opObj }]);
                if (cb)
                    cb(true, {});
            }
        };
    }

    function baseItems() {
        return [
            { id: "terminal", label: "Hermes", icon: "terminal", view: "terminal", enabled: true, locked: true, known: true, order: 0 },
            { id: "settings", label: "Settings", icon: "settings", view: "settings", enabled: true, locked: true, known: true, order: 1 },
            { id: "monitor", label: "Monitor", icon: "monitor", view: "monitor", enabled: true, locked: false, known: true, order: 2 },
            { id: "music", label: "Music", icon: "music", view: "music", enabled: true, locked: false, known: true, order: 3 },
            { id: "shelf", label: "Shelf", icon: "clipboard", view: "shelf", enabled: false, locked: false, known: true, order: 4 }
        ];
    }

    function find(item, predicate) {
        if (!item)
            return null;
        if (predicate(item))
            return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const hit = find(kids[i], predicate);
            if (hit)
                return hit;
        }
        return null;
    }

    function findVisible(item, predicate) {
        if (!item || !item.visible)
            return null;
        if (predicate(item))
            return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const hit = findVisible(kids[i], predicate);
            if (hit)
                return hit;
        }
        return null;
    }

    Component {
        id: launcherComp
        Views.LauncherView {
            width: 560
            height: implicitHeight
            forceActive: true
        }
    }

    TestCase {
        name: "LauncherComponents"
        when: windowShown

        function init() {
            Theme.reduce_motion = true;
            Shell.lastView = "";
            host.ops = [];
        }

        function cleanup() {
            Theme.reduce_motion = true;
            Shell.lastView = "";
        }

        function test_tile_card_renders_and_navigates() {
            const launcher = createTemporaryObject(launcherComp, host, {
                viewData: host.makeViewData(false, host.baseItems())
            });
            verify(launcher !== null);
            verify(waitForRendering(launcher));
            tryVerify(() => launcher.implicitHeight > 0);

            const stage = host.find(launcher, it => it instanceof Launcher.LauncherStage);
            verify(stage !== null);

            const monitorTile = launcher.tileById("monitor");
            verify(monitorTile instanceof Launcher.LauncherTile);
            verify(monitorTile.visible);
            compare(monitorTile.zone, "shown");
            verify(monitorTile.cardItem instanceof Launcher.LauncherTileCard);
            verify(host.find(monitorTile.cardItem, it => typeof it.text === "string" && it.text.length > 0) !== null);

            const shelfTile = launcher.tileById("shelf");
            verify(shelfTile instanceof Launcher.LauncherTile);
            compare(shelfTile.zone, "hidden");
            verify(!shelfTile.visible);

            const tileCenter = monitorTile.mapToItem(host, monitorTile.width / 2, monitorTile.height / 2);
            const img = grabImage(host);
            const px = img.pixel(Math.round(tileCenter.x), Math.round(tileCenter.y));
            verify(px !== Qt.rgba(0, 0, 0, 1), "rendered tile card is non-black over black host");

            mouseClick(launcher, monitorTile.x + monitorTile.width / 2, monitorTile.y + monitorTile.height / 2);
            compare(Shell.lastView, "monitor");
        }

        function test_edit_mode_toolbar_badges_and_dashed_outline() {
            const launcher = createTemporaryObject(launcherComp, host, {
                viewData: host.makeViewData(true, host.baseItems())
            });
            verify(launcher !== null);
            compare(launcher.hiddenReveal, 1);
            tryVerify(() => launcher.implicitHeight > 0);
            // Wait for layout, not a frame: once settled, the static edit scene may not draw a
            // new frame, so waitForRendering() timed out here on every run.
            verify(waitForItemPolished(launcher));

            const stage = host.find(launcher, it => it instanceof Launcher.LauncherStage);
            verify(stage !== null);
            verify(stage.toolbar.visible);
            verify(stage.hiddenSection.visible);

            const cancelBtn = host.find(stage.toolbar, it => it.text === "Cancel" && typeof it.clicked === "function");
            const doneBtn = host.find(stage.toolbar, it => it.text === "Done" && typeof it.clicked === "function");
            verify(cancelBtn !== null);
            verify(doneBtn !== null);

            // Reduced motion shows LauncherDashedRect on movable tiles, not on fixed terminal.
            const monitorTile = launcher.tileById("monitor");
            const terminalTile = launcher.tileById("terminal");
            const shelfTile = launcher.tileById("shelf");
            verify(shelfTile.visible);
            verify(host.find(monitorTile, it => it instanceof Launcher.LauncherDashedRect) !== null);
            verify(host.find(terminalTile, it => it instanceof Launcher.LauncherDashedRect) === null);

            // Badges: unlocked shown has "-", unlocked hidden has "+", locked has no visible badge.
            const minusText = host.findVisible(monitorTile, it => typeof it.text === "string" && it.text === "−");
            const plusText = host.findVisible(shelfTile, it => typeof it.text === "string" && it.text === "+");
            const lockedMinus = host.findVisible(terminalTile, it => typeof it.text === "string" && it.text === "−");
            verify(minusText !== null);
            verify(plusText !== null);
            verify(lockedMinus === null);

            const minusPos = minusText.mapToItem(launcher, minusText.width / 2, minusText.height / 2);
            mouseClick(launcher, minusPos.x, minusPos.y);
            compare(host.ops.length, 1);
            compare(host.ops[0].op, { type: "disable", id: "monitor" });

            const plusPos = plusText.mapToItem(launcher, plusText.width / 2, plusText.height / 2);
            mouseClick(launcher, plusPos.x, plusPos.y);
            compare(host.ops.length, 2);
            compare(host.ops[1].op, { type: "enable", id: "shelf" });

            cancelBtn.clicked();
            compare(host.ops[2].op, { type: "cancel" });

            doneBtn.clicked();
            compare(host.ops[3].op, { type: "commit" });
        }

        function test_drag_to_hidden_spawns_ghost_dashed_rect_and_disables() {
            const launcher = createTemporaryObject(launcherComp, host, {
                viewData: host.makeViewData(true, host.baseItems())
            });
            verify(launcher !== null);
            verify(waitForRendering(launcher));
            tryVerify(() => launcher.implicitHeight > 0);

            const stage = host.find(launcher, it => it instanceof Launcher.LauncherStage);
            verify(stage !== null);

            const samples = [];
            launcher.dragSampled.connect((id, x, y, scale) => {
                samples.push({ id: id, x: x, y: y, scale: scale });
            });

            const musicTile = launcher.tileById("music");
            const startX = musicTile.x + musicTile.width / 2;
            const startY = musicTile.y + musicTile.height / 2;
            const dropX = stage.hiddenArea.x + stage.hiddenArea.width / 2;
            const dropY = stage.hiddenSection.y + stage.hiddenArea.y + stage.hiddenArea.height / 2;

            mousePress(launcher, startX, startY);
            mouseMove(launcher, startX + 12, startY + 12);
            compare(launcher.dragId, "music");
            verify(launcher.ghostShown);
            verify(samples.length >= 1);
            compare(musicTile.opacity, 0);

            mouseMove(launcher, dropX, dropY);
            verify(launcher.overHidden);
            const dropOutline = host.find(stage.hiddenArea, it => it instanceof Launcher.LauncherDashedRect);
            verify(dropOutline !== null && dropOutline.visible);

            mouseRelease(launcher, dropX, dropY);
            compare(launcher.dragId, "");
            verify(!launcher.overHidden);
            compare(host.ops.length, 1);
            compare(host.ops[0].op, { type: "disable", id: "music" });
        }

        function test_empty_tap_in_edit_mode_commits() {
            const launcher = createTemporaryObject(launcherComp, host, {
                viewData: host.makeViewData(true, host.baseItems())
            });
            verify(launcher !== null);
            verify(waitForRendering(launcher));
            tryVerify(() => launcher.implicitHeight > 0);

            const stage = host.find(launcher, it => it instanceof Launcher.LauncherStage);
            verify(stage !== null);

            // Tap far right of the shown row (outside any tile and outside hiddenSection).
            const emptyX = stage.width - 4;
            const emptyY = stage.shownArea.y + 10;
            mouseClick(launcher, emptyX, emptyY);
            compare(host.ops.length, 1);
            compare(host.ops[0].op, { type: "commit" });
        }
    }
}
