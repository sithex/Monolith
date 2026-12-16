pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Compact segmented control for the Usage page: one subtle container, lighter selected chip.
// options = [[value, label], ...]; an option may carry a third entry (dot colour) for the Live chip.
Rectangle {
    id: root
    property var options: []
    property string value
    property real chipPad: 10
    signal picked(string value)
    implicitWidth: row.implicitWidth + 4
    implicitHeight: 26
    radius: 8
    color: Theme.is_light ? Qt.alpha(Theme.text, .05) : Qt.alpha(Theme.background, .38)
    border.width: 1
    border.color: Theme.is_light ? Qt.alpha(Theme.text, .10) : Qt.alpha(Theme.text, .08)
    Row {
        id: row
        x: 2; y: 2
        spacing: 1
        Repeater {
            model: root.options
            Rectangle {
                id: seg
                required property var modelData
                readonly property bool on: root.value === modelData[0]
                width: inner.implicitWidth + root.chipPad * 2
                height: 20
                radius: 6
                color: on ? Qt.alpha(Theme.text, Theme.is_light ? .10 : .12) : (ma.containsMouse ? Theme.v_hover : "transparent")
                Row {
                    id: inner
                    anchors.centerIn: parent
                    spacing: 5
                    Rectangle { visible: seg.modelData.length > 2; width: 6; height: 6; radius: 3; color: seg.modelData[2] ?? 'transparent'; anchors.verticalCenter: parent.verticalCenter }
                    P8Text { text: seg.modelData[1]; font.pixelSize: 11; font.weight: Font.Medium; color: seg.on ? Theme.text : Theme.text_secondary }
                }
                MouseArea {
                    id: ma
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (!seg.on) root.picked(seg.modelData[0])
                }
            }
        }
    }
}
