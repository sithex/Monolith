pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AiUsageModel.js" as U
import "P8LiveFormat.js" as F

// Two cards: the total with per-provider rows (left, locked width) and the daily provider chart (right).
// Below ~560 px the chart card wraps under the total card.
GridLayout {
    id: root
    property var model: null
    property string metric: "cost"
    readonly property var total: model ? model.total : null
    readonly property real leftWidth: 240
    readonly property bool stacked: width < 560
    columns: stacked ? 1 : 2
    columnSpacing: 10; rowSpacing: 10
    // Share as text: one decimal, "<0.1%" for tiny non-zero shares (OpenRouter's cents vs hundreds of dollars).
    function pctOf(v) { return v > 0 && v < 0.001 ? '<0.1%' : Math.round(v * 1000) / 10 + '%' }

    P8AiCard {
        Layout.preferredWidth: root.stacked ? -1 : root.leftWidth
        Layout.maximumWidth: root.stacked ? 100000 : root.leftWidth
        Layout.fillWidth: root.stacked
        Layout.fillHeight: true
        bodySpacing: 2
        P8AiText {
            objectName: 'aiHeroTotal'
            text: root.total ? U.valueText(root.total, root.metric) : F.DASH
            num: false
            font.pixelSize: 30; font.weight: Font.Bold; font.letterSpacing: -.5
            Layout.fillWidth: true; Layout.preferredWidth: 0; elide: Text.ElideRight
        }
        RowLayout {
            spacing: 8
            P8AiText {
                objectName: 'aiHeroSessions'
                text: root.total ? root.total.sessions + ' session' + (root.total.sessions === 1 ? '' : 's') : ''
                dim: true; font.pixelSize: 12
            }
            P8AiText {
                objectName: 'aiHeroDelta'
                readonly property var pct: root.model ? (root.metric === 'tokens' ? root.model.delta.tokens : root.model.delta.cost) : null
                visible: text !== ''
                text: U.deltaText(pct)
                font.pixelSize: 11
                color: pct === null ? Theme.text_secondary : (pct > 0 ? F.AMBER : F.GREEN)
            }
            P8AiText {
                visible: root.total && root.metric === 'cost' && root.total.costPartial && root.total.unpriced > 0
                text: root.total ? root.total.unpriced + ' unpriced' : ''
                dim: true; font.pixelSize: 11
            }
        }
        Item { Layout.preferredHeight: 6 }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: root.model ? root.model.providers.length : 0
                RowLayout {
                    id: prow
                    required property int index
                    readonly property var modelData: root.model.providers[index] ?? ({ key: '', label: '', a: null, shareCost: 0, shareTokens: 0 })
                    Layout.fillWidth: true
                    spacing: 8
                    P8ProviderIcon { provider: prow.modelData.key; size: 12; Layout.alignment: Qt.AlignTop; Layout.topMargin: 2 }
                    // The stacked card has room for one compact line per provider.
                    GridLayout {
                        Layout.fillWidth: true; Layout.preferredWidth: 0
                        columns: root.stacked ? 2 : 1
                        rowSpacing: 1; columnSpacing: 8
                        Row {
                            Layout.preferredWidth: root.stacked ? 168 : -1
                            spacing: 6
                            P8AiText { text: prow.modelData.label; font.pixelSize: 12; font.weight: Font.DemiBold }
                            P8AiText { text: prow.modelData.a ? prow.modelData.a.sessions + ' sessions' : ''; dim: true; font.pixelSize: 11; anchors.baseline: undefined; y: 2 }
                        }
                        P8AiText {
                            text: {
                                const a = prow.modelData.a
                                if (!a) return F.DASH
                                if (root.metric === 'cost' && a.cost === null) return F.tok(a.tokens) + ' tokens'
                                const share = root.pctOf(U.share(prow.modelData, root.metric))
                                const other = root.metric === 'tokens' ? U.costText(a) : F.tok(a.tokens)
                                return share + (root.stacked ? ' of ' + root.metric : '') + ' · ' + other
                            }
                            muted: true; font.pixelSize: 11; num: true
                            Layout.fillWidth: true; elide: Text.ElideRight
                        }
                    }
                    P8AiText {
                        text: U.valueText(prow.modelData.a, root.metric)
                        num: true; font.pixelSize: 12; font.weight: Font.DemiBold
                        Layout.alignment: Qt.AlignTop
                    }
                }
            }
        }
        Item { Layout.fillHeight: true }
    }
    P8AiCard {
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        Layout.fillHeight: true
        bodySpacing: 10
        RowLayout {
            Layout.fillWidth: true
            P8AiText {
                objectName: 'aiChartTitle'
                readonly property string grain: root.model ? ({ hour: 'Hourly', week: 'Weekly', month: 'Monthly' })[root.model.grain] ?? 'Daily' : 'Daily'
                text: root.metric === 'tokens' ? grain + ' tokens' : grain + ' API-equivalent cost'
                font.pixelSize: 12; font.weight: Font.DemiBold
                Layout.fillWidth: true; elide: Text.ElideRight
            }
            P8AiText { text: root.metric === 'tokens' ? 'processed' : 'API-equivalent'; dim: true; font.pixelSize: 11; visible: !root.stacked || true }
        }
        P8AiUsageChart {
            objectName: 'aiChart'
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 150
            buckets: root.model ? root.model.buckets : []
            providers: root.model ? root.model.providers : []
            metric: root.metric
        }
    }
}
