pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AiUsageModel.js" as U
import "P8LiveFormat.js" as F

// Limits → "Pace to reset": one row per window that has a clock. A straight-line projection of the official window
// figures (used % / elapsed fraction), so it covers every provider, needs no extra polling and has no gaps. It replaces
// the round-1 "5-hour windows" bar chart, which only saw Claude peaks while the tab happened to be open.
P8AiCard {
    id: root
    property var rows: []          // U.paceRows()
    visible: rows.length > 0
    bodySpacing: 0
    ColumnLayout {
        Layout.fillWidth: true
        Layout.bottomMargin: 10
        spacing: 2
        P8AiText { text: 'Pace to reset'; font.pixelSize: 12; font.weight: Font.DemiBold }
        P8AiText { text: 'Straight-line projection from use so far in each window'; dim: true; font.pixelSize: 10; Layout.fillWidth: true; elide: Text.ElideRight }
    }
    Repeater {
        model: root.rows.map(r => r.key)   // keys only: a clock tick with equal rows never rebuilds the delegates
        RowLayout {
            id: line
            required property string modelData
            required property int index
            readonly property var row: root.rows.find(r => r.key === modelData) ?? ({ family: '', name: '', label: '', state: 'unknown', text: F.DASH, detail: '' })
            readonly property bool warn: row.state === 'over' || row.state === 'out'
            objectName: 'aiPaceRow'
            Layout.fillWidth: true
            Layout.topMargin: index === 0 ? 0 : 7
            spacing: 8
            Accessible.role: Accessible.StaticText
            Accessible.name: row.name + ' ' + row.label + ': ' + row.text + ', ' + row.detail
            P8ProviderIcon { provider: line.row.family; size: 12; Layout.alignment: Qt.AlignVCenter }
            P8AiText {
                text: line.row.name + ' · ' + line.row.label
                font.pixelSize: 11; muted: true
                Layout.fillWidth: root.width < 520
                Layout.preferredWidth: 184; Layout.maximumWidth: root.width < 520 ? -1 : 184; elide: Text.ElideRight
            }
            P8AiText {
                text: line.row.detail
                visible: root.width >= 520
                dim: true; num: true; font.pixelSize: 10
                Layout.fillWidth: true; elide: Text.ElideRight
            }
            P8AiText {
                objectName: 'aiPaceText'
                text: line.row.text
                num: true; font.pixelSize: 11
                font.weight: line.warn ? Font.DemiBold : Font.Normal
                color: line.warn ? F.AMBER : (line.row.state === 'ok' ? Theme.text : Qt.alpha(Theme.text, .5))
                horizontalAlignment: Text.AlignRight
                Layout.maximumWidth: root.width < 520 ? root.width * .55 : root.width * .5
                elide: Text.ElideRight
            }
        }
    }
}
