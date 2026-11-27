pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AiModel.js" as Ai
import "P8LiveFormat.js" as F

ColumnLayout {
    id: root
    required property var projection
    required property string periodLabel
    spacing: 10
    component Block: P8Card {
        id: block
        property string title
        property string value: ''
        property string caption: ''
        property var rows: []
        Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1
        P8LiveHeader {
            Layout.fillWidth: true
            title: block.title; kind: 'spend'
            P8Text { text: block.caption; muted: true; elide: Text.ElideRight; Layout.maximumWidth: 110 }
        }
        P8Text { text: block.value; visible: text !== ''; font.pixelSize: 27; font.weight: Font.DemiBold }
        P8LiveKv { Layout.fillWidth: true; entries: block.rows }
    }
    P8Text { visible: !!root.projection.reason; text: root.projection.reason ?? ''; muted: true; Layout.fillWidth: true; wrapMode: Text.Wrap }
    ColumnLayout {
        visible: !root.projection.reason
        Layout.fillWidth: true
        spacing: 10
        RowLayout {
            Layout.fillWidth: true; spacing: 10
            Block { title: 'Per session'; caption: 'Average'; value: root.projection.average ?? ''; rows: root.projection.per ?? [] }
            Block {
                title: 'Prompt cache'; caption: (root.projection.prompt ?? '—') + ' prompt'; value: root.projection.cache ?? ''
                rows: ['Cache read','Cache write','Uncached input'].map((label,i) => [label,Ai.tokens(root.projection.parts?.[i])])
                RowLayout {
                    Layout.fillWidth: true; Layout.preferredHeight: 6; spacing: 2
                    Repeater {
                        model: 3
                        Rectangle {
                            required property int index
                            readonly property real partVal: (root.projection.parts ?? [])[index] ?? 0
                            visible: partVal > 0
                            radius: 2
                            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: partVal
                            color: [F.GREEN, F.AMBER, Qt.alpha(Theme.text, 0.55)][index]
                        }
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true; spacing: 10
            Block { title: 'Sessions'; caption: root.periodLabel; value: String(root.projection.used ?? '—') + ' with calls'; rows: root.projection.session ?? [] }
            Block { title: 'Workload'; caption: root.periodLabel; rows: root.projection.workload ?? [] }
        }
        P8Card {
            id: prices
            Layout.fillWidth: true
            readonly property var rows: root.projection.top ?? []
            readonly property real peak: Math.max(.001, ...rows.map(r => r.cost ?? 0))
            P8LiveHeader { title: 'Priciest sessions'; kind: 'spend' }
            P8Text { text: 'No priced sessions'; muted: true; visible: prices.rows.length === 0 }
            Repeater {
                model: prices.rows.map(r => r.id ?? r.title)
                ColumnLayout {
                    id: price
                    required property string modelData
                    readonly property var row: prices.rows.find(r => (r.id ?? r.title) === modelData) ?? ({ title: modelData, cost: null, family: "", detail: "" })
                    Layout.fillWidth: true
                    RowLayout {
                        Layout.fillWidth: true
                        P8Text { text: price.row.title; Layout.fillWidth: true; elide: Text.ElideRight; font.weight: Font.DemiBold }
                        P8Text { text: Ai.money(price.row.cost) }
                    }
                    P8LiveMeter { Layout.fillWidth: true; barHeight: 3; value: 100*(price.row.cost ?? 0)/prices.peak; tint: price.row.family === 'claude' ? F.CLAUDE : F.CODEX }
                    P8Text { text: price.row.detail; muted: true; Layout.fillWidth: true; elide: Text.ElideRight }
                }
            }
        }
        P8Card {
            id: sources
            Layout.fillWidth: true
            readonly property var rows: root.projection.sources ?? []
            readonly property real peak: Math.max(1, ...rows.map(r => r.sessions))
            P8LiveHeader { title: 'Where sessions run'; kind: 'project' }
            P8Text { text: 'No recorded activity'; muted: true; visible: sources.rows.length === 0 }
            Repeater {
                model: sources.rows.map(r => r.name)
                RowLayout {
                    id: source
                    required property string modelData
                    readonly property var row: sources.rows.find(r => r.name === modelData) ?? ({ name: modelData, sessions: 0, cost: null })
                    Layout.fillWidth: true
                    P8Text { text: source.row.name; Layout.fillWidth: true; elide: Text.ElideRight }
                    P8LiveMeter { Layout.preferredWidth: 44; barHeight: 4; value: 100*source.row.sessions/sources.peak }
                    P8Text { text: source.row.sessions + ' sessions · ' + Ai.money(source.row.cost); muted: true }
                }
            }
        }
        P8Text { Layout.fillWidth: true; wrapMode: Text.Wrap; muted: true; text: 'Averages use sessions with an API-value price. Prompt = uncached input + cache reads + cache writes. Session-start cohorts.' }
    }
}
