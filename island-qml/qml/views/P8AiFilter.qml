pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import com.monolith.island 1.0

// Breadcrumb-style filter: "/ All providers ▾" as a text button that opens a small menu.
// options = [{ value, label, provider? }]; `provider` adds the brand icon to the row.
Item {
    id: root
    property string value: ""
    property var options: []
    property real menuMinWidth: 150
    readonly property bool open: popup.visible
    readonly property var current: options.find(o => o.value === value) ?? null
    signal selected(string value)
    implicitWidth: label.implicitWidth + 22
    implicitHeight: 26
    Rectangle {
        anchors.fill: parent; radius: 8
        color: popup.visible || ma.containsMouse ? Theme.v_hover : Qt.alpha(Theme.v_hover, 0)
        Behavior on color { enabled: !Theme.reduce_motion; ColorAnimation { duration: 200; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] } }
    }
    Row {
        anchors.centerIn: parent
        spacing: 5
        P8ProviderIcon { visible: !!root.current && !!root.current.provider; provider: root.current?.provider ?? 'other'; size: 12; anchors.verticalCenter: parent.verticalCenter }
        P8Text { id: label; text: root.current ? root.current.label : ''; font.pixelSize: 12; font.weight: Font.Medium }
        P8Text { text: popup.visible ? '▴' : '▾'; muted: true; font.pixelSize: 9; anchors.verticalCenter: parent.verticalCenter }
    }
    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: popup.visible ? popup.close() : popup.open()
    }
    Popup {
        id: popup
        width: Math.max(root.width, root.menuMinWidth)
        x: 0
        y: root.height + 4
        padding: 6
        modal: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
        function choose(v) { close(); if (v !== root.value) root.selected(v) }
        background: Rectangle { radius: 12; color: Theme.raised; border.width: 1; border.color: Theme.border }
        contentItem: ListView {
            implicitWidth: popup.availableWidth
            implicitHeight: Math.min(240, contentHeight)
            clip: true
            model: root.options
            boundsBehavior: Flickable.StopAtBounds
            delegate: Rectangle {
                id: row
                required property var modelData
                width: ListView.view.width
                height: 30
                radius: 8
                color: rowMa.containsMouse ? Theme.v_hover : "transparent"
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8
                    spacing: 7
                    P8ProviderIcon { visible: !!row.modelData.provider; provider: row.modelData.provider ?? 'other'; size: 12 }
                    P8Text { text: row.modelData.label; font.pixelSize: 12; font.weight: Font.Medium; Layout.fillWidth: true; elide: Text.ElideRight }
                    P8Text { visible: row.modelData.value === root.value; text: '✓'; color: Theme.accent; font.pixelSize: 12 }
                }
                MouseArea { id: rowMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: popup.choose(row.modelData.value) }
            }
        }
    }
}
