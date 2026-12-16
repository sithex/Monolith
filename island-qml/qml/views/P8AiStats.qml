pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AiUsageModel.js" as U
import "P8AiUsageStore.js" as Store

ColumnLayout {
    id: root
    objectName: "aiStatsView"
    required property bool active
    property bool usage: false
    // Pause stream (Live tab): stops the Live pollers and the 1 s clock; the Usage tab is unaffected.
    property bool paused: false
    // Filters live here and are applied in P8AiUsageModel.js: changing one never calls IPC.
    property string envFilter: 'all'
    property string providerFilter: 'all'
    property string range: '7d'
    property string metric: 'cost'
    property real now: Date.now()
    property string notice: ''
    property var fixture: null
    // Instant render: the poll's value, else the last good payload kept in the shared store (survives page recreation).
    readonly property var usageData: fixture ?? usagePoll.value ?? Store.get()
    readonly property string statusText: fixture ? '' : Store.statusText(usageData, usagePoll.busy, now)
    readonly property var model: U.view(usageData, { env: envFilter, provider: providerFilter, range: range, metric: metric })
    readonly property var limitGroups: U.limits(usageData, now).filter(g => providerFilter === 'all' || g.family === providerFilter)
    readonly property var liveAccounts: U.limits(usageData, now)
    readonly property bool limitsView: metric === 'limits'
    readonly property bool usagePolling: usagePoll.active
    signal failure(string message)
    // Natural content for the selected tab; hidden slots and clipped scroller bounds
    // don't contribute (IslandSurface.tsx:92–103).
    readonly property real naturalHeight: topBar.implicitHeight + spacing + statsContent.implicitHeight
    spacing: 8
    onActiveChanged: if (active) now = Date.now()
    readonly property alias usagePollItem: usagePoll
    P8Poll {
        id: usagePoll
        active: root.active && (root.usage || !root.paused) && Backend.test_mode === ''
        command: 'ai_usage'; interval: 60000
        onValueChanged: { root.now = Date.now(); args = {}; Store.put(value, root.now); }
        onErrorChanged: if (error) root.failure(error)
    }
    P8LiveCall { id: bridge }
    Timer { interval: 1000; running: root.active && (root.usage || !root.paused); repeat: true; onTriggered: root.now = Date.now() }
    P8AiUsageBar {
        id: topBar
        objectName: 'aiTopBar'
        Layout.fillWidth: true
        Layout.minimumWidth: 0 // the bar wraps itself; its two-row form must not be held at the one-row width
        usage: root.usage
        paused: root.paused
        env: root.envFilter
        provider: root.providerFilter
        range: root.range
        metric: root.metric
        envOptions: U.envOptions(root.usageData)
        providerOptions: U.providerOptions(root.usageData)
        busy: usagePoll.busy
        statusText: root.statusText
        onPickedTab: u => root.usage = u
        onTogglePause: root.paused = !root.paused
        onPickedEnv: v => root.envFilter = v
        onPickedProvider: v => root.providerFilter = v
        onPickedRange: v => root.range = v
        onPickedMetric: v => root.metric = v
        onRefresh: { usagePoll.args = { force: true }; usagePoll.read(); }
    }
    AppScrollPane {
        id: viewport
        Layout.fillWidth: true; Layout.fillHeight: true
        Layout.leftMargin: -6; Layout.rightMargin: -6
        contentWidth: width
        contentHeight: statsContent.height
        ColumnLayout {
            id: statsContent
            x: 6
            width: viewport.width - 12
            spacing: 10
            P8AgentLive {
                objectName: 'agentLiveCards'
                Layout.fillWidth: true
                active: root.active && !root.usage
                paused: root.paused
                accounts: root.liveAccounts
                historyPage: false
                now: root.now
                fixture: root.fixture?.live ?? null
                claudeFixture: root.fixture?.claude ?? null
                visible: !root.usage
            }
            P8Text { visible: root.usage && !root.model; Layout.fillWidth: true; muted: true; text: usagePoll.error || (root.usageData ? 'Local usage is unavailable' : 'Loading AI usage…') }
            P8Text { visible: root.usage && !!root.model && usagePoll.error !== ''; Layout.fillWidth: true; muted: true; text: 'Showing the last data · ' + usagePoll.error }
            P8AiUsageHero {
                objectName: 'aiHero'
                visible: root.usage && !!root.model && !root.limitsView
                Layout.fillWidth: true
                model: root.model
                metric: root.metric
            }
            P8AiUsageTotals {
                objectName: 'aiTotals'
                visible: root.usage && !!root.model && !root.limitsView
                Layout.fillWidth: true
                model: root.model
            }
            P8AiUsageBreakdown {
                objectName: 'aiBreakdown'
                visible: root.usage && !!root.model && !root.limitsView
                Layout.fillWidth: true
                model: root.model
                metric: root.metric
            }
            P8AiUsageLimits {
                objectName: 'aiLimits'
                visible: root.usage && !!root.usageData && root.limitsView
                Layout.fillWidth: true
                groups: root.limitGroups
                onConnectProvider: provider => bridge.call('ai_connect', {provider}).then(result => {
                    root.notice = result.launched ? 'Complete sign-in in the secure Hermes terminal. Launch does not prove sign-in.' : result.error ?? 'Sign-in unavailable';
                }, error => root.failure(String(error)))
            }
            P8Text {
                visible: root.usage && !!root.model && !root.limitsView
                Layout.fillWidth: true; Layout.leftMargin: 4; Layout.rightMargin: 4
                wrapMode: Text.Wrap; muted: true; font.pixelSize: 11; opacity: .7
                text: 'API-value estimates · by session start'
            }
            P8AgentLive {
                objectName: 'agentHistoryCards'
                Layout.fillWidth: true
                Layout.preferredWidth: 0 // the windows chart must not widen the column past the viewport
                // Only the 5-hour windows chart, only under Limits; Cost/Tokens do no agent polling.
                active: root.active && root.usage && root.limitsView
                historyPage: true
                blocksOnly: true
                now: root.now
                fixture: root.fixture?.live ?? null
                claudeFixture: root.fixture?.claude ?? null
                visible: root.usage && root.limitsView
            }
            P8Text { visible: root.usage && text !== ''; Layout.fillWidth: true; wrapMode: Text.Wrap; text: root.notice }
        }
    }
    onUsageChanged: viewport.contentY = 0
    function scrollToStart() { viewport.contentY = 0; }
    function scrollToEnd() { viewport.contentY = Math.max(0, viewport.contentHeight - viewport.height); }
}
