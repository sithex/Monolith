pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0
import ".." as Views
import "." as Launcher

// One launcher tile delegate: spring-positioned slot, entrance wave + wiggle face, and edit-mode badge.
Item {
    id: tile
    required property Views.LauncherView view

    readonly property alias faceItem: face
    readonly property alias cardItem: tileCard
    // Later slots enter over earlier ones, matching pointerTileAt.
    z: tile.view.entranceRunning ? Math.max(0, si) : 0
    required property string modelData
    readonly property string tid: modelData
    readonly property var item: tile.view.byId[tid]
    readonly property int si: tile.view.drawnShown.indexOf(tid)
    readonly property int hi: tile.view.drawnHidden.indexOf(tid)
    readonly property string zone: si >= 0 ? "shown" : (hi >= 0 ? "hidden" : "none")
    readonly property bool disabled: !item || !item.known || zone === "hidden"
    readonly property int slotIndex: zone === "hidden" ? hi : si
    readonly property real tx: (zone === "hidden" ? tile.view.hiddenOriginX : tile.view.shownOriginX) + (slotIndex % tile.view.cols) * 108
    readonly property real ty: (zone === "hidden" ? tile.view.hiddenOriginY : tile.view.shownOriginY) + Math.floor(slotIndex / tile.view.cols) * 94
    property real px: tx
    property real py: ty
    property real vx: 0
    property real vy: 0
    property bool moving: false
    property bool placed: false
    readonly property bool wiggle: tile.view.editing && !tile.view.fixed(item) && tile.view.dragId !== tid && tile.view.landId !== tid
    readonly property real period: .22 + periodSample * .06
    // Sampled once per tile, never per render (launcher-motion.ts wiggleTiming).
    readonly property real periodSample: Math.random()
    readonly property real phase: Math.random()
    readonly property bool lifted: tile.view.dragId === tid || tile.view.landId === tid
    readonly property bool hot: tile.view.hoveredId === tid && !disabled && tile.view.dragId === ""

    width: tile.view.tileW
    height: tile.view.tileH
    x: px
    y: py + (zone === "hidden" ? (1 - tile.view.hiddenReveal) * 8 : 0)
    visible: zone === "shown" || (zone === "hidden" && tile.view.hiddenReveal > 0)
    opacity: lifted ? 0 : (zone === "hidden" ? tile.view.hiddenReveal : 1)

    onTxChanged: retarget()
    onTyChanged: retarget()
    function retarget() {
        if (!placed || tile.view.quiet || !tile.view.pageActive || !visible) {
            px = tx;
            py = ty;
            vx = vy = 0;
            moving = false;
            return;
        }
        moving = true;
        tile.view.springsBusy = true;
    }
    Component.onCompleted: {
        px = tx;
        py = ty;
        placed = true;
    }
    onVisibleChanged: if (visible) retarget()

    // The wave lives on the face, not the slot used by the drag and click logic.
    Item {
        id: face
        anchors.fill: parent
        readonly property real columnOffset: tile.si % tile.view.cols - (tile.view.cols - 1) / 2
        readonly property real row: Math.floor(tile.si / tile.view.cols)
        // Let the shell make room before the tiles fan into it.
        readonly property real delay: 140 + Math.min(160, row * 84 + Math.abs(columnOffset) * 34)
        readonly property real progress: tile.view.quiet || tile.view.editing || tile.si < 0 ? 1
            : Math.max(0, Math.min(1, (tile.view.entranceMs - delay) / 260))
        readonly property real remaining: 1 - progress
        readonly property real travel: remaining * remaining
        opacity: 1 - Math.pow(1 - Math.min(1, progress * 1.55), 3)
        // A small overshoot on scale only; no bounce on position or layout.
        scale: 1 - 0.22 * remaining * remaining * (1 - 2.7 * progress)
        transform: Translate {
            x: -Math.max(-72, Math.min(72, face.columnOffset * 27)) * face.travel
            y: -(46 + Math.min(22, face.row * 10)) * face.travel
        }
        rotation: tile.wiggle && tile.view.wiggling ? tile.view.wiggleAngle(tile.view.wiggleClock, tile.period, tile.phase) : 0
        transformOrigin: Item.Center

        Launcher.LauncherTileCard {
            id: tileCard
            launcher: tile.view
            anchors.fill: parent
            item: tile.item
            hot: tile.hot
            disabledLook: tile.disabled
            hovered: tile.hot
            scale: feedback.pressScale
            Views.ButtonFeedback {
                id: feedback
                anchors.fill: parent
                down: tile.view.pressId === tile.tid && tile.view.dragId === ""
                corner: 12
            }
            Loader {
                // Reduced motion: no jiggle, a dashed inset outline marks edit mode instead.
                anchors.fill: parent
                active: tile.view.quiet && tile.view.editing && !tile.view.fixed(tile.item)
                sourceComponent: Launcher.LauncherDashedRect {
                    inset: 3.5
                    radius: 9
                    ink: Theme.v_stroke_hi
                }
            }
        }

        // Edit-mode badge: hide (grey minus) / show (green plus), tween(DUR.fast) in/out.
        Item {
            id: badge
            readonly property bool wanted: tile.view.editing && !!tile.item && !tile.item.locked
            property real p: wanted ? 1 : 0
            Behavior on p {
                enabled: !tile.view.quiet
                NumberAnimation {
                    duration: Math.round(150 / tile.view.speed)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: [.23, 1, .32, 1, 1, 1]
                }
            }
            visible: p > 0
            opacity: p
            scale: tile.view.quiet ? 1 : .9 + .1 * p
            x: -6
            y: -6
            width: 22
            height: 22
            z: 3
            Rectangle {
                anchors.centerIn: parent
                width: 26
                height: 26
                radius: 13
                color: Theme.background
            }
            Rectangle {
                id: badgeDisc
                anchors.fill: parent
                radius: 11
                readonly property color base: tile.zone === "shown" ? Qt.rgba(120 / 255, 120 / 255, 128 / 255, .9) : "#30d158"
                color: badgeHover.hovered ? Qt.lighter(base, 1.15) : base
                Text {
                    anchors.centerIn: parent
                    text: tile.zone === "shown" ? "−" : "+"
                    color: "#ffffff"
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                }
            }
            HoverHandler {
                id: badgeHover
                cursorShape: Qt.PointingHandCursor
            }
            MouseArea {
                anchors.fill: parent
                enabled: badge.wanted
                onClicked: tile.view.send({ type: tile.zone === "shown" ? "disable" : "enable", id: tile.tid })
            }
        }
    }
}
