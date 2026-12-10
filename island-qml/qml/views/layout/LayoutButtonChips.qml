pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import ".." as Views

// Wrapping list of placed side buttons.
// polish.css:43–50: the side name and buttons share one wrapping flow.
Column {
    id: chipGroups
    required property Views.LayoutEditor view
    objectName: "le-chips"
    visible: chipGroups.view.layout && Array.isArray(chipGroups.view.layout.buttons) && chipGroups.view.layout.buttons.length > 0
    Layout.fillWidth: true
    Layout.leftMargin: 2
    Layout.rightMargin: 2
    Layout.topMargin: 10
    spacing: 6

    Repeater {
        model: ["left", "right", "bottom"]
        Flow {
            id: sideChipGroup
            required property string modelData
            readonly property var sideBtns: chipGroups.view.buttonsOnSide(modelData)
            visible: sideBtns.length > 0
            width: chipGroups.width
            spacing: 6

            Text {
                width: 52
                height: 25.59375
                verticalAlignment: Text.AlignVCenter
                text: sideChipGroup.modelData.toUpperCase()
                color: Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: 11
                font.letterSpacing: 0.66
            }

            Repeater {
                model: sideChipGroup.sideBtns
                Rectangle {
                    id: chipRect
                    required property var modelData
                    readonly property bool picked: chipGroups.view.selectedId === modelData.id
                    height: 25.59375 // 13px/1.2, 4px padding and 1px snapped border per edge
                    width: chipRow.implicitWidth + 20
                    radius: height / 2
                    color: chipMouse.containsMouse ? Theme.v_hover : Qt.rgba(1, 1, 1, 0.05)
                    border.width: picked ? 2 : 1
                    border.color: picked ? Theme.accent : Theme.v_stroke_hi

                    Row {
                        id: chipRow
                        anchors.left: parent.left
                        anchors.leftMargin: 9
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        IslandIcon {
                            name: chipGroups.view.actionIconFor(chipRect.modelData.action)
                            size: 14
                            tintColor: Theme.accent
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            text: chipRect.modelData.label || chipGroups.view.actionLabelFor(chipRect.modelData.action)
                            color: Theme.text
                            font.family: Theme.font_family
                            font.pixelSize: 13
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    MouseArea {
                        id: chipMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: chipGroups.view.selectedId = (chipGroups.view.selectedId === chipRect.modelData.id) ? "" : chipRect.modelData.id
                    }
                }
            }
        }
    }
}
