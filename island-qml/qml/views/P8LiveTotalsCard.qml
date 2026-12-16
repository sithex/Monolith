import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

// Session totals. `t` = build().totals (or lastSession().totals); `footer` hides the agents row for the empty state.
P8LiveTile {
    id: root
    objectName: "liveTotalsCard"
    property var t: ({})
    property bool footer: true
    ariaLabel: "Session totals"
    RowLayout {
        Layout.fillWidth: true
        P8Text { text: "Session totals"; font.pixelSize: 12; font.weight: Font.Medium; color: Theme.text_secondary; Layout.fillWidth: true }
        P8LiveMono { objectName: "totalsCost"; text: root.t.cost?.text ?? ""; dim: true; tip: root.t.cost?.tip || (root.t.costTip ?? "") }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 6
        uniformCellSizes: true
        Repeater {
            model: [["Tokens", root.t.tokens ?? "", ""], ["Calls", root.t.calls ?? "", ""], ["Tools", root.t.tools ?? "", ""], ["Avg lat", root.t.avgLat?.text ?? "", root.t.avgLat?.tip ?? ""]]
            ColumnLayout {
                id: cell
                required property var modelData
                required property int index
                Layout.fillWidth: true
                Layout.maximumWidth: Number.POSITIVE_INFINITY // a nested layout's cap is its widest child unless lifted
                spacing: 2
                P8Text { text: cell.modelData[0]; font.pixelSize: 11; color: Theme.text_hint; Layout.alignment: cell.index === 3 ? Qt.AlignRight : Qt.AlignLeft }
                P8LiveMono { text: cell.modelData[1]; font.weight: Font.DemiBold; tip: cell.modelData[2]; Layout.alignment: cell.index === 3 ? Qt.AlignRight : Qt.AlignLeft }
            }
        }
    }
    Rectangle { visible: root.footer; Layout.fillWidth: true; Layout.preferredHeight: 1; color: Qt.alpha(Theme.text, .07) }
    RowLayout {
        visible: root.footer
        Layout.fillWidth: true
        spacing: 8
        P8LiveGlyph { kind: "agents"; tint: Theme.text_secondary; implicitWidth: 13; implicitHeight: 13 }
        P8Text { text: root.t.agents ?? ""; font.pixelSize: 12 }
        P8Text { text: root.t.subagents ?? ""; font.pixelSize: 11; color: Theme.text_hint; Layout.fillWidth: true }
        P8LiveMono { text: root.t.model ?? ""; dim: true; font.pixelSize: 11 }
    }
}
