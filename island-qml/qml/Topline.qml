import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

Item {
    id: root
    height: 42
    implicitHeight: 42

    property string clockText: ""
    property string dateText: ""

    function updateClock() {
        const now = new Date();
        clockText = Qt.formatTime(now, Theme.hour_format === "h12" ? "hh:mm AP" : "hh:mm");
        dateText = Qt.formatDate(now, "ddd, MMM d");
        minuteTimer.interval = Math.max(500, 60000 - (Date.now() % 60000));
        minuteTimer.restart();
    }

    Timer {
        id: minuteTimer
        onTriggered: root.updateClock()
    }
    Component.onCompleted: updateClock()
    Connections {
        target: Theme
        function onHour_formatChanged() { root.updateClock(); }
    }

    MouseArea {
        anchors.fill: parent
        enabled: Shell.mode === "large"
        onClicked: Shell.collapse()
    }

    // island.css:17 and polish.css:64: 42px bar, 18px insets plus
    // the border, 14px gap. The standalone clock is the first flex item.
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 19
        anchors.rightMargin: 19
        spacing: 14
        visible: Shell.mode !== "still"

        Item {
            visible: !Shell.has_native_pill
            Layout.preferredWidth: clockColumn.width + 2
            Layout.fillHeight: true
        }

        MouseArea {
            visible: !Shell.has_native_pill || Shell.mode === "hover"
            Layout.preferredWidth: title.implicitWidth
            Layout.preferredHeight: 20
            cursorShape: Qt.PointingHandCursor
            onClicked: Shell.open_home()

            Text {
                id: title
                anchors.centerIn: parent
                text: "Hermes"
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: 13
            }
        }
        Item { Layout.fillWidth: true }
        MouseArea {
            visible: Shell.mode === "large"
            Layout.preferredWidth: 32
            Layout.preferredHeight: 28
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: Shell.collapse()

            Rectangle {
                anchors.fill: parent
                radius: 6
                color: parent.containsMouse ? Theme.v_hover : "transparent"
            }
            Text {
                anchors.centerIn: parent
                text: "\u2212"
                color: Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: 22
            }
        }
    }

    MouseArea {
        id: clockArea
        readonly property bool notch: Shell.has_native_pill
        width: notch ? Shell.native_pill_w : clockColumn.width + 2
        height: notch ? Shell.native_pill_h : clockColumn.height + 6
        x: notch ? (root.width - width) / 2 + Theme.companion_shift
                 : Shell.mode === "still" ? (root.width - width) / 2 : 19
        y: notch ? 0 : (root.height - height) / 2
        cursorShape: Qt.PointingHandCursor
        onClicked: Shell.open_home()

        Column {
            id: clockColumn
            anchors.centerIn: parent

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.clockText
                color: !clockArea.notch ? Theme.text_secondary : Shell.mode === "still" ? Theme.notch_text : Theme.text
                font.family: Theme.font_family
                font.pixelSize: clockArea.notch ? (Theme.show_date ? 12 : 14) : 13
                font.weight: clockArea.notch ? Font.Bold : Font.Normal
                font.features: clockArea.notch ? ({}) : ({ "tnum": 1 })
                height: clockArea.notch ? (Theme.show_date ? 14 : 18) : 15.6
                verticalAlignment: Text.AlignVCenter
            }
            Text {
                visible: Theme.show_date
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.dateText
                color: !clockArea.notch ? Theme.text_hint : Shell.mode === "still" ? Theme.notch_text : Theme.text
                font.family: Theme.font_family
                font.pixelSize: clockArea.notch ? 10 : 11
                font.weight: clockArea.notch ? Font.DemiBold : Font.Normal
                font.letterSpacing: clockArea.notch ? -0.25 : 0
                font.features: ({ "tnum": 1 })
                height: clockArea.notch ? 12 : 13.2
                verticalAlignment: Text.AlignVCenter
            }
        }
    }
}
