pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import ".." as Views

// ── MONTH GRID 7x6 ───────────────────────────────────────────
Rectangle {
    id: grid
    required property Views.CalendarView view
    required property real columnWidth

    visible: grid.view.viewMode === "month"
    Layout.fillWidth: true
    implicitHeight: monthGrid.implicitHeight + 2
    radius: 16
    color: "transparent"
    border.width: 1
    border.color: Theme.v_stroke_hi
    clip: true

    // .month-grid clips its weekday strip to its rounded 1 px border.
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 1
        height: 32
        topLeftRadius: 15
        topRightRadius: 15
        bottomLeftRadius: 0
        bottomRightRadius: 0
        color: Theme.surface
    }

    GridLayout {
        id: monthGrid
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 1
        columns: 7
        columnSpacing: 0
        rowSpacing: 0

        Repeater {
            model: ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
            Rectangle {
                id: wdCell
                required property string modelData
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: 32 // workshop-apps.css:31, 11px × 1.5 + 2 × 8px
                color: "transparent"

                Text {
                    anchors.centerIn: parent
                    text: wdCell.modelData
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 11
                    font.weight: Font.Normal
                }
            }
        }

        Repeater {
            model: grid.view.buildMonthDays()

            Rectangle {
                id: dayCell
                required property var modelData
                required property int index
                readonly property var dayEvents: grid.view.agendaItems().filter(function(ev) {
                    return ev.dayKeys.indexOf(modelData.key) >= 0;
                })

                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: Math.max(grid.columnWidth <= 420 ? 54 : 88, dayCol.implicitHeight + 9)
                color: "transparent"

                Rectangle {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 1
                    color: Theme.v_stroke
                }

                ColumnLayout {
                    id: dayCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 4
                    spacing: 4

                    Text {
                        Layout.leftMargin: 4
                        text: dayCell.modelData.label
                        color: dayCell.modelData.today ? Theme.accent : (dayCell.modelData.inMonth ? Theme.text : Theme.text_hint)
                        font.family: Theme.font_family
                        font.pixelSize: 11
                        font.weight: dayCell.modelData.today ? Font.DemiBold : Font.Normal
                    }

                    Repeater {
                        model: dayCell.dayEvents.slice(0, 3)
                        Rectangle {
                            id: evBadge
                            required property var modelData
                            Layout.fillWidth: true
                            height: 16
                            radius: 4
                            color: modelData.allDay ? Theme.primary : Theme.raised
                            border.width: 1
                            border.color: Theme.border

                            Text {
                                anchors.fill: parent
                                anchors.leftMargin: 3
                                anchors.rightMargin: 3
                                verticalAlignment: Text.AlignVCenter
                                text: evBadge.modelData.summary
                                color: evBadge.modelData.allDay ? Theme.background : Theme.text
                                font.family: Theme.font_family
                                font.pixelSize: 9
                                elide: Text.ElideRight
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: grid.view.eventSelection = evBadge.modelData.instanceKey
                            }
                        }
                    }
                }
            }
        }
    }
}
