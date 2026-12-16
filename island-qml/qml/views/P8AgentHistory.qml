pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8ClaudeCodeModel.js" as Claude
import "P8LiveFormat.js" as F

ColumnLayout {
    id: root
    required property bool active
    required property real now
    required property var result
    required property var blocks
    required property var claude
    property string claudeError: ''
    property bool blocksOnly: false
    property string source: 'all'
    readonly property var variants: active && claude?.sessions?.length ? Claude.buildHistoryVariants(result?.history ?? null, claude.sessions, blocks, claude.at) : null
    readonly property var chips: variants ? [['all','All'],['hermes','Hermes'],['desktop','Desktop'],['vscode','VS Code'],['cli','CLI']].filter(c => c[0] === 'all' || variants[c[0]]) : []
    readonly property string selected: chips.some(c => c[0] === source) ? source : 'all'
    readonly property var history: variants?.[selected] ?? result?.view?.history ?? null
    readonly property var topSessions: history?.top ?? []
    readonly property var recentBlocks: blocks.slice(-12)
    readonly property real peak: Math.max(0, ...recentBlocks.map(b => b.peak))
    signal copy(string id)
    spacing: 10
    RowLayout {
        visible: root.chips.length > 0 && !root.blocksOnly
        Layout.alignment: Qt.AlignHCenter
        Repeater {
            model: root.chips.map(c => c[0])
            P8Button {
                required property int index
                readonly property var chip: root.chips[index] ?? ['all', 'All']
                text: chip[1]
                selected: root.selected === chip[0]
                onClicked: root.source = chip[0]
            }
        }
    }
    P8LiveCard {
        Layout.fillWidth: true
        visible: !root.blocksOnly
        P8LiveHeader { title: 'Today / this week'; kind: 'spend'; P8LiveBadge { kind: 'estimate'; visible: !!root.history } }
        P8Text { text: root.result ? 'Session history unavailable' : 'Loading…'; muted: true; visible: !root.history?.today }
        RowLayout {
            Layout.fillWidth: true
            visible: !!root.history?.today && !!root.history?.week
            Repeater {
                model: [['Today','today','yesterday','yesterday'],['Last 7 days','week','lastWeek','week before']]
                P8Card {
                    id: tile
                    required property var modelData
                    readonly property var cur: root.history?.[modelData[1]] ?? ({})
                    readonly property var prev: root.history?.[modelData[2]] ?? ({})
                    Layout.fillWidth: true; Layout.preferredWidth: 1
                    P8Text { text: tile.modelData[0]; muted: true }
                    P8Text { text: F.hCost(tile.cur); font.pixelSize: 22; font.weight: Font.DemiBold }
                    P8Text { text: F.tok(tile.cur.tokens)+' tok · '+(tile.cur.sessions ?? 0)+' sessions'; muted: true }
                    P8Text { text: 'vs '+tile.modelData[3]+' '+F.hCost(tile.prev)+F.delta(tile.cur.cost,tile.prev.cost); muted: true }
                }
            }
        }
        P8Text { Layout.fillWidth: true; wrapMode: Text.Wrap; muted: true; text: F.API_EQUIV_NOTE+(root.variants && root.selected !== 'hermes' ? ' · Hermes by session start day, Claude Code by call day' : ' · by session start day') }
        P8Text { Layout.fillWidth: true; wrapMode: Text.Wrap; muted: true; visible: (root.history?.week?.estOut ?? 0) > 0; text: '~ '+F.VS_EST_OUT }
        P8Text { Layout.fillWidth: true; wrapMode: Text.Wrap; muted: true; visible: root.claude?.more === true; text: 'Indexing Claude Code transcripts '+(root.claude?.progress?.pct ?? 0)+'%' }
        P8Text { Layout.fillWidth: true; wrapMode: Text.Wrap; muted: true; visible: (root.claude?.progress?.readErrors ?? 0) > 0; text: (root.claude?.progress?.readErrors ?? 0)+' transcripts could not be read; retrying on refresh' }
        P8Text { Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.error; visible: root.claudeError !== ''; text: 'Claude Code history unavailable: '+root.claudeError }
    }
    RowLayout {
        Layout.fillWidth: true; spacing: 10
        P8LiveCard {
            Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.fillHeight: true
            P8LiveHeader { title: '5-hour windows'; kind: 'blocks'; P8LiveBadge { kind: 'official'; visible: root.recentBlocks.length > 0 } }
            P8Text { text: root.result?.view?.sources?.plugin === 'not installed' ? 'No plan windows: habby-metrics is not installed.' : 'Collecting plan windows while this tab is open'; visible: root.recentBlocks.length === 0; muted: true; Layout.fillWidth: true; wrapMode: Text.Wrap }
            RowLayout {
                visible: root.recentBlocks.length > 0
                Layout.fillWidth: true; Layout.preferredHeight: 56; spacing: 3
                Repeater {
                    model: root.recentBlocks.map(b => b.resetAt)
                    Item {
                        id: blk
                        required property real modelData
                        required property int index
                        readonly property var row: root.recentBlocks[index] ?? ({ resetAt: modelData, peak: 0 })
                        Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.fillHeight: true
                        Accessible.name: 'Reset ' + F.clockAt(blk.row.resetAt, root.now) + ': peak ' + F.pct(blk.row.peak)
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width; height: Math.max(2, Math.min(100, blk.row.peak) * parent.height / 100)
                            color: blk.row.peak >= 80 ? Theme.error : Theme.accent; radius: 2
                        }
                    }
                }
            }
            P8Text { visible: root.recentBlocks.length > 0; text: F.clockAt(root.recentBlocks[0]?.resetAt,root.now)+' · max '+F.pct(root.peak)+' · '+F.clockAt(root.recentBlocks[root.recentBlocks.length-1]?.resetAt,root.now); muted: true }
        }
        P8LiveCard {
            Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.fillHeight: true
            visible: !root.blocksOnly
            P8LiveHeader { title: 'Top sessions this week'; kind: 'top' }
            P8Text { text: root.history ? 'No sessions this week' : root.result ? 'Session history unavailable' : 'Loading…'; muted: true; visible: root.topSessions.length === 0 }
            Repeater {
                model: root.topSessions.map((t, i) => (t.title ?? '') + '#' + i)
                RowLayout {
                    id: topRow
                    required property string modelData
                    required property int index
                    readonly property var row: root.topSessions[index] ?? ({ title: '—', copy: -1 })
                    readonly property string sid: root.result?.history?.top?.[row.copy]?.id ?? ''
                    Layout.fillWidth: true
                    P8Text { text: topRow.row.src ?? ''; muted: true; visible: text !== '' }
                    P8Text { text: topRow.row.title ?? '—'; Layout.fillWidth: true; elide: Text.ElideRight }
                    P8Text { text: F.hCost(topRow.row) }
                    P8LiveLink { text: '⧉'; visible: topRow.sid !== ''; Accessible.name: 'Copy session ID for /resume'; onClicked: root.copy(topRow.sid) }
                }
            }
            P8Text { Layout.fillWidth: true; wrapMode: Text.Wrap; muted: true; visible: !!root.history; text: 'Cache saved '+F.usd(root.history?.savings)+' · subagent share '+F.pct(root.history?.subShare) }
        }
    }
}
