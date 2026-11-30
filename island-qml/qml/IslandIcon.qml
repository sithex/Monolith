pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import com.monolith.island 1.0
import "ThemeCache.js" as ThemeCache
import "IconMotion.js" as Motion
import "notices/NoticeModel.js" as Notices

Item {
    id: root
    property string name: "spark"
    property bool active: false
    property color tintColor: Theme.text
    property real size: 20
    // Bind to the owning interaction, not the icon's small visual rect.
    property bool hovered: false
    property bool centerInk: false
    width: size
    height: size

    readonly property var paths: ThemeCache.glyphPaths(name, active, Theme)
    readonly property real speed: Math.max(.5, Math.min(2, Theme.animation_speed / 100))
    readonly property bool moving: visible && !Theme.reduce_motion
    readonly property var gesture: Motion.hover(name)
    readonly property var pivot: Motion.origin(name)
    readonly property var hoverPose: moving && hovered ? Motion.sample(gesture[1], hoverTime, true) : neutral
    readonly property var statePose: moving && stateFrames ? Motion.sample(stateFrames, stateTime, false) : neutral
    readonly property var neutral: [0, 0, 0, 1]
    property real appearTime: 1
    property real hoverTime: 0
    property real stateTime: 1
    property var stateFrames: null
    property int stateDuration: 0
    property bool initialized: false
    property real inkX: 28
    property real inkY: 28

    function measureInk() {
        if (!centerInk) return;
        let left = Infinity, top = Infinity, right = -Infinity, bottom = -Infinity;
        for (let i = 0; i < glyphs.count; ++i) {
            const path = glyphs.itemAt(i) as Shape;
            if (!path) continue;
            const box = path.boundingRect;
            if (box.width <= 0 || box.height <= 0) continue;
            left = Math.min(left, path.x + box.x);
            top = Math.min(top, path.y + box.y);
            right = Math.max(right, path.x + box.x + box.width);
            bottom = Math.max(bottom, path.y + box.y + box.height);
        }
        inkX = Number.isFinite(left) ? (left + right) / 2 : 28;
        inkY = Number.isFinite(top) ? (top + bottom) / 2 : 28;
    }
    function play(effect: string) {
        if (!initialized || !moving) return;
        stateAnimation.stop();
        stateFrames = Motion.reaction(name, effect);
        stateDuration = effect === "on" ? 520 : effect === "off" ? 320 : 640;
        stateAnimation.start();
    }
    function appear() {
        if (initialized && moving)
            appearAnimation.restart();
    }
    onActiveChanged: play(active ? "on" : "off")
    onNameChanged: {
        stateAnimation.stop();
        stateTime = 1;
        appear();
    }
    onCenterInkChanged: Qt.callLater(measureInk)
    onHoveredChanged: {
        hoverAnimation.stop();
        hoverTime = 0;
        if (moving && hovered) hoverAnimation.start();
    }
    onMovingChanged: {
        if (!moving) {
            appearAnimation.stop();
            hoverAnimation.stop();
            stateAnimation.stop();
            appearTime = 1;
            hoverTime = 0;
            stateTime = 1;
        } else {
            appear();
            if (hovered) hoverAnimation.start();
        }
    }
    readonly property bool wantsNoticePing: initialized && (name === "bell" || name === "picker")
    onWantsNoticePingChanged: {
        if (wantsNoticePing) Notices.watchIcon(root);
        else Notices.unwatchIcon(root);
    }
    Component.onDestruction: { if (wantsNoticePing) Notices.unwatchIcon(root); }
    Component.onCompleted: {
        initialized = true;
        appear();
    }
    NumberAnimation on appearTime {
        id: appearAnimation
        running: false
        from: 0; to: 1; duration: Math.round(420 / root.speed)
    }
    NumberAnimation on hoverTime {
        id: hoverAnimation
        running: false
        from: 0; to: 1; duration: Math.round(root.gesture[0] / root.speed)
    }
    NumberAnimation on stateTime {
        id: stateAnimation
        running: false
        from: 0; to: 1; duration: Math.round(root.stateDuration / root.speed)
    }

    Item {
        width: 56
        height: 56
        transformOrigin: Item.TopLeft
        scale: Math.min(root.width, root.height) / 56.0
        x: root.width / 2 - (root.centerInk ? root.inkX : 28) * scale
        y: root.height / 2 - (root.centerInk ? root.inkY : 28) * scale

        Item {
            anchors.fill: parent
            // The view-box position, gesture, state reaction and appear each
            // own a different transform, as the three SVG groups do in Icon.tsx.
            transform: [
                Scale { origin.x: root.pivot[0]; origin.y: root.pivot[1]; xScale: root.hoverPose[3]; yScale: xScale },
                Rotation { origin.x: root.pivot[0]; origin.y: root.pivot[1]; angle: root.hoverPose[2] },
                Translate { x: root.hoverPose[0]; y: root.hoverPose[1] }
            ]
            Item {
                anchors.fill: parent
                transform: [
                    Scale { origin.x: root.pivot[0]; origin.y: root.pivot[1]; xScale: root.statePose[3]; yScale: xScale },
                    Rotation { origin.x: root.pivot[0]; origin.y: root.pivot[1]; angle: root.statePose[2] },
                    Translate { x: root.statePose[0]; y: root.statePose[1] }
                ]
                Item {
                    anchors.fill: parent
                    scale: .55 + .45 * Motion.ease(root.appearTime, .34, 1.4, .64, 1)
                    opacity: Motion.ease(root.appearTime / .45, .34, 1.4, .64, 1)

                    Repeater {
                        id: glyphs
                        model: root.paths
                        onItemAdded: if (root.centerInk) Qt.callLater(root.measureInk)
                        onItemRemoved: if (root.centerInk) Qt.callLater(root.measureInk)

                        delegate: Shape {
                            id: pathItem
                            required property var modelData
                            // Icon.tsx:55–57 applies only the SVG path's own
                            // translate; most Framework7 paths already fill 0..56.
                            readonly property var offset: /translate\(\s*([-\d.]+)(?:[\s,]+([-\d.]+))?\s*\)/.exec(modelData.t || "")
                            readonly property rect inkRect: boundingRect
                            x: offset ? Number(offset[1]) : 0
                            y: offset && offset[2] !== undefined ? Number(offset[2]) : 0
                            width: 56
                            height: 56
                            antialiasing: true
                            preferredRendererType: Shape.CurveRenderer
                            onInkRectChanged: if (root.centerInk) Qt.callLater(root.measureInk)

                            ShapePath {
                                readonly property bool stroked: pathItem.modelData.stroke !== undefined && pathItem.modelData.stroke !== null
                                fillColor: !stroked || pathItem.modelData.fill ? root.tintColor : "transparent"
                                strokeColor: stroked ? root.tintColor : "transparent"
                                strokeWidth: stroked ? Number(pathItem.modelData.stroke) : 0
                                capStyle: ShapePath.RoundCap
                                joinStyle: ShapePath.RoundJoin
                                fillRule: pathItem.modelData.evenodd ? ShapePath.OddEvenFill : ShapePath.WindingFill
                                PathSvg { path: pathItem.modelData.d || "" }
                            }
                        }
                    }
                }
            }
        }
    }
}
