pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

// One notification card (NotificationCards.tsx): app icon, title, body, age, urgency stripe, action buttons.
// `row` is a grouped row ({ item, count }); popups pass a one-item row.
Rectangle {
    id: card
    property var row
    property real nowMs: Date.now()
    property bool popup: false
    signal dismissRequested
    signal actionInvoked(string key)

    readonly property var item: row.item
    readonly property bool critical: item.urgency === "critical"

    function age(ts) {
        const s = Math.max(0, Math.floor((nowMs - ts) / 1000));
        if (s < 60)
            return "now";
        if (s < 3600)
            return Math.floor(s / 60) + "m";
        if (s < 86400)
            return Math.floor(s / 3600) + "h";
        return Math.floor(s / 86400) + "d";
    }

    width: parent ? parent.width : 300
    implicitHeight: body.implicitHeight + 20
    height: implicitHeight
    radius: 12
    color: cardHover.hovered ? Theme.v_fill_hi : Theme.v_fill
    border.width: 1
    border.color: critical ? Theme.error : Theme.v_stroke

    HoverHandler { id: cardHover }

    ColumnLayout {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 10
        spacing: 4

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Rectangle {
                Layout.preferredWidth: 28
                Layout.preferredHeight: 28
                radius: 8
                color: Theme.v_fill_hi
                clip: true
                IslandIcon {
                    anchors.centerIn: parent
                    name: "bell"
                    size: 14
                    tintColor: Theme.text_secondary
                    visible: !iconImg.visible
                }
                Image {
                    id: iconImg
                    anchors.fill: parent
                    visible: card.item.iconPng !== null && card.item.iconPng !== "" && status === Image.Ready
                    source: card.item.iconPng ? "data:image/png;base64," + card.item.iconPng : ""
                    fillMode: Image.PreserveAspectFit
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Text {
                    Layout.fillWidth: true
                    text: card.item.title
                    color: Theme.text
                    font.family: Theme.font_family
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    visible: card.item.body !== null && card.item.body !== ""
                    text: card.item.body || ""
                    color: Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 12
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                }
            }
            Text {
                visible: card.row.count > 1
                text: "×" + card.row.count
                color: Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: 11
            }
            Text {
                text: card.age(card.item.receivedAt)
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 11
                Layout.alignment: Qt.AlignTop
            }
            Rectangle {
                Layout.preferredWidth: 20
                Layout.preferredHeight: 20
                Layout.alignment: Qt.AlignTop
                radius: 10
                color: xMouse.containsMouse ? Theme.v_hover : "transparent"
                Text {
                    anchors.centerIn: parent
                    text: "×"
                    color: Theme.text_secondary
                    font.pixelSize: 14
                }
                MouseArea {
                    id: xMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: card.dismissRequested()
                }
            }
        }

        // Progress
        Rectangle {
            visible: card.item.progress !== null
            Layout.fillWidth: true
            Layout.preferredHeight: 3
            radius: 1.5
            color: Theme.v_track
            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, (card.item.progress || 0) / 100))
                height: parent.height
                radius: 1.5
                color: Theme.accent
            }
        }

        // Actions
        Row {
            visible: card.item.actions.length > 0 && card.item.canInvokeActions
            spacing: 6
            Repeater {
                model: card.item.actions
                delegate: Rectangle {
                    required property var modelData
                    width: actionText.implicitWidth + 20
                    height: 24
                    radius: 12
                    color: aMouse.containsMouse ? Theme.v_hover : Theme.v_fill_soft
                    border.width: 1
                    border.color: Theme.v_stroke
                    Text {
                        id: actionText
                        anchors.centerIn: parent
                        text: parent.modelData.label
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 12
                    }
                    MouseArea {
                        id: aMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: card.actionInvoked(parent.modelData.key)
                    }
                }
            }
        }
    }
}
