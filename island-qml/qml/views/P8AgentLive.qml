pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AgentLiveStore.js" as Store
import "P8AgentLiveModel.js" as Feed
import "P8LiveFormat.js" as F

ColumnLayout {
    id: root
    required property bool active
    required property bool historyPage
    // History page showing only the 5-hour windows chart (AI Stats > Limits).
    property bool blocksOnly: false
    required property real now
    property var fixture: null
    property var claudeFixture: null
    property var result: null
    readonly property var snapshot: fixture ?? result
    readonly property var v: snapshot?.view ?? ({})
    readonly property var head: v.header ?? ({})
    readonly property var context: v.context ?? ({})
    readonly property var cache: v.cache ?? ({})
    readonly property var turn: v.turn ?? ({})
    readonly property var session: v.session ?? ({})
    readonly property var alerts: (v.alerts ?? []).filter(a => a.validUntil === undefined || a.validUntil > now)
    readonly property bool polling: poller.running
    readonly property bool hasSession: !!v.who?.id || !!head.model || !!v.session
    property bool breakdown: false
    property string error: ''
    property string note: ''
    spacing: 10
    function copy(id) {
        if (!id) return;
        bridge.call('terminal_copy', {text:id}).then(() => { root.note = 'Session ID copied for /resume'; }, () => { root.note = 'Could not copy session ID'; });
    }
    P8LiveCall { id: bridge }
    P8LivePoller {
        id: poller
        running: root.active && !root.fixture && (Backend.test_mode === '' || Backend.test_mode === 'p8-render')
        reader: function () {
            const epoch = generation, page = root.historyPage ? 'history' : 'live';
            const deps = {poll: view => bridge.call('agent_live_raw', {req: {view}}), blocks: op => bridge.call('agent_live_blocks', {op})};
            return Store.tickOnce(deps, page, () => running && generation === epoch);
        }
        delayFn: () => Feed.nextDelay(root.historyPage ? 'history' : 'live', root.result?.active === true)
        onAccepted: value => { root.result = value; root.error = ''; }
        onFailed: message => { root.error = message; }
    }
    component Metric: P8LiveCard {
        id: metric
        property string title
        property string kind
        property string provenance
        property var rows: []
        Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.fillHeight: true
        P8LiveHeader { title: metric.title; kind: metric.kind; P8LiveBadge { kind: metric.provenance; visible: kind !== '' } }
        P8LiveKv { visible: metric.rows.length > 0; entries: metric.rows }
    }
    P8LiveCard {
        visible: !root.historyPage && (!root.snapshot || root.hasSession)
        Layout.fillWidth: true
        P8LiveHeader {
            title: root.head.model ?? 'Hermes'; kind: 'claude'; tint: F.familyTint(root.head.family)
            P8LiveBadge { text: 'TEAM'; visible: !!root.head.team; tint: F.GOLD }
            P8LiveDot { status: root.head.status ?? 'idle'; visible: !!root.head.status }
            P8Text { muted: true; text: root.head.status ? (F.STATUS_TEXT[root.head.status] ?? root.head.status) + (root.head.statusProv === 'estimate' ? ' (log)' : '') : '—' }
            P8Text { text: F.dur(root.now-root.head.turnStartedAt); visible: F.isNum(root.head.turnStartedAt) }
        }
        RowLayout {
            Layout.fillWidth: true
            P8Text { text: root.head.title ?? (root.hasSession ? 'Untitled session' : 'Reading Hermes activity…'); Layout.fillWidth: true; elide: Text.ElideRight }
            P8LiveLink { text: (root.v.who?.short ?? '')+' ⧉'; visible: !!root.v.who?.id; Accessible.name: 'Copy Hermes session ID for /resume'; onClicked: root.copy(root.v.who?.id) }
        }
    }
    P8LiveCard {
        visible: !root.historyPage && Boolean(root.snapshot) && !root.hasSession
        Layout.fillWidth: true
        P8LiveHeader { title: 'No live session'; kind: 'now' }
        P8Text {
            readonly property string db: root.v.sources?.db ?? ''
            readonly property string dbIssue: db && db !== 'ok' && db !== 'n/a' && db !== 'no live session' ? (' (state.db: ' + db + ')') : ''
            text: 'No live Hermes session found' + dbIssue
            font.pixelSize: 13
            font.weight: Font.DemiBold
            Layout.topMargin: 4
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }
        P8LiveText {
            text: 'Start a Hermes session and its activity, context, cache and cost appear here.'
            hint: true
            Layout.topMargin: 4
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }
        P8LiveText {
            visible: root.v.sources?.plugin === 'not installed'
            text: 'Detailed activity also needs the optional habby-metrics plugin, which is not installed.'
            hint: true
            Layout.topMargin: 4
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }
    }
    Repeater {
        model: root.historyPage ? 0 : Math.min(4, root.alerts.length)
        P8LiveCard {
            id: alert
            required property int index
            readonly property var item: root.alerts[index] ?? ({})
            Layout.fillWidth: true
            P8Text { text: alert.item.text ?? ''; color: Theme.error; Layout.fillWidth: true; wrapMode: Text.Wrap }
        }
    }
    P8LiveCard {
        Layout.fillWidth: true
        visible: !root.historyPage && root.hasSession
        P8LiveHeader { title: 'Activity'; kind: 'now'; P8LiveBadge { kind: root.v.activity?.prov ?? ''; visible: !!kind } }
        RowLayout {
            Layout.fillWidth: true
            P8Text { text: root.v.activity?.text ?? 'No activity'; Layout.fillWidth: true; elide: Text.ElideRight }
            P8Text { text: F.dur(root.now-root.v.activity?.since); visible: F.isNum(root.v.activity?.since); muted: true }
        }
        P8LiveSteps { steps: root.v.activity?.steps ?? [] }
    }
    RowLayout {
        Layout.fillWidth: true; spacing: 10
        visible: !root.historyPage && root.hasSession
        Metric {
            title: 'Context'; kind: 'context'; provenance: root.context.prov ?? ''
            RowLayout {
                Layout.fillWidth: true
                P8Text { Layout.fillWidth: true; text: F.isNum(root.context.used) ? F.tok(root.context.used)+' / '+F.tok(root.context.max) : 'Unavailable'; muted: true }
                P8Text { text: F.pct(root.context.pct,1) }
            }
            P8LiveMeter { value: root.context.pct ?? 0; label: 'Context window used' }
            P8Text { text: 'Compactions '+(root.context.compressions ?? '—')+(F.isNum(root.context.callsLeft) ? ' · ≈ '+root.context.callsLeft+' calls left' : ''); muted: true }
            P8LiveLink { text: root.breakdown ? 'Hide breakdown' : 'Breakdown'; visible: (root.context.breakdown ?? []).length > 0; onClicked: root.breakdown = !root.breakdown }
            P8LiveKv { visible: root.breakdown; entries: (root.context.breakdown ?? []).map(b => [b.label, F.tok(b.tokens)]) }
        }
        Metric {
            title: 'Cache'; kind: 'cache'; provenance: 'estimate'
            rows: [['hit session',F.pct(root.cache.hitSession)],['hit last',F.pct(root.cache.hitLast)],['cold re-cost',F.usd(root.cache.recost)],['last call',F.ago(root.cache.lastCallAt,root.now)]]
            RowLayout {
                P8LiveDot { status: root.cache.expiresAt > root.now ? 'warm' : 'cold'; visible: F.isNum(root.cache.expiresAt) }
                P8Text { muted: true; text: !F.isNum(root.cache.expiresAt) ? '—' : root.cache.expiresAt > root.now ? 'warm · '+F.dur(root.cache.expiresAt-root.now) : 'cold' }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true; spacing: 10
        visible: !root.historyPage && root.hasSession
        Metric {
            title: 'This turn'; kind: 'turn'; provenance: root.turn.prov ?? ''
            rows: [['API calls',String(root.turn.calls ?? '—')],['turn $',F.usd(root.turn.cost)],['input',F.tok(root.turn.input)],['output',F.tok(root.turn.output)],[root.turn.tpsGen ? 'gen tok/s' : 'tok/s', F.tok(root.turn.tps)],['TTFB',F.msFine(root.turn.ttfbMs)]]
            P8LiveSpark { values: root.turn.latencies ?? []; width: 110; height: 14; label: 'Latency per API call'; visible: values.length > 1; tint: Theme.accent }
        }
        Metric {
            title: 'Session'; kind: 'spend'; provenance: 'estimate'
            rows: [['cache saved',F.usd(root.session.savings)],['tokens',F.tok(root.session.total)],['API calls',String(root.v.stats?.calls ?? '—')],['turns',String(root.v.stats?.turns ?? '—')],['avg latency',root.v.stats?.avgLatencyS == null ? '—' : root.v.stats.avgLatencyS.toFixed(1)+' s'],['tools',String(root.session.tools ?? '—')]]
            P8Text { text: F.usd(root.session.cost)+' API value · + subagents '+F.usd(root.session.subCost); Layout.fillWidth: true; wrapMode: Text.Wrap }
            P8Text { text: 'Includes '+root.session.continuations+' earlier segments'; visible: root.session.continuations > 0; muted: true }
        }
    }
    P8LiveCard {
        id: agentsCard
        Layout.fillWidth: true
        visible: !root.historyPage && root.hasSession
        readonly property var rows: [...(root.v.agents?.main ? [root.v.agents.main] : []), ...(root.v.agents?.subs ?? [])]
        P8LiveHeader { title: 'Agents'; kind: 'agents' }
        Repeater {
            model: agentsCard.rows.map((a, i) => (a.role ?? 'Hermes') + '#' + i)
            delegate: ColumnLayout {
                id: agent
                required property string modelData
                required property int index
                readonly property var row: agentsCard.rows[index] ?? ({})
                property bool expanded: false
                Layout.fillWidth: true
                RowLayout {
                    Layout.fillWidth: true
                    P8LiveLink { text: agent.expanded ? '▾' : '▸'; Accessible.name: 'Expand agent'; onClicked: agent.expanded = !agent.expanded }
                    P8LiveDot { status: agent.row.status ?? 'idle' }
                    P8Text { text: agent.row.role ?? 'Hermes'; Layout.fillWidth: true; elide: Text.ElideRight; font.weight: Font.DemiBold }
                    P8Text { text: agent.row.model ?? ''; muted: true }
                    P8Text { text: F.usd(agent.row.cost) }
                }
                P8LiveKv { visible: agent.expanded; entries: [['status', agent.row.status ?? 'idle'], ['context', F.pct(agent.row.ctx?.pct)], ['input', F.tok(agent.row.tokens?.input)], ['output', F.tok(agent.row.tokens?.output)]] }
            }
        }
    }
    P8ClaudeCode { id: claudeCard; Layout.fillWidth: true; active: root.active && !root.blocksOnly; historyPage: root.historyPage; now: root.now; fixture: root.claudeFixture }
    P8AgentHistory {
        Layout.fillWidth: true
        visible: root.historyPage
        active: root.active && root.historyPage
        blocksOnly: root.blocksOnly
        now: root.now
        result: root.snapshot
        blocks: root.fixture?.blocks ?? (root.result ? Store.blocks() : [])
        claude: claudeCard.snapshot
        claudeError: claudeCard.error
        onCopy: id => root.copy(id)
    }
    P8Text { Layout.fillWidth: true; wrapMode: Text.Wrap; muted: true; text: root.error || root.v.historyError || root.note; visible: text !== '' }
    P8LiveText {
        Layout.fillWidth: true; Layout.leftMargin: 4; Layout.rightMargin: 4; wrapMode: Text.Wrap; hint: true; opacity: 0.7
        text: {
            if (root.historyPage || !root.v.sources) return '';
            const s = root.v.sources;
            const dbTxt = s.db === 'db busy' ? 'db busy (last view)' : 'db ' + (s.db ?? 'n/a');
            return 'plugin ' + (s.plugin ?? 'n/a') + ' · plan ' + (s.plan ?? 'n/a') + ' · ' + dbTxt + ' · log ' + (s.log ?? 'n/a');
        }
        visible: text !== ''
    }
}
