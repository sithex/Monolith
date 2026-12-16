import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

P8LiveTile {
    id: root
    objectName: "liveTurnCard"
    property var t: ({})
    ariaLabel: "This turn"
    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        P8Text { text: "This turn"; font.pixelSize: 12; font.weight: Font.Medium; color: Theme.text_secondary; Layout.fillWidth: true }
        P8LiveMono { objectName: "turnTps"; text: root.t.tps?.text ?? ""; color: root.t.tps?.text === "—" ? Theme.text : Theme.accent; font.weight: Font.DemiBold; tip: root.t.tps?.tip ?? "" }
        P8LiveMono { text: root.t.tpsUnit ?? ""; visible: text !== ""; muted: true }
        P8LiveMono { text: "·  TTFB"; muted: true }
        P8LiveMono { objectName: "turnTtfb"; text: root.t.ttfb?.text ?? ""; tip: root.t.ttfb?.tip ?? "" }
    }
    P8LiveCurve {
        objectName: "turnCurve"
        Layout.fillWidth: true
        visible: root.t.hasSeries === true
        values: root.t.series ?? []
        label: root.t.seriesTip ?? ""
    }
    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Qt.alpha(Theme.text, .07) }
    RowLayout {
        Layout.fillWidth: true
        uniformCellSizes: true
        Repeater {
            model: [["API calls", root.t.calls ?? ""], ["Input", root.t.input ?? ""], ["Output", root.t.output ?? ""]]
            ColumnLayout {
                id: cell
                required property var modelData
                required property int index
                Layout.fillWidth: true
                Layout.maximumWidth: Number.POSITIVE_INFINITY // a nested layout's cap is its widest child unless lifted
                spacing: 2
                P8Text { text: cell.modelData[0]; font.pixelSize: 11; color: Theme.text_hint; Layout.alignment: cell.index === 2 ? Qt.AlignRight : Qt.AlignLeft }
                P8LiveMono { text: cell.modelData[1]; font.weight: Font.DemiBold; Layout.alignment: cell.index === 2 ? Qt.AlignRight : Qt.AlignLeft }
            }
        }
    }
}
