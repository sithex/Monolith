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
        if (Theme.hour_format === "h12") {
            let h = now.getHours() % 12;
            if (h === 0) h = 12;
            const m = now.getMinutes();
            const ampm = now.getHours() >= 12 ? "PM" : "AM";
            clockText = (h < 10 ? "0" : "") + h + ":" + (m < 10 ? "0" : "") + m + " " + ampm;
        } else {
            const hh = now.getHours();
            const mm = now.getMinutes();
            clockText = (hh < 10 ? "0" : "") + hh + ":" + (mm < 10 ? "0" : "") + mm;
        }
        dateText = Qt.formatDate(now, "ddd, MMM d");
        const delay = 60000 - (Date.now() % 60000);
        minuteTimer.interval = Math.max(500, delay);
        minuteTimer.restart();
    }

    Timer {
        id: minuteTimer
        repeat: false
        onTriggered: root.updateClock()
    }

    Component.onCompleted: updateClock()

    Connections {
        target: Theme
        function onHour_formatChanged() { root.updateClock(); }
        function onShow_dateChanged() { root.updateClock(); }
    }

    // Empty top-bar click collapses when already large
    MouseArea {
        anchors.fill: parent
        enabled: Shell.mode === "large"
        onClicked: Shell.collapse()
    }

    // Standalone top row (left clock, Hermes spacer, collapse)
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 18
        anchors.rightMargin: 14
        spacing: 14
        visible: !Shell.has_native_pill

        MouseArea {
            id: standaloneClockArea
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: standaloneClockCol.implicitWidth + 8
            implicitHeight: 36
            cursorShape: Qt.PointingHandCursor
            onClicked: Shell.open_home()

            Column {
                id: standaloneClockCol
                anchors.centerIn: parent
                spacing: 0

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.clockText
                    color: Theme.text
                    font.family: Theme.font_family
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                Text {
                    visible: Theme.show_date
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.dateText
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 11
                }
            }
        }

        Text {
            visible: Shell.mode === "hover"
            text: "Hermes"
            color: Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 13
            Layout.alignment: Qt.AlignVCenter
        }

        Item { Layout.fillWidth: true }

        MouseArea {
            visible: Shell.mode === "large"
            Layout.preferredWidth: 32
            Layout.preferredHeight: 32
            cursorShape: Qt.PointingHandCursor
            onClicked: Shell.collapse()

            Text {
                anchors.centerIn: parent
                text: "\u2212"
                color: Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: 20
            }
        }
    }

    // Native-notch matched clock overlay (identical geometry to PanelPill.qml)
    Item {
        id: nativeClockBox
        visible: Shell.has_native_pill
        width: Shell.native_pill_w
        height: Shell.native_pill_h
        x: Math.round(parent.width / 2 - width / 2 + Theme.companion_shift)
        y: 0

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: Shell.open_home()
        }

        Column {
            anchors.centerIn: parent
            spacing: 0

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.clockText
                color: Shell.mode === "still" ? Theme.notch_text : Theme.text
                font.family: Theme.font_family
                font.pixelSize: Theme.show_date ? 12 : 14
                font.weight: Font.Bold
            }
            Text {
                visible: Theme.show_date
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.dateText
                color: Shell.mode === "still" ? Theme.notch_text : Theme.text
                font.family: Theme.font_family
                font.pixelSize: 10
                font.weight: Font.DemiBold
                font.letterSpacing: -0.25
            }
        }
    }

    // Native mode collapse button on right
    MouseArea {
        visible: Shell.has_native_pill && Shell.mode === "large"
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        width: 32
        height: 32
        cursorShape: Qt.PointingHandCursor
        z: 5
        onClicked: Shell.collapse()

        Text {
            anchors.centerIn: parent
            text: "\u2212"
            color: Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 20
        }
    }
}
