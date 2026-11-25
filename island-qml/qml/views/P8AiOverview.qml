pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AiModel.js" as Ai

ColumnLayout {
    id: root
    required property var projection
    required property string periodLabel
    required property real now
    signal connectProvider(string provider)
    spacing: 10
    function tint(family) { return family === 'claude' ? Theme.error : family === 'codex' ? Theme.accent : Theme.text_secondary; }
    component Split: RowLayout {
        id: split
        required property var parts
        property bool vertical: false
        spacing: 2
        Repeater {
            model: split.parts
            Rectangle {
                required property var modelData
                required property int index
                visible: modelData > 0
                radius: 2
                color: root.tint(['claude', 'codex', 'other'][index])
                Layout.fillWidth: true
                Layout.preferredWidth: modelData ?? 0
                Layout.fillHeight: true
            }
        }
    }
    component Shares: P8Card {
        id: shares
        required property string title
        required property var rows
        readonly property real peak: Math.max(.001, ...rows.map(r => r.cost ?? 0))
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        Layout.fillHeight: true
        P8Text { text: shares.title; font.weight: Font.DemiBold }
        P8Text { text: 'No recorded activity'; muted: true; visible: shares.rows.length === 0 }
        Repeater {
            model: shares.rows
            RowLayout {
                id: shareRow
                required property var modelData
                P8Text { text: shareRow.modelData.name; elide: Text.ElideRight; Layout.fillWidth: true }
                P8LiveMeter { Layout.preferredWidth: 44; value: 100*(shareRow.modelData.cost ?? 0)/shares.peak; tint: root.tint(shareRow.modelData.family); barHeight: 4 }
                P8Text { text: Ai.money(shareRow.modelData.cost); muted: true }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 10
        Repeater {
            model: root.projection.accounts
            P8Card {
                id: provider
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.fillHeight: true
                P8LiveHeader {
                    Layout.fillWidth: true
                    title: provider.modelData.name
                    kind: provider.modelData.family
                    tint: root.tint(provider.modelData.family)
                    P8LiveBadge { text: provider.modelData.plan ?? ''; visible: text !== '' }
                }
                Repeater {
                    model: provider.modelData.windows
                    ColumnLayout {
                        id: limit
                        required property var modelData
                        Layout.fillWidth: true
                        RowLayout {
                            Layout.fillWidth: true
                            P8Text { text: limit.modelData.label; Layout.fillWidth: true }
                            P8Text { text: '⟳ ' + Ai.resetTime(limit.modelData.reset, root.now); muted: true }
                            P8Text { text: limit.modelData.used === null ? '—' : Math.round(limit.modelData.used)+'%' }
                        }
                        P8LiveMeter {
                            Layout.fillWidth: true
                            value: limit.modelData.used ?? 0
                            pace: limit.modelData.pace === null ? -1 : limit.modelData.pace*100
                            tint: root.tint(provider.modelData.family)
                            label: provider.modelData.name + ' ' + limit.modelData.label + ' usage'
                        }
                    }
                }
                RowLayout {
                    visible: provider.modelData.windows.length === 0
                    Layout.fillWidth: true
                    P8Text { text: 'Not connected'; muted: true; Layout.fillWidth: true }
                    P8Button { text: 'Sign in'; onClicked: root.connectProvider(provider.modelData.id) }
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 10
        P8Card {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1
            P8LiveHeader { title: 'Spending'; kind: 'spend' }
            RowLayout {
                P8Text { text: (root.projection.partial && root.projection.cost !== null ? '≥ ' : '') + Ai.money(root.projection.cost); font.pixelSize: 27; font.weight: Font.DemiBold }
                P8Text { text: 'API value'; muted: true; Layout.fillWidth: true }
            }
            Split { Layout.fillWidth: true; Layout.preferredHeight: 6; parts: root.projection.split }
            P8Text { Layout.fillWidth: true; wrapMode: Text.Wrap; muted: true; text: Ai.tokens(root.projection.tokens) + ' tokens' + (root.projection.cache === null ? '' : ' · '+Math.round(root.projection.cache*100)+'% from cache') }
        }
        P8Card {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1
            P8LiveHeader {
                Layout.fillWidth: true
                title: 'Now'; kind: 'now'
                P8Text { text: '+' + (root.projection.running.length - 2); visible: root.projection.running.length > 2; muted: true }
                P8LiveDot { status: 'running'; visible: root.projection.running.length > 0 }
            }
            P8Text { text: 'No active sessions'; muted: true; visible: root.projection.running.length === 0 }
            Repeater {
                model: root.projection.running.slice(0,2)
                ColumnLayout {
                    id: run
                    required property var modelData
                    Layout.fillWidth: true
                    RowLayout {
                        Layout.fillWidth: true
                        P8Text { text: run.modelData.project; elide: Text.ElideRight; Layout.fillWidth: true; font.weight: Font.DemiBold }
                        P8Text { text: Ai.duration(Math.max(0, root.now/1000-run.modelData.start)); color: root.tint(run.modelData.family) }
                    }
                    P8Text { Layout.fillWidth: true; elide: Text.ElideRight; muted: true; text: run.modelData.model + ' · ' + Ai.tokens(run.modelData.output) + ' written · ' + Ai.money(run.modelData.cost) }
                }
            }
        }
    }
    P8Card {
        id: trend
        Layout.fillWidth: true
        readonly property real peak: Math.max(.001, ...root.projection.buckets.map(b => b.cost ?? 0))
        P8LiveHeader {
            Layout.fillWidth: true
            title: 'Trend'; kind: 'turn'
            P8Text { text: root.periodLabel + ' · ' + Ai.money(root.projection.cost); muted: true }
        }
        P8Text { text: 'Trend unavailable'; muted: true; visible: root.projection.buckets.length === 0 }
        RowLayout {
            spacing: 2
            visible: root.projection.buckets.length > 0
            Layout.fillWidth: true
            Layout.preferredHeight: 72
            Repeater {
                model: root.projection.buckets
                Item {
                    id: slot
                    required property var modelData
                    Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.fillHeight: true
                    ColumnLayout {
                        spacing: 0
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: Math.max(2, parent.height*(slot.modelData.cost ?? 0)/trend.peak)
                        Repeater {
                            model: slot.modelData.parts
                            Rectangle {
                                required property var modelData
                                required property int index
                                color: root.tint(['claude','codex','other'][index]); visible: modelData > 0
                                Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredHeight: modelData ?? 0
                            }
                        }
                    }
                    Accessible.name: String(modelData.key) + ' · ' + Ai.money(modelData.cost) + ' · ' + Ai.tokens(modelData.tokens) + ' tokens'
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            visible: root.projection.buckets.length > 0
            Repeater {
                model: root.periodLabel === 'Today' ? ['12 AM','12 PM','11 PM'] : [0, Math.floor(root.projection.buckets.length/2), root.projection.buckets.length-1].map(i => root.projection.buckets[i]?.key ?? '')
                P8Text { required property var modelData; required property int index; Layout.fillWidth: true; horizontalAlignment: [Text.AlignLeft,Text.AlignHCenter,Text.AlignRight][index]; muted: true; text: String(modelData) }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 10
        Shares { title: 'Models'; rows: root.projection.models }
        Shares { title: 'Projects'; rows: root.projection.projects }
    }
    P8Card {
        Layout.fillWidth: true
        P8LiveHeader { title: 'Activity'; kind: 'calendar' }
        RowLayout {
            Layout.fillWidth: true
            GridLayout {
                id: grid
                flow: GridLayout.TopToBottom
                rows: 7
                rowSpacing: 3; columnSpacing: 3
                readonly property real peak: Math.max(.001, ...root.projection.days.map(b => b.cost ?? 0))
                Repeater {
                    model: root.projection.days.slice(-91)
                    Rectangle {
                        required property var modelData
                        Layout.preferredWidth: 11; Layout.preferredHeight: 11
                        radius: 2
                        color: modelData.cost > 0 ? Theme.accent : Theme.v_fill_hi
                        opacity: modelData.cost > 0 ? .22 + .78*Math.sqrt(modelData.cost/grid.peak) : 1
                        Accessible.name: String(modelData.key) + ' · ' + Ai.money(modelData.cost) + ' · ' + modelData.sessions + ' sessions'
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                P8Text { text: Ai.money(root.projection.total,0) + ' · 13 weeks'; font.weight: Font.DemiBold }
                P8Text { text: 'Active days: ' + (root.projection.activeDays ?? '—') + ' · Streak: ' + (root.projection.streak ?? '—'); muted: true }
                P8Text { text: 'Busiest day: ' + root.projection.busiest; muted: true }
            }
        }
    }
    P8Text { Layout.fillWidth: true; wrapMode: Text.Wrap; muted: true; text: 'API-equivalent estimates, not subscription charges. ' + (root.projection.cohort ? 'Session-start cohorts, not per-call calendar spend.' : 'Local accounting unavailable.') }
}
