pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AgentLiveStore.js" as Store
import "P8AgentLiveModel.js" as Feed
import "P8LiveFormat.js" as F
import "P8LiveCardsModel.js" as Cards

ColumnLayout {
    id: root
    required property bool active
    required property bool historyPage
    // History page showing only the 5-hour windows chart (AI Stats > Limits).
    property bool blocksOnly: false
    required property real now
    // Pause stream: nothing polls and the clock the view reads stays put while true.
    property bool paused: false
    // Account limit groups from P8AiStats' single ai_usage poller (U.limits output), for the quota pills.
    property var accounts: []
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
        running: root.active && !root.paused && !root.fixture && (Backend.test_mode === '' || Backend.test_mode === 'p8-render')
        reader: function () {
            const epoch = generation, page = root.historyPage ? 'history' : 'live';
            const deps = {poll: view => bridge.call('agent_live_raw', {req: {view}}), blocks: op => bridge.call('agent_live_blocks', {op})};
            return Store.tickOnce(deps, page, () => running && generation === epoch);
        }
        delayFn: () => Feed.nextDelay(root.historyPage ? 'history' : 'live', root.result?.active === true)
        onAccepted: value => { root.result = value; root.error = ''; }
        onFailed: message => { root.error = message; }
    }
    readonly property var cards: !historyPage && hasSession ? Cards.build(v, now) : null
    readonly property var pills: historyPage ? [] : Cards.quotaPills(accounts)
    readonly property var lastSess: !historyPage && Boolean(snapshot) && !hasSession ? Cards.lastSession(v, now) : null
    P8LiveQuotaPills { objectName: 'liveQuotaPills'; Layout.fillWidth: true; pills: root.pills }
    Repeater {
        model: root.historyPage ? 0 : Math.min(4, root.alerts.length)
        P8LiveTile {
            id: alert
            required property int index
            readonly property var item: root.alerts[index] ?? ({})
            Layout.fillWidth: true
            P8Text { text: alert.item.text ?? ''; color: Theme.error; Layout.fillWidth: true; wrapMode: Text.Wrap }
        }
    }
    P8LiveTile {
        visible: !root.historyPage && !root.snapshot
        Layout.fillWidth: true
        P8Text { text: 'Reading Hermes activity…'; muted: true }
    }
    P8LiveSessionCard {
        visible: root.cards !== null
        Layout.fillWidth: true
        s: root.cards?.session ?? ({})
        paused: root.paused
        picker: Cards.picker(root.v, root.now)
        currentId: root.v.who?.id ?? ''
        onCopyId: root.copy(root.v.who?.id)
        onPicked: id => { Store.setPinned(id); poller.refresh(); }
    }
    GridLayout {
        id: grid
        visible: root.cards !== null
        Layout.fillWidth: true
        columns: width >= 560 ? 2 : 1
        columnSpacing: 10
        rowSpacing: 10
        P8LiveContextCard { Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.fillHeight: true; c: root.cards?.context ?? ({}) }
        P8LiveCacheCard { Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.fillHeight: true; c: root.cards?.cache ?? ({}) }
        P8LiveTurnCard { Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.fillHeight: true; t: root.cards?.turn ?? ({}) }
        P8LiveTotalsCard { Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.fillHeight: true; t: root.cards?.totals ?? ({}) }
    }
    P8LiveTile {
        objectName: 'liveEmptyCard'
        visible: !root.historyPage && Boolean(root.snapshot) && !root.hasSession
        Layout.fillWidth: true
        RowLayout {
            Layout.fillWidth: true
            P8Text { text: 'No live session'; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.fillWidth: true }
            P8LiveMono { text: root.lastSess?.ended ?? ''; dim: true; font.pixelSize: 11 }
        }
        P8Text {
            readonly property string db: root.v.sources?.db ?? ''
            readonly property string dbIssue: db && db !== 'ok' && db !== 'n/a' && db !== 'no live session' ? (' (state.db: ' + db + ')') : ''
            visible: !root.lastSess
            text: 'Start a Hermes session and its activity, context, cache and cost appear here.' + dbIssue
            muted: true; Layout.fillWidth: true; wrapMode: Text.Wrap
        }
        RowLayout {
            visible: !!root.lastSess
            Layout.fillWidth: true
            spacing: 8
            P8ProviderIcon { provider: root.lastSess?.provider ?? 'other'; size: 12 }
            P8LiveMono { text: root.lastSess?.model ?? ''; muted: true }
            P8Text { text: root.lastSess?.title ?? ''; Layout.fillWidth: true; elide: Text.ElideRight; font.weight: Font.DemiBold }
        }
        P8LiveText {
            visible: root.v.sources?.plugin === 'not installed'
            text: 'Detailed activity (time to first token, live tool) needs the optional habby-metrics plugin, which is not installed.'
            hint: true; Layout.fillWidth: true; wrapMode: Text.Wrap
        }
        P8LiveTotalsCard { visible: !!root.lastSess; Layout.fillWidth: true; footer: false; t: root.lastSess?.totals ?? ({}); color: 'transparent'; border.width: 0; pad: 0; Layout.topMargin: 2 }
    }
    P8ClaudeCode { id: claudeCard; Layout.fillWidth: true; active: root.active && !root.paused && !root.blocksOnly; historyPage: root.historyPage; now: root.now; fixture: root.claudeFixture }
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
