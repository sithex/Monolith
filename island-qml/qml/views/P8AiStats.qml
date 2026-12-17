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
    // "live" | "stats" | "limits". Cold start is Stats; the page is kept alive, so re-opening the island keeps the last tab.
    property string page: 'stats'
    readonly property bool statsView: page === 'stats'
    readonly property bool limitsView: page === 'limits'
    readonly property bool usageActive: page !== 'live'
    // First-visit mounting: a tab body is built the first time it is shown and then kept (instant switches).
    property bool liveSeen: page === 'live'
    property bool statsSeen: page === 'stats'
    property bool limitsSeen: page === 'limits'
    // Pause stream (Live tab): stops the Live pollers and the 1 s clock; the Stats and Limits tabs are unaffected.
    property bool paused: false
    // Filters live here and are applied in P8AiUsageModel.js: changing one never calls IPC.
    property string envFilter: 'all'
    property string providerFilter: 'all'
    property string range: '7d'
    property string metric: 'cost'   // 'cost' | 'tokens' (Stats only)
    property real now: Date.now()
    property string notice: ''
    property var fixture: null
    // Instant render: the poll's value, else the last good payload kept in the shared store (survives page recreation).
    readonly property var usageData: fixture ?? usagePoll.value ?? Store.get()
    readonly property string statusText: fixture ? '' : Store.statusText(usageData, usagePoll.busy, now)
    readonly property var model: U.view(usageData, { env: envFilter, provider: providerFilter, range: range, metric: metric })
    readonly property var limitGroups: liveAccounts.filter(g => providerFilter === 'all' || g.family === providerFilter)
    readonly property var liveAccounts: U.limits(usageData, now)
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
        active: root.active && (root.usageActive || !root.paused) && Backend.test_mode === ''
        command: 'ai_usage'; interval: 60000
        // Opening the island with a fresh stored payload (< 55 s) waits out the core's 60 s cache instead of an IPC + parse.
        deferMs: () => {
            const held = Store.get();
            const age = held ? Store.ageMs(held, Date.now()) : -1;
            return age >= 0 && age < 55000 ? 60000 - age : 0;
        }
        onReceived: { root.now = Date.now(); args = {}; Store.put(value, root.now); }
        onErrorChanged: if (error) root.failure(error)
    }
    P8LiveCall { id: bridge }
    Timer {
        objectName: "aiClock"
        // Only Live shows second-resolution clocks; the Stats and Limits countdowns have minute precision.
        interval: root.page === 'live' ? 1000 : 30000
        running: root.active && (root.usageActive || !root.paused)
        repeat: true
        onTriggered: root.now = Date.now()
    }
    P8AiUsageBar {
        id: topBar
        objectName: 'aiTopBar'
        Layout.fillWidth: true
        Layout.minimumWidth: 0 // the bar wraps itself; its two-row form must not be held at the one-row width
        page: root.page
        paused: root.paused
        env: root.envFilter
        provider: root.providerFilter
        range: root.range
        metric: root.metric
        envOptions: U.envOptions(root.usageData)
        providerOptions: U.providerOptions(root.usageData)
        busy: usagePoll.busy
        statusText: root.statusText
        onPickedPage: v => root.switchPage(v)
        onTogglePause: root.paused = !root.paused
        onPickedEnv: v => root.envFilter = v
        onPickedProvider: v => root.providerFilter = v
        onPickedRange: v => root.range = v
        onPickedMetric: v => root.metric = v
        onRefresh: { usagePoll.args = { force: true }; usagePoll.read(); }
    }
    // Tab switches play the island's Page transition (style and speed from Settings → Appearance).
    P8AiTabTransition {
        id: tabStage
        Layout.fillWidth: true; Layout.fillHeight: true
        Layout.leftMargin: -6; Layout.rightMargin: -6
    AppScrollPane {
        id: viewport
        anchors.fill: parent
        contentWidth: width
        contentHeight: statsContent.height
        ColumnLayout {
            id: statsContent
            x: 6
            width: viewport.width - 12
            spacing: 10
            Loader {
                id: liveLoader
                objectName: 'aiLiveLoader'
                Layout.fillWidth: true
                active: root.liveSeen || root.page === 'live'
                visible: root.page === 'live'
                sourceComponent: P8AgentLive {
                    objectName: 'agentLiveCards'
                    width: liveLoader.width
                    active: root.active && root.page === 'live'
                    paused: root.paused
                    accounts: root.liveAccounts
                    historyPage: false
                    now: root.now
                    fixture: root.fixture?.live ?? null
                    claudeFixture: root.fixture?.claude ?? null
                }
            }
            Loader {
                id: limitsLoader
                objectName: 'aiLimitsLoader'
                Layout.fillWidth: true
                active: root.limitsSeen || root.limitsView
                visible: root.limitsView && !!root.usageData
                sourceComponent: P8AiProviders {
                    objectName: 'aiProviders'
                    width: limitsLoader.width
                    onConnectProvider: provider => bridge.call('ai_connect', {provider}).then(result => {
                        root.notice = result.launched ? 'Complete sign-in in the secure Hermes terminal. Launch does not prove sign-in.' : result.error ?? 'Sign-in unavailable';
                    }, error => root.failure(String(error)))
                    provider: root.providerFilter
                    range: root.range
                    env: root.envFilter
                    now: root.now
                    summaries: root.limitsView ? U.providerSummaries(root.usageData,
                        { range, env, metric: root.metric }, root.liveAccounts) : []
                }
            }
            P8Text { visible: root.usageActive && !root.model; Layout.fillWidth: true; muted: true; text: usagePoll.error || (root.usageData ? 'Local usage is unavailable' : 'Loading AI usage…') }
            P8Text { visible: root.usageActive && !!root.model && usagePoll.error !== ''; Layout.fillWidth: true; muted: true; text: 'Showing the last data · ' + usagePoll.error }
            Loader {
                id: statsLoader
                objectName: 'aiStatsLoader'
                Layout.fillWidth: true
                active: root.statsSeen || root.statsView
                visible: root.statsView && !!root.model
                sourceComponent: ColumnLayout {
                    width: statsLoader.width
                    spacing: 10
                    P8AiText {
                        objectName: 'aiCoverage'
                        // All time only; empty (and hidden) when the payload has no `coverage` (cores before r3).
                        visible: root.range === 'all' && text !== ''
                        text: root.range === 'all' ? U.coverageText(root.usageData) : ''
                        Layout.fillWidth: true; Layout.leftMargin: 4; Layout.rightMargin: 4
                        dim: true; font.pixelSize: 11; wrapMode: Text.Wrap
                    }
                    P8AiUsageHero {
                        objectName: 'aiHero'
                        Layout.fillWidth: true
                        model: root.model
                        metric: root.metric
                    }
                    P8AiUsageTotals {
                        objectName: 'aiTotals'
                        Layout.fillWidth: true
                        model: root.model
                    }
                    P8AiUsageBreakdown {
                        objectName: 'aiBreakdown'
                        Layout.fillWidth: true
                        model: root.model
                        metric: root.metric
                    }
                    P8Text {
                        Layout.fillWidth: true; Layout.leftMargin: 4; Layout.rightMargin: 4
                        wrapMode: Text.Wrap; muted: true; font.pixelSize: 11; opacity: .7
                        text: 'API-value estimates · by session start'
                    }
                }
            }
            P8Text { visible: root.usageActive && text !== ''; Layout.fillWidth: true; wrapMode: Text.Wrap; text: root.notice }
        }
    }
    }
    readonly property var pageOrder: ['live', 'stats', 'limits']
    // A user pick animates; programmatic `page` changes (restore, tests) stay instant.
    function switchPage(v) {
        if (v === page) return;
        const side = pageOrder.indexOf(v) < pageOrder.indexOf(page) ? -1 : 1;
        // Iris grows from the clicked tab, like the island's iris grows from the click point.
        const chip = topBar.tabsItem ? topBar.tabsItem.chipFor(v) : null;
        const origin = chip ? chip.mapToItem(null, chip.width / 2, chip.height / 2) : null;
        tabStage.run(() => { root.page = v; }, side, origin);
    }
    onPageChanged: {
        if (page === 'live') liveSeen = true
        else if (page === 'stats') statsSeen = true
        else if (page === 'limits') limitsSeen = true
        viewport.contentY = 0
        if (active && !fixture) now = Date.now()
    }
    function scrollToStart() { viewport.contentY = 0; }
    function scrollToEnd() { viewport.contentY = Math.max(0, viewport.contentHeight - viewport.height); }
}