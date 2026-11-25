pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Brightness (Brightness in VolumeMixer.tsx): one slider per display. brightness_command ops:
// drag {name, percent} while moving (latest-wins), release {name} once on release.
Item {
    id: root
    required property var viewData
    readonly property var b: viewData.brightness
    implicitHeight: body.implicitHeight

    function send(opObj, key, sticky) {
        viewData.applyOp("brightness_command", opObj, "brightness", key || null, sticky);
    }

    AppScroll {
        id: body
        anchors.fill: parent
        maxHeight: 420
        AppCard {
            width: parent.width
            title: "Brightness"
            ServiceNotice {
                width: parent.width
                visible: !root.b || !root.b.available
                icon: "sun"
                reason: root.b ? (root.b.detail || "Service unavailable") : "Waiting for the display service…"
            }
            Text {
                visible: root.b && root.b.available && root.b.displays.length === 0
                text: "No supported displays"
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 12
            }
            Repeater {
                model: root.b && root.b.available ? root.b.displays : []
                delegate: Column {
                    id: disp
                    required property var modelData
                    width: parent.width
                    spacing: 8
                    Row {
                        spacing: 8
                        IslandIcon {
                            name: "monitor"
                            size: 18
                            tintColor: Theme.text
                        }
                        Text {
                            text: disp.modelData.label || disp.modelData.name
                            color: Theme.text
                            font.family: Theme.font_family
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }
                        Text {
                            anchors.baseline: undefined
                            text: disp.modelData.isInternal ? "Built-in" : "External"
                            color: Theme.text_hint
                            font.family: Theme.font_family
                            font.pixelSize: 11
                        }
                    }
                    Text {
                        visible: disp.modelData.percent === null
                        text: "Brightness unknown"
                        color: Theme.text_hint
                        font.family: Theme.font_family
                        font.pixelSize: 12
                    }
                    Row {
                        visible: disp.modelData.percent !== null
                        width: parent.width
                        spacing: 10
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Brightness"
                            color: Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 12
                        }
                        RangeBar {
                            width: parent.width - 150
                            anchors.verticalCenter: parent.verticalCenter
                            value: disp.modelData.percent === null ? 0 : disp.modelData.percent
                            onCommit: (v, final) => {
                                root.send({ type: "drag", name: disp.modelData.name, percent: v }, "bri:" + disp.modelData.name, final);
                                if (final)
                                    root.send({ type: "release", name: disp.modelData.name }, "bri:" + disp.modelData.name, true);
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 36
                            horizontalAlignment: Text.AlignRight
                            text: (disp.modelData.percent === null ? 0 : disp.modelData.percent) + "%"
                            color: Theme.text
                            font.family: Theme.font_family
                            font.pixelSize: 12
                        }
                    }
                }
            }
        }
    }
}
