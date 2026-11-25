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
                font.pixelSize: 13
            }
            // .app-stack (gap 14) of displays; each: toolbar (icon 20, name 13/600, muted 11) + 20px slider row
            Column {
                width: parent.width
                spacing: 14
                Repeater {
                    model: root.b && root.b.available ? root.b.displays : []
                    delegate: Column {
                        id: disp
                        required property var modelData
                        width: parent.width
                        spacing: 14
                        Row {
                            spacing: 8
                            height: 20
                            IslandIcon {
                                name: "monitor"
                                size: 20
                                tintColor: Theme.text
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: disp.modelData.label || disp.modelData.name
                                color: Theme.text
                                font.family: Theme.font_family
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                lineHeightMode: Text.FixedHeight
                                lineHeight: 19.5
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: disp.modelData.isInternal ? "Built-in" : "External"
                                color: Theme.text_hint
                                font.family: Theme.font_family
                                font.pixelSize: 11
                                lineHeightMode: Text.FixedHeight
                                lineHeight: 16.5
                            }
                        }
                        Text {
                            visible: disp.modelData.percent === null
                            text: "Brightness unknown"
                            color: Theme.text_hint
                            font.family: Theme.font_family
                            font.pixelSize: 13
                        }
                        // label.slider-row: gap 14, label | range (flex) | output (63px, right aligned)
                        Row {
                            visible: disp.modelData.percent !== null
                            width: parent.width
                            height: 20
                            spacing: 14
                            Text {
                                id: rowLabel
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Brightness"
                                color: Theme.text
                                font.family: Theme.font_family
                                font.pixelSize: 13
                                lineHeightMode: Text.FixedHeight
                                lineHeight: 19.5
                            }
                            RangeBar {
                                width: parent.width - rowLabel.implicitWidth - 63 - 28
                                value: disp.modelData.percent === null ? 0 : disp.modelData.percent
                                onCommit: (v, final) => {
                                    root.send({ type: "drag", name: disp.modelData.name, percent: v }, "bri:" + disp.modelData.name, final);
                                    if (final)
                                        root.send({ type: "release", name: disp.modelData.name }, "bri:" + disp.modelData.name, true);
                                }
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 63
                                horizontalAlignment: Text.AlignRight
                                text: (disp.modelData.percent === null ? 0 : disp.modelData.percent) + "%"
                                color: Theme.text_secondary
                                font.family: Theme.font_family
                                font.pixelSize: 13
                                lineHeightMode: Text.FixedHeight
                                lineHeight: 19.5
                            }
                        }
                    }
                }
            }
        }
    }
}
