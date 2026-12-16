pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "settings"

// One top bar for the Usage page: Live|Usage, Environment, Provider on the left; range, view and refresh on the right.
GridLayout {
    id: root
    property bool usage: true
    property string env: "all"
    property string provider: "all"
    property string range: "7d"
    property string metric: "cost"
    property var envOptions: []
    property var providerOptions: []
    property bool busy: false
    property bool paused: false
    signal pickedTab(bool usage)
    signal pickedEnv(string value)
    signal pickedProvider(string value)
    signal pickedRange(string value)
    signal pickedMetric(string value)
    signal refresh()
    signal togglePause()
    // One row when both groups fit, else two rows: [Live|Usage, env, provider] over [range, view, refresh].
    readonly property bool wrapped: width > 0 && width < leftGroup.implicitWidth + rightGroup.implicitWidth + columnSpacing
    columns: wrapped ? 1 : 2
    rowSpacing: 6
    columnSpacing: 6

    RowLayout {
        id: leftGroup
        Layout.fillWidth: true
        Layout.maximumWidth: Number.POSITIVE_INFINITY // a fill row is otherwise capped at its widest fixed child, which pinned the right group next to the tabs
        spacing: 6

    Rectangle {
        id: topTabs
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
                        onClicked: root.pickedTab(topTab.modelData.u)
                    }
                }
            }
        }
    }
    SettingsDropdown {
        objectName: 'aiEnvFilter'
        visible: root.usage
        compact: true
        implicitWidth: 100
        menuMinWidth: 150
        options: [{ value: 'all', label: 'All envs' }].concat(root.envOptions)
        value: root.env
        onSelected: v => root.pickedEnv(v)
    }
    SettingsDropdown {
        objectName: 'aiProviderFilter'
        visible: root.usage
        compact: true
        implicitWidth: 120
        menuMinWidth: 160
        options: [{ value: 'all', label: 'All providers' }].concat(root.providerOptions)
        value: root.provider
        onSelected: v => root.pickedProvider(v)
    }
    }
    RowLayout {
        id: rightGroup
        Layout.alignment: root.wrapped ? Qt.AlignLeft : Qt.AlignRight
        spacing: 6
    Segmented {
        objectName: 'aiRange'
        // The 5-hour/weekly windows have their own clocks: the range does not apply to Limits.
        visible: root.usage && root.metric !== 'limits'
        options: [['24h', '24h'], ['7d', '7d'], ['30d', '30d'], ['90d', '90d']]
        value: root.range
        onPicked: v => root.pickedRange(v)
    }
    Segmented {
        objectName: 'aiMetric'
        visible: root.usage
        options: [['cost', 'Cost'], ['tokens', 'Tokens'], ['limits', 'Limits']]
        value: root.metric
        onPicked: v => root.pickedMetric(v)
    }
    Rectangle {
        objectName: 'aiPause'
        visible: !root.usage
        implicitWidth: pauseRow.implicitWidth + 20
        implicitHeight: 28
        radius: 10
        color: pauseMa.containsMouse ? Theme.v_fill_hi : Theme.v_fill
        border.width: 1
        border.color: root.paused ? Qt.alpha(Theme.accent, .5) : Qt.alpha(Theme.text, .09)
        Accessible.role: Accessible.Button
        Accessible.name: root.paused ? 'Resume stream' : 'Pause stream'
        Row {
            id: pauseRow
            anchors.centerIn: parent
            spacing: 6
            P8Text { text: root.paused ? '\u25b6' : '\u23f8'; font.pixelSize: 10; muted: true; anchors.verticalCenter: parent.verticalCenter }
            P8Text { objectName: 'aiPauseLabel'; text: root.paused ? 'Resume stream' : 'Pause stream'; font.pixelSize: 12; muted: true; anchors.verticalCenter: parent.verticalCenter }
        }
        MouseArea {
            id: pauseMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.togglePause()
        }
    }
    Rectangle {
        objectName: 'aiRefresh'
        visible: root.usage
        implicitWidth: 30
        implicitHeight: 30
        radius: 10
        color: refreshMa.containsMouse && !root.busy ? Theme.v_fill_hi : Theme.v_fill
        opacity: root.busy ? .5 : 1
        P8Text { anchors.centerIn: parent; text: '↻'; font.pixelSize: 16; muted: true }
        MouseArea {
            id: refreshMa
            anchors.fill: parent
            hoverEnabled: true
            enabled: !root.busy
            cursorShape: Qt.PointingHandCursor
            onClicked: root.refresh()
        }
    }
    }
}
