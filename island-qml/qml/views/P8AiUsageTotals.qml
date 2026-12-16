pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AiUsageModel.js" as U
import "P8LiveFormat.js" as F

// Flat five-column totals plus the stacked "Tokens by type" bar.
P8Card {
    id: root
    property var model: null
    readonly property var t: model ? model.total : null
    readonly property var parts: t ? [
        { label: 'Input', value: t.input, color: Qt.alpha(Theme.text, .55) },
        { label: 'Cache read', value: t.cacheRead, color: F.GREEN },
        { label: 'Cache write', value: t.cacheWrite, color: F.AMBER },
        { label: 'Output', value: t.output, color: F.BLUE }
    ] : []
    readonly property var cells: t ? [
        { k: 'Processed tokens', v: F.tok(t.tokens), h: '' },
        { k: 'Cached input', v: F.tok(t.cacheRead), h: '' },
        { k: 'Uncached input', v: F.tok(t.uncached), h: '' },
        { k: 'Output', v: F.tok(t.output), h: '' },
        { k: 'Cache savings', v: U.savingsText(t), h: savingsHint }
    ] : []
    readonly property string savingsHint: !t ? '' : t.savings === null ? (t.cachedUnpriced > 0 ? 'n/a · unpriced model' : '') : (t.savingsPartial ? 'partial' : '')
    P8Text { text: 'Totals'; font.weight: Font.DemiBold }
    RowLayout {
        Layout.fillWidth: true
        spacing: 0
        Repeater {
            model: root.t ? 5 : 0
            ColumnLayout {
                id: cell
                required property int index
                readonly property var modelData: root.cells[index] ?? ({ k: '', v: '', h: '' })
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                spacing: 1
                P8Text { text: cell.modelData.k; muted: true; font.pixelSize: 11; Layout.fillWidth: true; Layout.preferredWidth: 0; elide: Text.ElideRight }
                P8Text { objectName: 'aiTotal' + cell.index; text: cell.modelData.v; font.pixelSize: 18; font.weight: Font.DemiBold }
                P8Text { visible: cell.modelData.h !== ''; text: cell.modelData.h; muted: true; font.pixelSize: 10 }
            }
        }
    }
    Rectangle { Layout.fillWidth: true; height: 1; color: Theme.v_track }
    RowLayout {
        Layout.fillWidth: true
        P8Text { text: 'Tokens by type'; font.weight: Font.DemiBold; Layout.fillWidth: true }
        P8Text {
            objectName: 'aiCacheHit'
            visible: root.t && root.t.cacheHit !== null
            text: root.t ? U.hitText(root.t) + ' cache hit' : ''
            muted: true; font.pixelSize: 12
        }
    }
    Rectangle {
        Layout.fillWidth: true; height: 10; radius: 5; color: Theme.v_track; clip: true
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
    RowLayout {
        Layout.fillWidth: true
        spacing: 14
        Repeater {
            model: 4
            RowLayout {
                required property int index
                readonly property var modelData: root.parts[index] ?? ({ value: 0, color: 'transparent', label: '' })
                spacing: 5
                Rectangle { width: 8; height: 8; radius: 4; color: modelData.color }
                P8Text { text: modelData.label + '  ' + F.tok(modelData.value); font.pixelSize: 11; muted: true }
            }
        }
        Item { Layout.fillWidth: true }
    }
}
