pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// .segmented: single-choice control. options = [[value, label], ...].
Rectangle {
    id: root
    property var options: []
    property string value
    signal picked(string value)
    implicitWidth: row.implicitWidth + 4
    implicitHeight: 30
    radius: 10
    color: Theme.v_fill
    Row {
        id: row
        x: 2
        y: 2
        spacing: 2
        Repeater {
            model: root.options
            delegate: Rectangle {
                id: seg
                required property var modelData
                readonly property bool on: root.value === modelData[0]
                width: segText.implicitWidth + 20
                height: 26
                radius: 10
                color: on ? Theme.v_fill_hi : "transparent"
                Text {
                    id: segText
                    anchors.centerIn: parent
                    text: seg.modelData[1]
                    color: seg.on ? Theme.text : Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 12
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (!seg.on)
                        root.picked(seg.modelData[0])
                }
            }
        }
    }
}
