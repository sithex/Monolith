pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AiModel.js" as Ai

ColumnLayout {
    id: root
    objectName: "aiStatsView"
    required property bool active
    property bool usage: false
    property bool sessions: false
    property int periodIndex: 0
    readonly property var periods: ['today', 'week', 'month']
    readonly property var periodLabels: ['Today', '7 days', '30 days']
    property real now: Date.now()
    property string notice: ''
    property var fixture: null
    readonly property var usageData: fixture ?? usagePoll.value
    readonly property var dashboard: Ai.dashboard(usageData, periods[periodIndex], now)
    readonly property var insights: Ai.insights(usageData, periods[periodIndex])
    readonly property bool usagePolling: usagePoll.active
    signal failure(string message)
    spacing: 10
    P8Poll {
        id: usagePoll
        active: root.active && root.usage && Backend.test_mode === ''
        command: 'ai_usage'; interval: 60000
        onValueChanged: root.now = Date.now()
        onErrorChanged: if (error) root.failure(error)
    }
    P8LiveCall { id: bridge }
    Timer { interval: 1000; running: root.active; repeat: true; onTriggered: root.now = Date.now() }
    RowLayout {
        Layout.alignment: Qt.AlignHCenter
        P8Button { text: 'Live'; selected: !root.usage; onClicked: root.usage = false }
        P8Button { text: 'Usage'; selected: root.usage; onClicked: root.usage = true }
    }
    RowLayout {
        visible: root.usage
        Layout.fillWidth: true
        Item { Layout.fillWidth: true }
        P8Button { text: 'Overview'; selected: !root.sessions; onClicked: root.sessions = false }
        P8Button { text: 'Sessions'; selected: root.sessions; onClicked: root.sessions = true }
        Item { Layout.fillWidth: true }
        P8Button { text: root.periodLabels[root.periodIndex] + ' ▾'; onClicked: periodMenu.popup()
            Menu {
                id: periodMenu
                Repeater {
                    model: root.periodLabels
                    MenuItem { required property string modelData; required property int index; text: modelData; onTriggered: root.periodIndex = index }
                }
            }
        }
    }
    ScrollView {
        id: scroll
        Layout.fillWidth: true; Layout.fillHeight: true
        clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        Flickable {
            id: viewport
            contentHeight: statsContent.height
            ColumnLayout {
            id: statsContent
            width: scroll.availableWidth
            spacing: 10
            P8AgentLive {
                objectName: 'agentLiveCards'
                Layout.fillWidth: true
                active: root.active && !root.usage
                historyPage: false
                now: root.now
                fixture: root.fixture?.live ?? null
                claudeFixture: root.fixture?.claude ?? null
                visible: !root.usage
            }
            P8Text { visible: root.usage && !root.usageData; Layout.fillWidth: true; muted: true; text: usagePoll.error || 'Loading AI usage…' }
            Loader {
                active: root.usage && !!root.dashboard && !root.sessions
                visible: active
                Layout.fillWidth: true
                sourceComponent: P8AiOverview {
                    projection: root.dashboard
                    periodLabel: root.periodLabels[root.periodIndex]
                    now: root.now
                    onConnectProvider: provider => bridge.call('ai_connect', {provider}).then(result => {
                        root.notice = result.launched ? 'Complete sign-in in the secure Hermes terminal. Launch does not prove sign-in.' : result.error ?? 'Sign-in unavailable';
                    }, error => root.failure(String(error)))
                }
            }
            Loader {
                active: root.usage && root.sessions && !!root.usageData
                visible: active
                Layout.fillWidth: true
                sourceComponent: P8AiSessions { projection: root.insights; periodLabel: root.periodLabels[root.periodIndex] }
            }
            P8AgentLive {
                objectName: 'agentHistoryCards'
                Layout.fillWidth: true
                active: root.active && root.usage
                historyPage: true
                now: root.now
                fixture: root.fixture?.live ?? null
                claudeFixture: root.fixture?.claude ?? null
                visible: root.usage
            }
            P8Text { visible: root.usage && text !== ''; Layout.fillWidth: true; wrapMode: Text.Wrap; text: root.notice }
        }
    }
    }
    onUsageChanged: viewport.contentY = 0
    onSessionsChanged: viewport.contentY = 0
    function scrollToStart() { viewport.contentY = 0; }
    function scrollToEnd() { viewport.contentY = Math.max(0, viewport.contentHeight - viewport.height); }
}
