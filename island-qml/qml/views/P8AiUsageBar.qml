pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AiUsageModel.js" as U

// One compact top bar for the Usage page: [Live|Usage] / env ▾ / provider ▾ on the left;
// range, view and refresh on the right. Wraps to two rows when the groups do not fit.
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
    // Small muted freshness text ("updated 2m ago" / "Refreshing…"); shown only when there is room.
    property string statusText: ""
    signal pickedTab(bool usage)
    signal pickedEnv(string value)
    signal pickedProvider(string value)
    signal pickedRange(string value)
    signal pickedMetric(string value)
    signal refresh()
    signal togglePause()
    readonly property real statusWidth: statusLabel.implicitWidth + 8
    readonly property bool wrapped: width > 0 && width < leftGroup.implicitWidth + rightCore.implicitWidth + columnSpacing
    readonly property bool statusShown: statusText !== '' && usage && width > 0
        && (wrapped ? width > rightCore.implicitWidth + statusWidth : width > leftGroup.implicitWidth + rightCore.implicitWidth + columnSpacing + statusWidth)
    columns: wrapped ? 1 : 2
    rowSpacing: 6
    columnSpacing: 6

    RowLayout {
        id: leftGroup
        // Snug on the left; the right group takes the rest of the row and pins its controls to the right edge.
        Layout.alignment: Qt.AlignLeft
        spacing: 2
        P8AiSeg {
            objectName: 'aiTopTabs'
            Layout.rightMargin: 4
            options: [['live', 'Live', '#e88c72'], ['usage', 'Usage']]
            value: root.usage ? 'usage' : 'live'
            onPicked: v => root.pickedTab(v === 'usage')
        }
        P8Text { visible: root.usage; text: '/'; muted: true; opacity: .6; font.pixelSize: 12 }
        P8AiFilter {
            objectName: 'aiEnvFilter'
            visible: root.usage
            menuMinWidth: 150
            options: [{ value: 'all', label: 'All envs' }].concat(root.envOptions)
            value: root.env
            onSelected: v => root.pickedEnv(v)
        }
        P8Text { visible: root.usage; text: '/'; muted: true; opacity: .6; font.pixelSize: 12 }
        P8AiFilter {
            objectName: 'aiProviderFilter'
            visible: root.usage
            menuMinWidth: 160
            options: [{ value: 'all', label: 'All providers' }].concat(root.providerOptions.map(o => ({ value: o.value, label: o.label, provider: o.value })))
            value: root.provider
            onSelected: v => root.pickedProvider(v)
        }
    }
    RowLayout {
        id: rightGroup
        Layout.fillWidth: true
        spacing: 6
        // Pushes everything after it to the right edge, on one row or when wrapped to a second one.
        Item { Layout.fillWidth: true }
        P8Text {
            id: statusLabel
            objectName: 'aiStatus'
            visible: root.statusShown
            text: root.statusText
            muted: true; font.pixelSize: 10; opacity: .8
            Layout.rightMargin: 2
        }
        RowLayout {
            id: rightCore
            spacing: 6
            // The 5-hour/weekly windows have their own clocks, so the range does not apply to Limits. Its slot
            // keeps its width and the chips fade out: Cost / Tokens / Limits never shift when switching.
            Item {
                visible: root.usage
                implicitWidth: rangeSeg.implicitWidth
                implicitHeight: rangeSeg.implicitHeight
                P8AiSeg {
                    id: rangeSeg
                    objectName: 'aiRange'
                    readonly property bool applies: root.metric !== 'limits'
                    opacity: applies ? 1 : 0
                    visible: opacity > 0
                    enabled: applies
                    Behavior on opacity { enabled: !Theme.reduce_motion; NumberAnimation { duration: rangeSeg.duration; easing.type: Easing.OutCubic } }
                    options: [['24h', '24h'], ['7d', '7d'], ['30d', '30d'], ['90d', '90d'], ['all', 'All']]
                    value: root.range
                    onPicked: v => root.pickedRange(v)
                }
            }
            P8AiSeg {
                objectName: 'aiMetric'
                visible: root.usage
                options: [['cost', 'Cost'], ['tokens', 'Tokens'], ['limits', 'Limits']]
                value: root.metric
                onPicked: v => root.pickedMetric(v)
            }
            Rectangle {
                objectName: 'aiRefresh'
                visible: root.usage
                implicitWidth: 26
                implicitHeight: 26
                radius: 8
                color: refreshMa.containsMouse && !root.busy ? Theme.v_hover : Qt.alpha(Theme.v_hover, 0)
                Behavior on color { enabled: !Theme.reduce_motion; ColorAnimation { duration: 200; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] } }
                P8Text {
                    id: spinner
                    anchors.centerIn: parent
                    text: '↻'; font.pixelSize: 15
                    muted: !refreshMa.containsMouse
                    opacity: root.busy ? .6 : 1
                    RotationAnimator on rotation { running: root.busy && !Theme.reduce_motion; from: 0; to: 360; duration: 900; loops: Animation.Infinite }
                }
                MouseArea {
                    id: refreshMa
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: !root.busy
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.refresh()
                }
            }
            Rectangle {
                objectName: 'aiPause'
                visible: !root.usage
                implicitWidth: pauseRow.implicitWidth + 18
                implicitHeight: 26
                radius: 8
                color: pauseMa.containsMouse ? Theme.v_hover : Qt.alpha(Theme.v_hover, 0)
                Behavior on color { enabled: !Theme.reduce_motion; ColorAnimation { duration: 200; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] } }
                border.width: 1
                border.color: root.paused ? Qt.alpha(Theme.accent, .5) : Qt.alpha(Theme.text, .09)
                Accessible.role: Accessible.Button
                Accessible.name: root.paused ? 'Resume stream' : 'Pause stream'
                Row {
                    id: pauseRow
                    anchors.centerIn: parent
                    spacing: 6
                    P8Text { text: root.paused ? '\u25b6' : '\u23f8'; font.pixelSize: 10; muted: true; anchors.verticalCenter: parent.verticalCenter }
                    P8Text { objectName: 'aiPauseLabel'; text: root.paused ? 'Resume stream' : 'Pause stream'; font.pixelSize: 11; muted: true; anchors.verticalCenter: parent.verticalCenter }
                }
                MouseArea {
                    id: pauseMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.togglePause()
                }
            }
        }
    }
}
