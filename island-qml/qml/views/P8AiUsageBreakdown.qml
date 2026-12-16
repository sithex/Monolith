pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AiUsageModel.js" as U
import "P8LiveFormat.js" as F

// Breakdown card: Model | Day | Sessions | Activity.
P8Card {
    id: root
    property var model: null
    property string metric: "cost"
    property string tab: "model"
    onTabChanged: showAll = false
    readonly property int maxSessions: 50
    readonly property int collapsedRows: 8
    // Model and Day lists show the top rows and a "Show all (N)" toggle.
    property bool showAll: false
    function colorOf(key) { return U.providerColor(key) || Qt.alpha(Theme.text, .6) }
    // Normalised rows for the Model and Day tabs: {name, color, value, share, sessions, tokens, cost, secondary}
    // `secondary` is the other metric: cost when the view shows tokens, tokens when it shows cost.
    function row(name, color, a, share, sessions) {
        const tokens = F.tok(a.tokens), cost = U.costText(a)
        return { name, color, value: U.valueText(a, metric), share, sessions, tokens, cost, secondary: metric === "tokens" ? cost : tokens }
    }
    readonly property var allRows: {
        const m = root.model
        if (!m) return []
        const peak = metric === "tokens" ? m.total.tokens : (m.total.cost || 0)
        if (tab === "model")
            return m.models.slice(0, 40).map(x => row(x.model || 'unknown', colorOf(x.provider), x.a, U.share(x, metric), x.a.sessions))
        if (tab === "day") {
            const dmax = m.buckets.reduce((a, b) => Math.max(a, metric === "tokens" ? b.total.tokens : (b.total.cost || 0)), 0)
            return m.buckets.filter(b => b.total.sessions > 0).reverse().map(b => row(b.label, Qt.alpha(Theme.text, .6), b.total,
                dmax > 0 ? (metric === "tokens" ? b.total.tokens : (b.total.cost || 0)) / dmax : 0, b.total.sessions))
        }
        return []
    }
    readonly property var rows: showAll ? allRows : allRows.slice(0, collapsedRows)
    RowLayout {
        Layout.fillWidth: true
        P8Text { text: 'Breakdown'; font.weight: Font.DemiBold; Layout.fillWidth: true }
        Segmented {
            objectName: 'aiBreakdownTabs'
            options: [['model', 'Model'], ['day', 'Day'], ['sessions', 'Sessions'], ['activity', 'Activity']]
            value: root.tab
            onPicked: v => root.tab = v
        }
    }
    // header
    RowLayout {
        visible: root.tab === 'model' || root.tab === 'day'
        Layout.fillWidth: true
        spacing: 8
        P8Text { text: root.tab === 'model' ? 'Model' : (root.model && root.model.hourly ? 'Hour' : 'Day'); muted: true; font.pixelSize: 11; Layout.fillWidth: true }
        P8Text { text: root.metric === 'tokens' ? 'Tokens' : 'Cost'; muted: true; font.pixelSize: 11; Layout.preferredWidth: 80; horizontalAlignment: Text.AlignRight }
        P8Text { text: 'Share'; muted: true; font.pixelSize: 11; Layout.preferredWidth: 90 }
        P8Text { text: root.metric === 'tokens' ? 'Cost' : 'Tokens'; muted: true; font.pixelSize: 11; Layout.preferredWidth: 60; horizontalAlignment: Text.AlignRight }
        P8Text { text: 'Sessions'; muted: true; font.pixelSize: 11; Layout.preferredWidth: 56; horizontalAlignment: Text.AlignRight }
    }
    Repeater {
        model: root.tab === 'model' || root.tab === 'day' ? root.rows.length : 0
        RowLayout {
            id: r
            required property int index
            readonly property var modelData: root.rows[index] ?? ({ name: '', color: 'transparent', value: '', share: 0, sessions: 0, tokens: '', cost: '', secondary: '' })
            Layout.fillWidth: true
            spacing: 8
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Rectangle { width: 8; height: 8; radius: 4; color: r.modelData.color; visible: root.tab === 'model' }
                P8Text { text: r.modelData.name; Layout.fillWidth: true; Layout.preferredWidth: 0; elide: Text.ElideRight; font.pixelSize: 12 }
            }
            P8Text { text: r.modelData.value; font.pixelSize: 12; Layout.preferredWidth: 80; horizontalAlignment: Text.AlignRight }
            Rectangle {
                Layout.preferredWidth: 90; height: 4; radius: 2; color: Theme.v_track
                Rectangle { width: parent.width * Math.max(0, Math.min(1, r.modelData.share)); height: parent.height; radius: 2; color: r.modelData.color }
            }
            P8Text { text: r.modelData.secondary; muted: true; font.pixelSize: 12; Layout.preferredWidth: 60; horizontalAlignment: Text.AlignRight }
            P8Text { text: String(r.modelData.sessions); muted: true; font.pixelSize: 12; Layout.preferredWidth: 56; horizontalAlignment: Text.AlignRight }
        }
    }
    P8Text {
        objectName: 'aiShowAll'
        visible: (root.tab === 'model' || root.tab === 'day') && root.allRows.length > root.collapsedRows
        text: root.showAll ? 'Show less' : 'Show all (' + root.allRows.length + ')'
        font.pixelSize: 12; color: Theme.accent
        MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: root.showAll = !root.showAll }
    }
    P8Text { visible: (root.tab === 'model' || root.tab === 'day') && root.rows.length === 0; text: 'No usage in this range'; muted: true }

    // Sessions
    RowLayout {
        visible: root.tab === 'sessions'
        Layout.fillWidth: true
        spacing: 8
        P8Text { text: 'Session'; muted: true; font.pixelSize: 11; Layout.fillWidth: true }
        P8Text { text: 'Model'; muted: true; font.pixelSize: 11; Layout.preferredWidth: 120 }
        P8Text { text: 'Cost'; muted: true; font.pixelSize: 11; Layout.preferredWidth: 72; horizontalAlignment: Text.AlignRight }
        P8Text { text: 'Tokens'; muted: true; font.pixelSize: 11; Layout.preferredWidth: 56; horizontalAlignment: Text.AlignRight }
        P8Text { text: 'Calls'; muted: true; font.pixelSize: 11; Layout.preferredWidth: 40; horizontalAlignment: Text.AlignRight }
        P8Text { text: 'Time'; muted: true; font.pixelSize: 11; Layout.preferredWidth: 50; horizontalAlignment: Text.AlignRight }
    }
    Repeater {
        model: root.tab === 'sessions' && root.model ? Math.min(root.maxSessions, root.model.sessions.length) : 0
        RowLayout {
            id: s
            required property int index
            readonly property var modelData: root.model.sessions[index] ?? ({ title: '', project: '', envLabel: '', provider: '', model: '', cost: null, tokens: 0, calls: 0, durationS: null })
            Layout.fillWidth: true
            spacing: 8
            ColumnLayout {
                Layout.fillWidth: true; Layout.preferredWidth: 0
                spacing: 0
                P8Text { text: s.modelData.title || '(untitled)'; Layout.fillWidth: true; Layout.preferredWidth: 0; elide: Text.ElideRight; font.pixelSize: 12 }
                P8Text { text: [s.modelData.project, s.modelData.envLabel].filter(x => x).join(' · '); muted: true; font.pixelSize: 10; Layout.fillWidth: true; Layout.preferredWidth: 0; elide: Text.ElideRight }
            }
            RowLayout {
                Layout.preferredWidth: 120; Layout.minimumWidth: 80; Layout.maximumWidth: 120
                spacing: 5
                Rectangle { width: 7; height: 7; radius: 3.5; color: root.colorOf(s.modelData.provider) }
                P8Text { text: s.modelData.model; Layout.fillWidth: true; Layout.preferredWidth: 0; elide: Text.ElideRight; font.pixelSize: 11; muted: true }
            }
            P8Text { text: U.sessionCostText(s.modelData); font.pixelSize: 12; Layout.preferredWidth: 72; horizontalAlignment: Text.AlignRight }
            P8Text { text: F.tok(s.modelData.tokens); muted: true; font.pixelSize: 12; Layout.preferredWidth: 56; horizontalAlignment: Text.AlignRight }
            P8Text { text: String(s.modelData.calls); muted: true; font.pixelSize: 12; Layout.preferredWidth: 40; horizontalAlignment: Text.AlignRight }
            P8Text { text: U.durText(s.modelData.durationS); muted: true; font.pixelSize: 12; Layout.preferredWidth: 50; horizontalAlignment: Text.AlignRight }
        }
    }
    P8Text {
        visible: root.tab === 'sessions'
        muted: true; font.pixelSize: 11
        text: !root.model ? '' : root.model.sessions.length === 0 ? 'No sessions in this range'
            : (root.model.sessions.length > root.maxSessions ? 'Showing ' + root.maxSessions + ' of ' + root.model.sessions.length + ' · ' : '')
              + (root.model.sessionsTruncated ? 'older sessions are not listed' : '')
    }

    // Activity: 13-week heatmap (same look as the previous Usage page)
    RowLayout {
        visible: root.tab === 'activity'
        Layout.fillWidth: true
        Layout.leftMargin: 4
        spacing: 14
        GridLayout {
            id: grid
            objectName: 'aiHeatmap'
            flow: GridLayout.TopToBottom
            rows: 7
            rowSpacing: 4; columnSpacing: 4
            readonly property var days: root.model ? root.model.heat : []
            readonly property real peak: Math.max(1, root.model ? root.model.heatSummary.maxTokens : 1)
            Repeater {
                model: grid.days.length
                Rectangle {
                    required property int index
                    readonly property var day: grid.days[index]
                    Layout.preferredWidth: 8; Layout.preferredHeight: 8
                    radius: 2
                    color: day.tokens > 0 ? (Theme.is_light ? Theme.accent : "#ffffff") : (Theme.is_light ? Theme.v_fill_hi : Qt.rgba(1, 1, 1, 0.065))
                    opacity: day.tokens > 0 ? .15 + .8 * Math.sqrt(day.tokens / grid.peak) : 1
                    Accessible.name: day.label + ' · ' + F.tok(day.tokens) + ' · ' + day.sessions + ' sessions'
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            P8Text {
                text: root.model ? U.costText({ cost: root.model.heatSummary.cost > 0 ? root.model.heatSummary.cost : null, costPartial: root.model.heatSummary.costPartial, onlyIncluded: false }) : F.DASH
                font.pixelSize: 18; font.weight: Font.DemiBold
            }
            P8Text { text: '13 weeks'; muted: true; font.pixelSize: 11; Layout.bottomMargin: 6 }
            RowLayout {
                Layout.fillWidth: true
                P8Text { text: 'Active days'; muted: true; font.pixelSize: 12; Layout.fillWidth: true }
                P8Text { text: root.model ? String(root.model.heatSummary.activeDays) : F.DASH; font.pixelSize: 12 }
            }
            RowLayout {
                Layout.fillWidth: true
                P8Text { text: 'Busiest day'; muted: true; font.pixelSize: 12; Layout.fillWidth: true }
                P8Text { text: root.model && root.model.heatSummary.busiest ? root.model.heatSummary.busiest.label : F.DASH; font.pixelSize: 12 }
            }
            RowLayout {
                Layout.fillWidth: true
                P8Text { text: 'Current streak'; muted: true; font.pixelSize: 12; Layout.fillWidth: true }
                P8Text { text: root.model ? root.model.heatSummary.streak + ' d' : F.DASH; font.pixelSize: 12 }
            }
        }
    }
}
