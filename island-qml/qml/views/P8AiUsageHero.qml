pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AiUsageModel.js" as U
import "P8LiveFormat.js" as F

// Hero card: locked-width totals column on the left, provider area chart on the right.
P8Card {
    id: root
    property var model: null
    property string metric: "cost"
    readonly property var total: model ? model.total : null
    readonly property real leftWidth: 200
    function colorOf(key) { return U.providerColor(key) || Qt.alpha(Theme.text, .6) }
    RowLayout {
        Layout.fillWidth: true
        spacing: 16
        ColumnLayout {
            Layout.preferredWidth: root.leftWidth
            Layout.maximumWidth: root.leftWidth
            Layout.minimumWidth: root.leftWidth
            Layout.alignment: Qt.AlignTop
            spacing: 2
            P8Text {
                objectName: 'aiHeroTotal'
                text: root.total ? U.valueText(root.total, root.metric) : F.DASH
                font.pixelSize: 30; font.weight: Font.DemiBold
                Layout.fillWidth: true; Layout.preferredWidth: 0; elide: Text.ElideRight
            }
            RowLayout {
                spacing: 8
                P8Text { text: root.model ? (root.metric === 'tokens' ? 'processed · ' : '') + U.RANGE_LABEL[root.model.range] : ''; muted: true; font.pixelSize: 12 }
                P8Text {
                    objectName: 'aiHeroDelta'
                    readonly property var pct: root.model ? (root.metric === 'tokens' ? root.model.delta.tokens : root.model.delta.cost) : null
                    visible: text !== ''
                    text: U.deltaText(pct)
                    font.pixelSize: 12
                    color: pct === null ? Theme.text_secondary : (pct > 0 ? F.AMBER : F.GREEN)
                }
            }
            P8Text {
                visible: root.total && root.metric === 'cost' && root.total.costPartial
                text: root.total ? root.total.unpriced + ' unpriced session' + (root.total.unpriced === 1 ? '' : 's') : ''
                muted: true; font.pixelSize: 11
            }
            P8Text {
                objectName: 'aiHeroSessions'
                visible: root.total && root.metric === 'tokens'
                text: root.total ? root.total.sessions + ' session' + (root.total.sessions === 1 ? '' : 's') : ''
                muted: true; font.pixelSize: 11
            }
            Item { Layout.preferredHeight: 8 }
            Repeater {
                model: root.model ? root.model.providers.length : 0
                RowLayout {
                    id: prow
                    required property int index
                    readonly property var modelData: root.model.providers[index] ?? ({ key: '', label: '', a: null, shareCost: 0, shareTokens: 0 })
                    Layout.fillWidth: true
                    spacing: 6
                    Rectangle { width: 8; height: 8; radius: 4; color: root.colorOf(prow.modelData.key) }
                    P8Text { text: prow.modelData.label; Layout.fillWidth: true; Layout.preferredWidth: 0; elide: Text.ElideRight; font.pixelSize: 12 }
                    P8Text { text: U.valueText(prow.modelData.a, root.metric); font.pixelSize: 12 }
                    P8Text {
                        text: Math.round(U.share(prow.modelData, root.metric) * 100) + '%'
                        muted: true; font.pixelSize: 12
                        Layout.preferredWidth: 32; horizontalAlignment: Text.AlignRight
                    }
                }
            }
        }
        P8AiUsageChart {
            objectName: 'aiChart'
            Layout.fillWidth: true
            Layout.preferredHeight: 230
            buckets: root.model ? root.model.buckets : []
            providers: root.model ? root.model.providers : []
            metric: root.metric
        }
    }
}
