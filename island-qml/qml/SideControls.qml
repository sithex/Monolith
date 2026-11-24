pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import com.monolith.island 1.0

Item {
    id: root
    anchors.fill: parent

    readonly property var buttons: {
        try {
            return JSON.parse(Shell.side_buttons_json || "[]");
        } catch (e) {
            return [];
        }
    }

    Repeater {
        model: root.buttons.length

        delegate: Item {
            id: anchorItem
            required property int index
            readonly property var btn: root.buttons[anchorItem.index] || ({})
            x: anchorItem.btn.x || 0
            y: anchorItem.btn.y || 0
            width: anchorItem.btn.width || 38
            height: anchorItem.btn.height || 38
            visible: (anchorItem.btn.opacity || 0) > 0.001

            property bool hovered: false
            property bool pressed: false

            Connections {
                target: Shell
                function onModeChanged() {
                    if (Shell.mode !== "large") {
                        anchorItem.hovered = false;
                        anchorItem.pressed = false;
                    }
                }
            }

            // Liquid drop neck connecting circle to island body
            Shape {
                anchors.fill: parent
                opacity: anchorItem.btn.opacity || 0
                visible: (anchorItem.btn.neckPath || "") !== ""
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    fillColor: Theme.background
                    strokeColor: "transparent"
                    strokeWidth: 0
                    PathSvg {
                        path: anchorItem.btn.neckPath || ""
                    }
                }
            }

            // Emerging circle button
            Item {
                id: emergence
                width: parent.width
                height: parent.height
                x: anchorItem.btn.poseX || 0
                y: anchorItem.btn.poseY || 0
                opacity: anchorItem.btn.opacity || 0
                scale: (anchorItem.btn.scale || 1) * (anchorItem.pressed ? 0.97 : (anchorItem.hovered && anchorItem.btn.interactive ? 1.04 : 1.0))

                Behavior on scale {
                    enabled: !Theme.reduce_motion
                    NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                }

                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: {
                        if (anchorItem.pressed) {
                            return Qt.tint(Theme.background, Qt.rgba(Qt.color(Theme.accent).r, Qt.color(Theme.accent).g, Qt.color(Theme.accent).b, 0.22));
                        }
                        if (anchorItem.hovered && anchorItem.btn.interactive) {
                            return Qt.tint(Theme.background, Qt.rgba(1, 1, 1, 0.14));
                        }
                        const bg = Qt.color(Theme.background);
                        const alpha = Theme.translucent ? (1.0 - Theme.glass_strength) : 1.0;
                        return Qt.rgba(bg.r, bg.g, bg.b, alpha);
                    }
                    border.width: 1
                    border.color: {
                        if (anchorItem.pressed || anchorItem.btn.lit) return Theme.accent;
                        if (anchorItem.hovered && anchorItem.btn.interactive) {
                            const ac = Qt.color(Theme.accent);
                            return Qt.rgba(ac.r, ac.g, ac.b, 0.55);
                        }
                        return Theme.island_border === "transparent" ? Theme.v_stroke_hi : Theme.island_border;
                    }

                    IslandIcon {
                        anchors.centerIn: parent
                        name: anchorItem.btn.icon || "spark"
                        active: !!anchorItem.btn.lit
                        size: Math.min(20, parent.width * 0.46)
                        tintColor: anchorItem.btn.lit ? Theme.accent : (Theme.is_light ? Theme.text : "#e6ffffff")
                        scale: anchorItem.pressed ? 0.9 : (anchorItem.hovered && anchorItem.btn.interactive ? 1.08 : 1.0)

                        Behavior on scale {
                            enabled: !Theme.reduce_motion
                            NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        enabled: !!anchorItem.btn.interactive
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: anchorItem.hovered = true
                        onExited: {
                            anchorItem.hovered = false;
                            anchorItem.pressed = false;
                        }
                        onPressed: anchorItem.pressed = true
                        onReleased: anchorItem.pressed = false
                        onCanceled: anchorItem.pressed = false
                        onClicked: {
                            if (anchorItem.btn.isBack) {
                                Shell.go_back();
                            } else {
                                Shell.run_side_action(anchorItem.btn.actionJson || "{}");
                            }
                        }
                    }
                }
            }
        }
    }
}
