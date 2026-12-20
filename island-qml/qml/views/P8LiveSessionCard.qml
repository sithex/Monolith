pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8LiveFormat.js" as F

// Current session: model/env/id, title, state + elapsed, newest tool call, recent tool chips.
P8LiveTile {
    id: root
    objectName: "liveSessionCard"
    property var s: ({})
    property bool paused: false
    property string note: ""
    // Live session picker (Cards.picker); `picked("")` = back to Auto.
    property var picker: ({ pinned: "", label: "Auto", rows: [] })
    property string currentId: ""
    signal copyId()
    signal picked(string id)
    readonly property color stateColor: F.dotColor(s.state ?? "idle", Theme.text_hint)
    ariaLabel: "Current session"
    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        P8ProviderIcon { provider: root.s.provider ?? "other"; size: 12 }
        P8LiveMono { text: root.s.model ?? ""; color: root.s.tint ?? Theme.accent; elide: Text.ElideRight; Layout.maximumWidth: 200 }
        Rectangle {
            implicitWidth: envT.implicitWidth + 10; implicitHeight: 18; radius: 5
            color: Qt.alpha(Theme.text, .05); border.width: 1; border.color: Qt.alpha(Theme.text, .1)
            P8LiveMono { id: envT; anchors.centerIn: parent; text: root.s.env ?? ""; font.pixelSize: 10; muted: true }
        }
        P8LiveMono { id: sid; text: root.s.shortId ?? ""; dim: true; font.pixelSize: 11; visible: text !== ""
            HoverHandler { id: sidHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: root.copyId() }
        }
        Item { Layout.fillWidth: true }
        P8Text { objectName: "liveState"; text: root.paused ? "paused" : root.s.stateText ?? ""; color: root.paused ? Theme.text_secondary : root.stateColor; font.pixelSize: 12; font.weight: Font.Medium }
        P8LiveMono { text: root.s.elapsed ?? ""; visible: text !== ""; font.weight: Font.DemiBold }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        P8Text { objectName: "liveTitle"; text: root.s.title ?? ""; Layout.fillWidth: true; elide: Text.ElideRight; font.pixelSize: 15; font.weight: Font.DemiBold }
        P8Text { text: root.paused ? "Stream paused" : (root.s.active ? "Active stream" : "Waiting for next turn"); muted: true; color: Theme.text_hint; font.pixelSize: 11 }
        P8LiveSessionPicker { p: root.picker; current: root.currentId; onPicked: id => root.picked(id) }
    }
    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Qt.alpha(Theme.text, .07) }
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 34
        radius: 8
        color: Qt.alpha(Theme.background, Theme.is_light ? 0 : .35)
        border.width: 1
        border.color: Qt.alpha(Theme.text, .07)
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12; anchors.rightMargin: 12
            spacing: 10
            P8LiveMono { objectName: "liveToolLine"; text: root.s.toolLine?.text ?? ""; elide: Text.ElideRight; Layout.fillWidth: true; font.pixelSize: 11; muted: true; tip: root.s.toolLine?.none ? (root.s.toolLine?.durTip ?? "") : "" }
            P8LiveMono { objectName: "liveToolDur"; text: root.s.toolLine?.dur ?? ""; visible: text !== ""; font.pixelSize: 11; dim: true; tip: root.s.toolLine?.durTip ?? "" }
        }
    }
    Flow {
        Layout.fillWidth: true
        spacing: 6
        visible: (root.s.chips ?? []).length > 0
        Repeater {
            model: root.s.chips ?? []
            Rectangle {
                id: chip
                required property var modelData
                readonly property color tone: modelData.error ? F.RED : modelData.active ? F.CODEX : Qt.alpha(Theme.text, .7)
                implicitWidth: chipT.implicitWidth + 16; implicitHeight: 22; radius: 6
                color: modelData.active ? Qt.alpha(F.CODEX, .12) : Qt.alpha(Theme.text, .04)
                border.width: 1
                border.color: modelData.error ? Qt.alpha(F.RED, .4) : modelData.active ? Qt.alpha(F.CODEX, .4) : Qt.alpha(Theme.text, .09)
                P8LiveMono { id: chipT; anchors.centerIn: parent; text: chip.modelData.label; font.pixelSize: 11; color: chip.tone }
            }
        }
    }
}
