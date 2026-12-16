import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8LiveFormat.js" as F

P8LiveTile {
    id: root
    objectName: "liveCacheCard"
    property var c: ({})
    ariaLabel: "Prompt cache"
    RowLayout {
        Layout.fillWidth: true
        P8LiveGlyph { kind: "cache"; tint: F.GREEN; implicitWidth: 13; implicitHeight: 13 }
        P8Text { text: "Prompt cache"; font.pixelSize: 12; font.weight: Font.Medium; color: Theme.text_secondary; Layout.fillWidth: true }
        P8LiveDot { status: root.c.state === "none" ? "idle" : root.c.state ?? "idle"; visible: root.c.state !== "none" }
        P8LiveMono { objectName: "cacheState"; text: root.c.stateText ?? ""; font.pixelSize: 11; color: root.c.state === "warm" ? F.GREEN : Theme.text_secondary; tip: root.c.stateTip ?? "" }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 10
        Repeater {
            model: [{ k: "Session hit", v: root.c.session ?? "", x: "" }, { k: "Last call", v: root.c.last ?? "", x: root.c.lastAgo ?? "" }]
            Rectangle {
                id: tile
                required property var modelData
                Layout.fillWidth: true; Layout.preferredWidth: 1
                implicitHeight: col.implicitHeight + 20; radius: 8
                color: Qt.alpha(Theme.background, Theme.is_light ? 0 : .35)
                border.width: 1; border.color: Qt.alpha(Theme.text, .07)
                ColumnLayout {
                    id: col
                    anchors.fill: parent; anchors.margins: 10; spacing: 4
                    P8Text { text: tile.modelData.k; font.pixelSize: 11; color: Theme.text_hint }
                    RowLayout {
                        spacing: 8
                        P8LiveMono { text: tile.modelData.v; font.pixelSize: 17; font.weight: Font.DemiBold; tip: tile.modelData.v === F.DASH ? (root.c.tip ?? "") : "" }
                        P8LiveMono { text: tile.modelData.x; visible: text !== ""; dim: true; font.pixelSize: 10; Layout.alignment: Qt.AlignBottom }
                    }
                }
            }
        }
    }
}
