pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import ".." as Views

// ── AGENDA LIST ──────────────────────────────────────────────
ColumnLayout {
    id: agenda
    required property Views.CalendarView view

    visible: agenda.view.viewMode === "agenda"
    Layout.fillWidth: true
    spacing: 6

    Text {
        visible: agenda.view.agendaItems().length === 0
        text: "No events in this window"
        color: Theme.text_secondary
        font.family: Theme.font_family
        font.pixelSize: 12
    }

    Repeater {
        model: agenda.view.agendaItems()
        Rectangle {
            id: agRow
            required property var modelData
            Layout.fillWidth: true
            implicitHeight: agCol.implicitHeight + 14
            radius: 10
            color: agArea.containsMouse ? Theme.v_hover : Theme.v_fill
            border.width: 1
            border.color: Theme.v_stroke

            ColumnLayout {
                id: agCol
                anchors.fill: parent
                anchors.margins: 8
                spacing: 2

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: agRow.modelData.summary
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        Layout.fillWidth: true
                    }
                    Text {
                        text: agRow.modelData.readOnly ? "Subscription · Read-only" : "Local event"
                        color: Theme.text_hint
                        font.family: Theme.font_family
                        font.pixelSize: 10
                    }
                }

                Text {
                    text: agRow.modelData.dateLabel + " · " + (agRow.modelData.allDay ? "All day" : agRow.modelData.timeLabel)
                    color: Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 11
                }

                Text {
                    visible: agRow.modelData.location !== ""
                    text: agRow.modelData.location
                    color: Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 11
                }
            }

            MouseArea {
                id: agArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: agenda.view.eventSelection = agRow.modelData.instanceKey
            }
        }
    }
}
