pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import com.monolith.island 1.0
import ".." as Views
import "." as Launcher

// Launcher stage: pointer/long-press handling, spring stepping, edit toolbar, shown/hidden grid slots, tiles layer and drag ghost.
Item {
    id: stage
    required property Views.LauncherView view

    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    height: stageCol.implicitHeight
    implicitHeight: stageCol.implicitHeight

    readonly property alias col: stageCol
    readonly property alias toolbar: stageToolbar
    readonly property alias shownArea: stageShownArea
    readonly property alias hiddenSection: stageHiddenSection
    readonly property alias hiddenArea: stageHiddenArea
    readonly property alias tiles: stageTiles

    function stopLongPress() {
        longPress.stop();
    }
    // qmllint disable missing-property
    // (Repeater.itemAt returns a plain Item; the delegate members are read through it on purpose.)
    function tileById(id) {
        for (let i = 0; i < stageTiles.count; ++i) {
            const t = stageTiles.itemAt(i);
            if (t && t.tid === id)
                return t;
        }
        return null;
    }
    function pointerTileAt(x, y) {
        if (!stage.view.entranceRunning)
            return tileIdAt(x, y, "");
        let hit = null;
        for (let i = stageTiles.count - 1; i >= 0; --i) {
            const t = stageTiles.itemAt(i);
            if (!t || !t.visible || t.zone === "none" || t.faceItem.opacity <= 0 || (hit && hit.z >= t.z))
                continue;
            const card = t.cardItem;
            const p = card.mapFromItem(stage, x, y);
            if (card.containsCard(p))
                hit = t;
        }
        return hit ? hit.tid : "";
    }
    function tileIdAt(x, y, skip) {
        for (let i = 0; i < stageTiles.count; ++i) {
            const t = stageTiles.itemAt(i);
            if (t && t.visible && t.zone !== "none" && t.tid !== skip && x >= t.x && x <= t.x + stage.view.tileW && y >= t.y && y <= t.y + stage.view.tileH)
                return t.tid;
        }
        return "";
    }
    // qmllint enable missing-property

    FrameAnimation {
        running: stage.view.pageActive && (stage.view.wiggling || stage.view.springsBusy || stage.view.ghostShown)
        onTriggered: {
            const dt = Math.min(.05, frameTime);
            if (stage.view.wiggling)
                stage.view.wiggleClock += dt;
            let busy = false;
            // qmllint disable missing-property
            for (let i = 0; i < stageTiles.count; ++i) {
                const t = stageTiles.itemAt(i);
                if (!t || !t.moving)
                    continue;
                const rx = stage.view.stepAxis(t.px, t.vx, t.tx, dt), ry = stage.view.stepAxis(t.py, t.vy, t.ty, dt);
                t.px = rx[0];
                t.vx = rx[1];
                t.py = ry[0];
                t.vy = ry[1];
                t.moving = !(rx[2] && ry[2]);
                busy = busy || rx[2] === false || ry[2] === false;
            }
            // qmllint enable missing-property
            if (stage.view.dragId !== "" || stage.view.landId !== "") {
                const target = stage.view.dragId !== "" && !stage.view.quiet ? 1.08 : 1;
                const sr = stage.view.stepAxis(stage.view.ghostScale * 100, stage.view.ghostScaleV, target * 100, dt);
                stage.view.ghostScale = sr[0] / 100;
                stage.view.ghostScaleV = sr[1];
                if (stage.view.landId !== "") {
                    const gx = stage.view.stepAxis(stage.view.ghostX, stage.view.ghostVX, stage.view.landX, dt), gy = stage.view.stepAxis(stage.view.ghostY, stage.view.ghostVY, stage.view.landY, dt);
                    stage.view.ghostX = gx[0];
                    stage.view.ghostVX = gx[1];
                    stage.view.ghostY = gy[0];
                    stage.view.ghostVY = gy[1];
                    if (gx[2] && gy[2] && sr[2])
                        stage.view.landId = "";
                }
                stage.view.dragSampled(stage.view.dragId !== "" ? stage.view.dragId : stage.view.landId, stage.view.ghostX, stage.view.ghostY, stage.view.ghostScale);
            }
            stage.view.springsBusy = busy;
        }
    }

    Timer {
        id: longPress
        interval: 450
        repeat: false
        onTriggered: {
            const id = stage.view.pressId;
            if (id === "")
                return;
            const item = stage.view.byId[id];
            stage.view.pressArmed = true;
            stage.view.suppressClick = true;
            stage.view.send({ type: "begin" });
            if (!stage.view.fixed(item))
                stage.view.pickUp(id, stage.view.pressX, stage.view.pressY);
        }
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        z: -1
        hoverEnabled: true
        preventStealing: true
        acceptedButtons: Qt.LeftButton
        readonly property var hovered: stage.view.hoveredId !== "" ? stage.view.byId[stage.view.hoveredId] : null
        cursorShape: stage.view.dragId !== "" ? Qt.ClosedHandCursor
            : (stage.view.editing ? (stage.view.hoveredId !== "" ? Qt.OpenHandCursor : Qt.ArrowCursor)
            : (stage.view.hoveredId !== "" && stage.view.tileById(stage.view.hoveredId)?.zone !== "hidden" && !!hovered?.known ? Qt.PointingHandCursor : Qt.ArrowCursor))
        onPressed: m => {
            const id = stage.view.pointerTileAt(m.x, m.y);
            stage.view.pressX = m.x;
            stage.view.pressY = m.y;
            stage.view.suppressClick = false;
            stage.view.pressArmed = false;
            stage.view.pressId = id;
            if (id === "")
                return;
            const t = stage.view.tileById(id), item = stage.view.byId[id];
            if (stage.view.fixed(item) && stage.view.editing) {
                stage.view.pressId = "";
                return;
            }
            stage.view.pressArmed = stage.view.editing;
            if (!stage.view.editing && t && t.zone === "shown")
                longPress.restart();
        }
        onPositionChanged: m => {
            stage.view.hoveredId = containsMouse ? stage.view.pointerTileAt(m.x, m.y) : "";
            if (!pressed)
                return;
            if (stage.view.dragId !== "") {
                stage.view.dragMove(m.x, m.y);
                return;
            }
            if (stage.view.pressId === "" || Math.hypot(m.x - stage.view.pressX, m.y - stage.view.pressY) <= 6)
                return;
            if (stage.view.pressArmed && !stage.view.fixed(stage.view.byId[stage.view.pressId])) {
                longPress.stop();
                stage.view.pickUp(stage.view.pressId, m.x, m.y);
                stage.view.dragMove(m.x, m.y);
            } else {
                longPress.stop();
                stage.view.pressId = "";
                stage.view.suppressClick = true;
            }
        }
        onExited: stage.view.hoveredId = ""
        onReleased: m => {
            longPress.stop();
            if (stage.view.dragId !== "") {
                stage.view.drop();
            } else if (stage.view.pressId !== "" && !stage.view.suppressClick && !stage.view.editing) {
                const t = stage.view.tileById(stage.view.pressId);
                if (t && t.zone === "shown")
                    stage.view.navigate(stage.view.pressId);
            } else if (stage.view.pressId === "" && !stage.view.suppressClick && stage.view.editing
                       && !stage.view.inside(stage.view.hiddenRect(), m.x, m.y) && Math.hypot(m.x - stage.view.pressX, m.y - stage.view.pressY) <= 6) {
                // Tap on empty space leaves edit mode like Done.
                stage.view.send({ type: "commit" });
            }
            stage.view.pressId = "";
            stage.view.suppressClick = false;
        }
        onCanceled: {
            longPress.stop();
            if (stage.view.dragId !== "")
                stage.view.drop();
            stage.view.pressId = "";
        }
    }

    Column {
        id: stageCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: 10

        Row {
            id: stageToolbar
            visible: stage.view.editing
            spacing: 6
            width: parent.width
            Text {
                text: "Drag to arrange · drop in Hidden to hide"
                color: Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: 13
                anchors.verticalCenter: parent.verticalCenter
            }
            Views.Pill {
                text: "Cancel"
                onClicked: stage.view.send({ type: "cancel" })
            }
            Views.Pill {
                text: "Done"
                primary: true
                onClicked: stage.view.send({ type: "commit" })
            }
        }

        Item {
            id: stageShownArea
            width: parent.width
            height: stage.view.shownRows > 0 ? stage.view.shownRows * 94 - 8 : 0
        }

        Column {
            id: stageHiddenSection
            visible: stage.view.hiddenReveal > 0 || stage.view.editing
            width: parent.width
            opacity: stage.view.hiddenReveal
            topPadding: (1 - stage.view.hiddenReveal) * 8
            Rectangle {
                id: stageHiddenArea
                width: parent.width
                height: Math.max(102, stage.view.hiddenGridTop + (stage.view.hiddenRows > 0 ? stage.view.hiddenRows * 94 - 8 : 0) + 8)
                radius: 16
                color: stage.view.overHidden ? Qt.alpha(Theme.text, 0.06) : Qt.alpha(Theme.text, Theme.is_light ? 0.025 : 0.025)
                Behavior on color {
                    enabled: !stage.view.quiet
                    ColorAnimation { duration: 200 }
                }
                // `.app-section-label`: 11 px caps with a hairline after the text.
                Row {
                    x: (parent.width - stage.view.gridWidth) / 2
                    y: 12
                    width: stage.view.gridWidth
                    spacing: 8
                    Text {
                        id: sectionLabel
                        text: "HIDDEN APPS"
                        color: Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.4
                    }
                    Rectangle {
                        width: parent.width - sectionLabel.width - 8
                        height: 1
                        anchors.verticalCenter: sectionLabel.verticalCenter
                        color: Theme.v_stroke_hi
                    }
                }
                Loader {
                    anchors.fill: parent
                    active: stage.view.overHidden
                    sourceComponent: Launcher.LauncherDashedRect {
                        inset: .5
                        radius: 16
                        ink: Qt.alpha(Theme.text, .35)
                    }
                }
            }
        }
    }

    // One tile per app, positioned on its slot by the spring (Launcher.tsx `layout` + SPRING.ui()).
    Item {
        id: tilesLayer
        anchors.fill: parent
        Repeater {
            id: stageTiles
            model: stage.view.allIds
            delegate: Launcher.LauncherTile {
                view: stage.view
            }
        }
    }

    // Ghost of the lifted tile (`.drag-ghost`): follows the pointer, scales 1.08, lands with velocity.
    Loader {
        active: stage.view.ghostShown
        z: 10
        sourceComponent: Item {
            x: stage.view.ghostX
            y: stage.view.ghostY
            width: stage.view.tileW
            height: stage.view.tileH
            Item {
                anchors.fill: parent
                scale: stage.view.ghostScale
                RectangularShadow {
                    anchors.fill: parent
                    offset.y: 16
                    radius: 12
                    blur: 40
                    color: Qt.rgba(0, 0, 0, .5)
                }
                Launcher.LauncherTileCard {
                    launcher: stage.view
                    anchors.fill: parent
                    item: stage.view.byId[stage.view.dragId !== "" ? stage.view.dragId : stage.view.landId]
                    ghost: true
                }
            }
        }
    }
}
