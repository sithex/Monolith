pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import ".." as Views

// Tile grid for choosing the island size preset.
GridLayout {
    id: tiles
    required property Views.LayoutEditor view
    objectName: "le-tiles"
    Layout.fillWidth: true
    // Qt's column layout rounds the preceding 16.5px line to 17.
    Layout.topMargin: 5.5
    Layout.bottomMargin: 7.5 // Compensate for Qt rounding in the next row placement.
    columns: 4
    uniformCellWidths: true
    columnSpacing: 8
    rowSpacing: 8

    Repeater {
        model: [
            { type: "compact", label: "Compact", icon: "compact", sub: "360 × 420" },
            { type: "spacious", label: "Spacious", icon: "spacious", sub: "520 × 640" },
            { type: "bigger", label: "Bigger", icon: "bigger", sub: "760 × 700" },
            { type: "custom", label: "Custom", icon: "resize", sub: (tiles.view.layout.preset && tiles.view.layout.preset.type === "custom") ? (tiles.view.layout.preset.width + " × " + tiles.view.layout.preset.maxHeight) : "your own" }
        ]

        Rectangle {
            id: presetTile
            required property var modelData
            readonly property bool picked: Boolean(!tiles.view.unchangedSizing && tiles.view.layout && tiles.view.layout.preset && tiles.view.layout.preset.type === modelData.type)
            Layout.fillWidth: true
            height: 82
            radius: 16
            color: picked ? Qt.alpha(Theme.accent, 0.12) : (tileMouse.containsMouse ? Theme.v_hover : Theme.v_fill)
            border.width: picked ? 1.5 : 0.5
            border.color: picked ? Theme.accent : Theme.v_stroke

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 4

                IslandIcon {
                    Layout.alignment: Qt.AlignHCenter
                    name: presetTile.modelData.icon
                    size: 20
                    tintColor: presetTile.picked ? Theme.accent : Theme.text
                }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: presetTile.modelData.label
                    color: presetTile.picked ? Theme.accent : Theme.text
                    font.family: Theme.font_family
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: presetTile.modelData.sub
                    color: Theme.text_hint
                    font.family: Theme.mono_family
                    font.pixelSize: 11
                }
            }

            MouseArea {
                id: tileMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (presetTile.modelData.type === "custom") {
                        let cur = tiles.view.savedSize();
                        tiles.view.sendOp({
                            type: "preset",
                            preset: {
                                type: "custom",
                                width: tiles.view.snap(cur.width, 300, 1800),
                                maxHeight: tiles.view.snap(cur.maxHeight, 240, 1280)
                            }
                        });
                    } else {
                        tiles.view.sendOp({ type: "preset", preset: { type: presetTile.modelData.type } });
                    }
                }
            }
        }
    }
}
