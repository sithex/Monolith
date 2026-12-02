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
    property real dashboardNow: now
    property string notice: ''
    property var fixture: null
    readonly property var usageData: fixture ?? usagePoll.value
    readonly property var dashboard: Ai.dashboard(usageData, periods[periodIndex], dashboardNow)
    readonly property var insights: Ai.insights(usageData, periods[periodIndex])
    readonly property bool usagePolling: usagePoll.active
    signal failure(string message)
    // Natural content for the selected tab; hidden slots and clipped scroller bounds
    // don't contribute (IslandSurface.tsx:92–103).
    readonly property real naturalHeight: topTabs.implicitHeight + spacing + statsContent.implicitHeight
        + (usage ? subTabs.implicitHeight + spacing : 0)
    spacing: 8
    onNowChanged: {
        if (Math.abs(now - dashboardNow) >= 60000)
            dashboardNow = now;
    }
    onFixtureChanged: dashboardNow = now
    onActiveChanged: if (active) now = Date.now()
    P8Poll {
        id: usagePoll
        active: root.active && root.usage && Backend.test_mode === ''
        command: 'ai_usage'; interval: 60000
        onValueChanged: {
            const t = Date.now();
            root.now = t;
            root.dashboardNow = t;
        }
        onErrorChanged: if (error) root.failure(error)
    }
    P8LiveCall { id: bridge }
    Timer { interval: 1000; running: root.active; repeat: true; onTriggered: root.now = Date.now() }
    Rectangle {
        id: topTabs
        Layout.alignment: Qt.AlignLeft
        implicitWidth: topTabsRow.implicitWidth + 4
        implicitHeight: 28
        radius: 10
        color: Theme.v_fill
        RowLayout {
            id: topTabsRow
            anchors.fill: parent
            anchors.margins: 2
            spacing: 2
            Repeater {
                model: [{ label: 'Live', u: false }, { label: 'Usage', u: true }]
                Rectangle {
                    id: topTab
                    required property var modelData
                    readonly property bool sel: root.usage === modelData.u
                    Layout.preferredWidth: topTabTxt.implicitWidth + 20
                    Layout.fillHeight: true
                    radius: 8
                    color: sel ? Theme.v_fill_hi : (topTabMa.containsMouse ? Theme.v_hover : "transparent")
                    P8Text {
                        id: topTabTxt
                        anchors.centerIn: parent
                        text: topTab.modelData.label
                        color: topTab.sel ? Theme.text : Theme.text_secondary
                    }
                    MouseArea {
                        id: topTabMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.usage = topTab.modelData.u
                    }
                }
            }
        }
    }
    RowLayout {
        id: subTabs
        visible: root.usage
        Layout.fillWidth: true
        spacing: 8
        Rectangle {
            implicitWidth: subTabsRow.implicitWidth + 4
            implicitHeight: 28
            radius: 10
            color: Theme.v_fill
            RowLayout {
                id: subTabsRow
                anchors.fill: parent
                anchors.margins: 2
                spacing: 2
                Repeater {
                    model: [{ label: 'Overview', s: false }, { label: 'Sessions', s: true }]
                    Rectangle {
                        id: subTab
                        required property var modelData
                        readonly property bool sel: root.sessions === modelData.s
                        Layout.preferredWidth: subTabTxt.implicitWidth + 20
                        Layout.fillHeight: true
                        radius: 8
                        color: sel ? Theme.v_fill_hi : (subTabMa.containsMouse ? Theme.v_hover : "transparent")
                        P8Text {
                            id: subTabTxt
                            anchors.centerIn: parent
                            text: subTab.modelData.label
                            color: subTab.sel ? Theme.text : Theme.text_secondary
                        }
                        MouseArea {
                            id: subTabMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.sessions = subTab.modelData.s
                        }
                    }
                }
            }
        }
        Item { Layout.fillWidth: true }
        P8Button { visible: root.sessions; text: root.periodLabels[root.periodIndex] + ' ▾'; onClicked: periodMenu.popup()
            Menu {
                id: periodMenu
                Repeater {
                    model: root.periodLabels
                    MenuItem { required property string modelData; required property int index; text: modelData; onTriggered: root.periodIndex = index }
                }
            }
        }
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
                    periodLabels: root.periodLabels
                    periodIndex: root.periodIndex
                    now: root.now
                    onSelectPeriod: i => root.periodIndex = i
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
    onUsageChanged: viewport.contentY = 0
    onSessionsChanged: viewport.contentY = 0
    function scrollToStart() { viewport.contentY = 0; }
    function scrollToEnd() { viewport.contentY = Math.max(0, viewport.contentHeight - viewport.height); }
}
