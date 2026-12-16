pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AiUsageModel.js" as U
import "P8LiveFormat.js" as F

// Flat five-column totals plus the stacked "Tokens by type" bar (neutral greyscale segments, as in the concept).
P8AiCard {
    id: root
    property var model: null
    readonly property var t: model ? model.total : null
    readonly property var parts: t ? [
        { label: 'Input', value: t.input, color: Qt.alpha(Theme.text, .62) },
        { label: 'Cache read', value: t.cacheRead, color: Qt.alpha(Theme.text, .28) },
        { label: 'Cache write', value: t.cacheWrite, color: Qt.alpha(Theme.text, .78) },
        { label: 'Output', value: t.output, color: Theme.text }
    ] : []
    readonly property var cells: t ? [
        { k: 'Processed tokens', v: F.tok(t.tokens), h: '' },
        { k: 'Cached input', v: F.tok(t.cacheRead), h: '' },
        { k: 'Uncached input', v: F.tok(t.uncached), h: '' },
        { k: 'Output', v: F.tok(t.output), h: '' },
        { k: 'Cache savings', v: U.savingsText(t), h: savingsHint }
    ] : []
    readonly property string savingsHint: !t ? '' : t.savings === null ? (t.cachedUnpriced > 0 ? 'n/a · unpriced model' : '') : (t.savingsPartial ? 'partial' : '')
    bodySpacing: 12
    P8AiText { text: 'Totals'; font.pixelSize: 12; font.weight: Font.DemiBold }
    GridLayout {
        Layout.fillWidth: true
        columns: root.width < 560 ? 3 : 5
        columnSpacing: 8; rowSpacing: 10
        Repeater {
            model: root.t ? 5 : 0
            ColumnLayout {
                id: cell
                required property int index
                readonly property var modelData: root.cells[index] ?? ({ k: '', v: '', h: '' })
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                spacing: 2
                P8AiText { text: cell.modelData.k; dim: true; font.pixelSize: 10; Layout.fillWidth: true; Layout.preferredWidth: 0; elide: Text.ElideRight }
                P8AiText { objectName: 'aiTotal' + cell.index; text: cell.modelData.v; num: true; font.pixelSize: 13; font.weight: Font.DemiBold }
                P8AiText { visible: cell.modelData.h !== ''; text: cell.modelData.h; dim: true; font.pixelSize: 10 }
            }
        }
    }
    Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha(Theme.text, .07) }
    RowLayout {
        Layout.fillWidth: true
        P8AiText { text: 'Tokens by type'; font.pixelSize: 12; font.weight: Font.DemiBold; Layout.fillWidth: true }
        P8AiText {
            objectName: 'aiCacheHit'
            visible: root.t && root.t.cacheHit !== null
            text: root.t ? U.hitText(root.t) + ' cache hit' : ''
            dim: true; num: true; font.pixelSize: 10
        }
    }
    Rectangle {
        Layout.fillWidth: true; height: 6; radius: 3; color: Qt.alpha(Theme.text, .06); clip: true
        Row {
            anchors.fill: parent
            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    readonly property var modelData: root.parts[index] ?? ({ value: 0, color: 'transparent', label: '' })
                    width: root.t && root.t.tokens > 0 ? parent.width * modelData.value / root.t.tokens : 0
                    height: parent.height
                    color: modelData.color
                }
            }
        }
    }
    Flow {
        Layout.fillWidth: true
        spacing: 14
        Repeater {
            model: 4
            Row {
                id: leg
                required property int index
                readonly property var modelData: root.parts[index] ?? ({ value: 0, color: 'transparent', label: '' })
                spacing: 5
                Rectangle { width: 7; height: 7; radius: 2; color: leg.modelData.color; anchors.verticalCenter: parent.verticalCenter }
                P8AiText { text: leg.modelData.label; dim: true; font.pixelSize: 10 }
                P8AiText { text: F.tok(leg.modelData.value); num: true; font.pixelSize: 10 }
            }
        }
    }
}
