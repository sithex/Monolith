pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8LiveFormat.js" as F

// Live session picker on the session card: "Auto ▾" follows the newest chat, or pin one of the chats active
// in the last hour. `p` = Cards.picker(v, now); `current` = the session the card shows.
Item {
    id: root
    objectName: "liveSessionPicker"
    property var p: ({ pinned: "", label: "Auto", rows: [] })
    property string current: ""
    readonly property bool open: popup.visible
    readonly property bool pinned: (p.pinned ?? "") !== ""
    signal picked(string id)
    implicitWidth: btn.implicitWidth + 18
    implicitHeight: 22
    Accessible.role: Accessible.ComboBox
    Accessible.name: "Session: " + (pinned ? "pinned" : "auto")
    Rectangle {
        anchors.fill: parent; radius: 6
        color: popup.visible || ma.containsMouse ? Theme.v_hover : root.pinned ? Qt.alpha(Theme.accent, .1) : Qt.alpha(Theme.text, .04)
        border.width: 1
        border.color: root.pinned ? Qt.alpha(Theme.accent, .45) : Qt.alpha(Theme.text, .09)
        Behavior on color { enabled: !Theme.reduce_motion; ColorAnimation { duration: 200; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] } }
    }
    Row {
        id: btn
        anchors.centerIn: parent
        spacing: 5
        P8Text { objectName: "livePickerLabel"; text: root.p.label ?? "Auto"; font.pixelSize: 11; font.weight: Font.Medium; color: root.pinned ? Theme.accent : Theme.text_secondary }
        P8Text { text: popup.visible ? "▴" : "▾"; muted: true; font.pixelSize: 9; anchors.verticalCenter: parent.verticalCenter }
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
        objectName: "livePickerPopup"
        width: 300
        x: root.width - width
        y: root.height + 4
        padding: 6
        modal: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
        function choose(id) { close(); if (id !== (root.p.pinned ?? "")) root.picked(id) }
        background: Rectangle { radius: 12; color: Theme.raised; border.width: 1; border.color: Theme.border }
        contentItem: ListView {
            implicitWidth: popup.availableWidth
            implicitHeight: Math.min(320, contentHeight)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: [{ value: "", auto: true }].concat(root.p.rows ?? [])
            delegate: Rectangle {
                id: row
                required property var modelData
                readonly property bool checked: (modelData.value ?? "") === (root.p.pinned ?? "")
                readonly property bool showing: !modelData.auto && modelData.value === root.current
                width: ListView.view.width
                height: modelData.auto ? 40 : 44
                radius: 8
                color: rowMa.containsMouse ? Theme.v_hover : "transparent"
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8
                    spacing: 8
                    Item {
                        Layout.preferredWidth: 12; Layout.preferredHeight: 12
                        P8ProviderIcon { anchors.centerIn: parent; visible: !row.modelData.auto; provider: row.modelData.provider ?? "other"; size: 12 }
                        P8Text { anchors.centerIn: parent; visible: !!row.modelData.auto; text: "↻"; muted: true; font.pixelSize: 12 }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            P8Text {
                                text: row.modelData.auto ? "Auto" : row.modelData.title
                                font.pixelSize: 12; font.weight: Font.Medium; Layout.fillWidth: true; elide: Text.ElideRight
                            }
                            P8LiveDot { visible: !row.modelData.auto && row.modelData.live; status: row.modelData.status ?? "idle" }
                        }
                        P8LiveMono {
                            Layout.fillWidth: true; elide: Text.ElideRight; font.pixelSize: 10; dim: true
                            text: row.modelData.auto ? "Follow the newest active chat"
                                : [row.modelData.model, row.modelData.env, row.showing ? "showing" : row.modelData.live ? F.STATUS_TEXT[row.modelData.status] ?? row.modelData.status : row.modelData.age]
                                    .filter(x => !!x).join(" · ")
                        }
                    }
                    P8Text { visible: row.checked; text: "✓"; color: Theme.accent; font.pixelSize: 12 }
                }
                MouseArea { id: rowMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: popup.choose(row.modelData.value ?? "") }
            }
            footer: P8Text {
                width: ListView.view.width
                visible: (root.p.rows ?? []).length === 0
                height: visible ? 30 : 0
                leftPadding: 10; topPadding: 8
                text: "No other chats in the last hour"; muted: true; font.pixelSize: 11
            }
        }
    }
}
