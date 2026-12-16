pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8ClaudeCodeStore.js" as Store
import "P8AgentLiveModel.js" as Feed
import "P8LiveFormat.js" as F

P8LiveTile {
    id: root
    objectName: 'claudeCodeCard'
    required property bool active
    required property real now
    property bool historyPage: false
    property var fixture: null
    property var result: null
    readonly property var snapshot: fixture ?? result
    readonly property var live: snapshot?.live ?? null
    readonly property var sessions: live?.sessions ?? []
    readonly property bool polling: poller.running
    property string error: ''
    bodySpacing: 6
    // Shown only when Claude Code has something to say (a session, or a failed read); hidden while history is shown.
    visible: !historyPage && (sessions.length > 0 || (!!live && !!live.unavailable) || (!live && error !== ''))
    P8LiveCall { id: bridge }
    P8LivePoller {
        id: poller
        running: root.active && !root.fixture && (Backend.test_mode === '' || Backend.test_mode === 'p8-render')
        reader: function () {
            const epoch = generation, page = root.historyPage ? 'history' : 'live';
            return Store.tickOnce(req => bridge.call('claude_code_raw', {req}), page, () => running && generation === epoch);
        }
        delayFn: () => root.result?.more ? 50 : Feed.nextDelay(root.historyPage ? 'history' : 'live', root.sessions.some(s => s.status !== 'idle'))
        onAccepted: value => { root.result = value; root.error = ''; }
        onFailed: message => { root.error = message; }
    }
    P8LiveHeader { title: 'Claude Code'; kind: 'claude'; tint: F.CLAUDE
        P8LiveBadge { kind: 'estimate'; visible: root.sessions.length > 0; tip: F.VS_EST_TIP }
    }
    P8Text {
        visible: text !== ''
        Layout.fillWidth: true; wrapMode: Text.Wrap; muted: true
        text: root.live?.unavailable ? 'Claude Code data unavailable: '+root.live.unavailable
            : root.live?.noFolder ? 'No Claude Code folder (~/.claude)'
            : !root.live ? (root.error ? 'Claude Code data unavailable: '+root.error : 'Loading…')
            : !root.sessions.length ? 'No live Claude Code session (idle > '+root.live.idleHideMin+' min hidden)' : ''
    }
    Repeater {
        model: root.sessions.map(s => s.id)   // keyed by s.id (ClaudeCodeCard.tsx): a poll keeps the expanded row
        delegate: ColumnLayout {
            id: session
            required property string modelData
            property bool expanded: false
            readonly property var row: root.sessions.find(s => s.id === modelData) ?? ({ id: modelData, status: "idle", since: null })
            Layout.fillWidth: true
            spacing: 4
            RowLayout {
                Layout.fillWidth: true
                P8LiveLink { text: session.expanded ? '▾' : '▸'; Accessible.name: 'Expand Claude Code session'; onClicked: session.expanded = !session.expanded }
                P8LiveDot { status: session.row.status === 'working' ? 'tool' : session.row.status }
                P8Text { text: session.row.src || 'Claude Code'; muted: true }
                P8Text { text: session.row.project || 'session '+session.row.short; Layout.fillWidth: true; elide: Text.ElideRight; font.weight: Font.DemiBold }
                P8LiveBadge { text: session.row.model ?? ''; visible: text !== ''; tint: Theme.accent }
                P8Text { text: F.pct(session.row.ctx?.pct)+' · '+F.vsCost(session.row) }
            }
            RowLayout {
                Layout.fillWidth: true
                P8Text { text: F.vsStatusText(session.row); Layout.fillWidth: true; elide: Text.ElideRight; muted: true }
                P8Text { text: F.isNum(session.row.indexing) ? 'reading '+session.row.indexing+'%' : ''; visible: text !== ''; muted: true }
                P8Text { text: F.dur(root.now-session.row.since); visible: F.isNum(session.row.since); muted: true }
            }
            ColumnLayout {
                visible: session.expanded
                Layout.fillWidth: true
                P8Text { text: 'Context '+F.tok(session.row.ctx?.used)+' / '+F.tok(session.row.ctx?.max); visible: !!session.row.ctx; muted: true }
                P8LiveMeter { value: session.row.ctx?.pct ?? 0; visible: !!session.row.ctx; label: 'Context window used' }
                P8LiveKv { entries: [ ['in',F.tok(session.row.tokens?.input)], ['out',F.tok(session.row.tokens?.output)], ['cache rd',F.tok(session.row.tokens?.cacheRead)], ['cache wr',F.tok(session.row.tokens?.cacheWrite)], ['calls',String(session.row.calls ?? '—')], ['hit last',F.pct(session.row.hitLast)], ['subagents',String(session.row.subagents ?? 0)], ['sub $',F.usd(session.row.subCost)], ['compactions',String(session.row.compactions ?? 0)], ['cost',F.vsCost(session.row)] ] }
                P8Text { text: '~ output partly estimated (mid-stream transcript lines)'; visible: !!session.row.outEstimated; muted: true }
                P8Text { text: session.row.error ? 'Transcript unavailable: ' + session.row.error : ''; visible: text !== ''; muted: true }
            }
        }
    }
    P8Text { text: '+'+(root.live?.more ?? 0)+' more ('+root.sessions.length+' shown)'; visible: (root.live?.more ?? 0) > 0; muted: true }
    P8Text { text: 'Refresh failed: '+root.error; visible: !!root.live && root.error !== ''; muted: true }
}
