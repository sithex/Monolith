pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Shapes
import com.monolith.island 1.0

Item {
    id: root
    anchors.fill: parent
    required property ViewData viewData
    signal failed(var error)
    function parseJson(raw, fallback) {
        try { return JSON.parse(raw); } catch (e) { return fallback; }
    }
    readonly property var buttons: parseJson(Shell.side_buttons_json || "[]", [])
    readonly property real speed: Math.max(.5, Math.min(2, Theme.animation_speed / 100))

    // side-actions.ts:43–71. Read the shared backend snapshots, not the click
    // intent: a failed inhibitor request, unavailable mic, or player change
    // must not leave a lit button behind.
    function quickActive(type: string): bool {
        const media = viewData.media;
        switch (type) {
        case "toggleDnd": return Shell.dnd;
        case "toggleGameMode": return Shell.game_mode;
        case "keepAwake": return !!viewData.tiles?.keepAwake?.on;
        case "micMute": return !!viewData.toggles?.micMuted;
        case "playPause": return !!(media?.nowPlaying ?? media)?.playing;
        case "toggleAutoclicker": return !!viewData.autoclicker?.running;
        default: return false;
        }
    }
    function call(command: string, args: var, topic: string) {
        viewData.call(command, args, function(ok, result) {
            if (!ok) root.failed(result);
            else if (topic && result) root.viewData.applyEvent(topic, result);
        });
    }
    function run(action: var, wire: string, buttonCenter: point, side: string) {
        switch (action.type) {
        case "launchDesktop":
            call("desktop_app_launch", { desktopId: action.desktopId }, "");
            break;
        case "playPause": case "nextTrack": case "previousTrack":
            call("media_control", { cmd: { type: action.type === "playPause" ? "playPause"
                : action.type === "nextTrack" ? "next" : "previous" } }, "");
            break;
        case "micMute":
            if (!viewData.toggles?.micAvailable) { failed("Microphone control unavailable"); break; }
            call("toggles_command", { op: { type: "micMute", muted: !quickActive(action.type) } }, "toggles-changed");
            break;
        case "cyclePowerProfile":
            call("toggles_command", { op: { type: "cycleProfile" } }, "toggles-changed");
            break;
        case "keepAwake":
            // Tiles replies can contain the previous snapshot. The topic is
            // updated after the inhibitor cookie changes; never overwrite it
            // with the command reply if that reply arrives later.
            call("tiles_command", { op: { type: "keepAwake", on: !quickActive(action.type), durationMs: null } }, "");
            break;
        case "screenshot": case "pickColour":
            Shell.collapse();
            call("tiles_command", { op: { type: action.type } }, "");
            break;
        case "toggleAutoclicker": {
            const running = quickActive(action.type);
            if (!running) Shell.collapse();
            call("autoclicker_command", { op: { type: running ? "stop" : "start" } }, "autoclicker-changed");
            break;
        }
        default: Shell.run_side_action(wire, buttonCenter.x, buttonCenter.y, side);
        }
    }

    Repeater {
        model: root.buttons.length
        delegate: Item {
            id: anchorItem
            required property int index
            readonly property var btn: root.buttons[index] || ({})
            readonly property var action: root.parseJson(btn.actionJson || "{}", ({}))
            readonly property bool lit: root.quickActive(action.type || "")
            x: btn.x || 0
            y: btn.y || 0
            width: btn.width || 38
            height: btn.height || 38
            visible: (btn.opacity || 0) > 0.001

            Shape {
                anchors.fill: parent
                opacity: anchorItem.btn.opacity || 0
                visible: !!anchorItem.btn.neckPath
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: Theme.background
                    strokeWidth: 0
                    PathSvg { path: anchorItem.btn.neckPath || "" }
                }
            }

            Item {
                width: parent.width; height: parent.height
                x: anchorItem.btn.poseX || 0
                y: anchorItem.btn.poseY || 0
                opacity: anchorItem.btn.opacity || 0
                scale: anchorItem.btn.scale || 1

                Controls.Button {
                    id: face
                    objectName: "side-" + (anchorItem.btn.icon || "spark")
                    anchors.fill: parent
                    enabled: !!anchorItem.btn.interactive && Shell.mode === "large"
                    hoverEnabled: true
                    padding: 0
                    Accessible.name: anchorItem.btn.label || ""
                    readonly property bool hot: hovered && enabled
                    readonly property bool lit: anchorItem.lit
                    readonly property bool held: down && enabled
                    readonly property real targetScale: Theme.reduce_motion ? 1 : held ? .97 : hot ? 1.04 : 1
                    // SPRING.snappy() = visualDuration .20/speed, bounce 0.
                    property real springFrom: 1
                    property real springTo: 1
                    property real springTime: 0
                    readonly property real phase: springTime * 2 * Math.PI * root.speed / 240
                    scale: springTo + (springFrom - springTo) * Math.exp(-phase) * (1 + phase)
                    onTargetScaleChanged: {
                        const current = scale;
                        lift.stop();
                        springFrom = Theme.reduce_motion ? targetScale : current;
                        springTo = targetScale;
                        springTime = 0;
                        if (visible && !Theme.reduce_motion && Math.abs(springTo - springFrom) > .0001)
                            lift.start();
                    }
                    NumberAnimation {
                        id: lift
                        target: face; property: "springTime"; from: 0
                        to: Math.round(480 / root.speed); duration: Math.round(480 / root.speed)
                    }
                    onClicked: {
                        if (anchorItem.btn.isBack) {
                            const c = face.mapToItem(null, face.width / 2, face.height / 2);
                            Shell.hint_navigation("back", c.x, c.y);
                            Shell.go_back();
                        }
                        else root.run(anchorItem.action, anchorItem.btn.actionJson || "{}",
                                      face.mapToItem(null, face.width / 2, face.height / 2),
                                      anchorItem.btn.side || "bottom");
                    }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    InstantTooltip {
                        target: face
                        text: anchorItem.btn.tooltip || ""
                        shown: face.enabled && (face.hovered || face.visualFocus) && !face.down
                        side: anchorItem.btn.side === "left" || anchorItem.btn.side === "right" ? anchorItem.btn.side : "below"
                    }
                    background: Rectangle {
                        id: disc
                        radius: width / 2
                        color: {
                            if (anchorItem.lit)
                                return face.held ? Qt.tint(Theme.accent, "#2e000000")
                                    : face.hot ? Qt.tint(Theme.accent, "#29ffffff") : Theme.accent;
                            if (face.held) return Qt.tint(Theme.background, Qt.alpha(Theme.accent, .22));
                            if (face.hot) return Qt.tint(Theme.background, "#2effffff");
                            return Qt.alpha(Theme.background, Theme.translucent ? 1 - Theme.glass_strength : 1);
                        }
                        border.width: .75
                        border.color: anchorItem.lit ? "transparent" : face.held ? Theme.accent
                            : face.hot ? Qt.alpha(Theme.accent, .55) : Theme.v_stroke_hi
                        Behavior on color {
                            enabled: !Theme.reduce_motion
                            ColorAnimation { duration: face.held ? 60 : 200; easing.type: Easing.BezierSpline; easing.bezierCurve: [.25, .1, .25, 1, 1, 1] }
                        }
                        Behavior on border.color {
                            enabled: !Theme.reduce_motion
                            ColorAnimation { duration: face.held ? 60 : 200; easing.type: Easing.BezierSpline; easing.bezierCurve: [.25, .1, .25, 1, 1, 1] }
                        }
                        Rectangle {
                            anchors.fill: parent; anchors.margins: -5
                            radius: width / 2; color: "transparent"
                            border.width: 2; border.color: Theme.accent
                            visible: face.visualFocus
                        }
                        Rectangle {
                            id: ring
                            anchors.fill: parent; anchors.margins: -4
                            radius: width / 2; color: "transparent"
                            border.width: 1.5; border.color: Theme.accent
                            property real pulse: 0
                            scale: (anchorItem.lit ? 1 : .88) + .12 * pulse
                            opacity: anchorItem.lit ? .5 - .38 * pulse : 0
                            Behavior on opacity {
                                enabled: !Theme.reduce_motion && !ringLoop.running
                                NumberAnimation { duration: 300; easing.type: Easing.BezierSpline; easing.bezierCurve: [.23, 1, .32, 1, 1, 1] }
                            }
                            SequentialAnimation {
                                id: ringLoop
                                running: anchorItem.lit && Shell.mode === "large" && ring.visible && !Theme.reduce_motion
                                onStopped: ring.pulse = 0
                                PauseAnimation { duration: 350 }
                                SequentialAnimation {
                                    loops: Animation.Infinite
                                    NumberAnimation { target: ring; property: "pulse"; from: 0; to: 1; duration: Math.round(1300 / root.speed); easing.type: Easing.BezierSpline; easing.bezierCurve: [.42, 0, .58, 1, 1, 1] }
                                    NumberAnimation { target: ring; property: "pulse"; from: 1; to: 0; duration: Math.round(1300 / root.speed); easing.type: Easing.BezierSpline; easing.bezierCurve: [.42, 0, .58, 1, 1, 1] }
                                }
                            }
                        }
                    }
                    contentItem: Item {
                        IslandIcon {
                            anchors.centerIn: parent
                            name: anchorItem.btn.icon || "spark"
                            centerInk: true
                            hovered: face.hot
                            active: anchorItem.lit
                            size: Math.min(20, face.width * .46)
                            tintColor: active ? Theme.background : face.hot ? Theme.accent
                                : Theme.is_light ? Qt.alpha(Theme.text, .9) : "#e6ffffff"
                            scale: face.held ? .9 : face.hot ? 1.08 : 1
                            Behavior on scale {
                                enabled: !Theme.reduce_motion
                                NumberAnimation { duration: face.held ? 80 : 320; easing.type: Easing.BezierSpline; easing.bezierCurve: [.23, 1, .32, 1, 1, 1] }
                            }
                            Behavior on tintColor {
                                enabled: !Theme.reduce_motion
                                ColorAnimation { duration: face.held ? 60 : 200; easing.type: Easing.BezierSpline; easing.bezierCurve: [.25, .1, .25, 1, 1, 1] }
                            }
                        }
                    }
                }
            }
        }
    }
}
