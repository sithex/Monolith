pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AiUsageModel.js" as U
import "P8LiveFormat.js" as F

// Breakdown card: Model | Day | Sessions | Activity. Numbers are monospace and right-aligned; model rows carry a
// rank, the provider icon and a thin provider-coloured underline whose length is the share.
P8AiCard {
    id: root
    property var model: null
    property string metric: "cost"
    property string tab: "model"
    onTabChanged: { showAll = false; sortKey = "" }
    property string sortKey: ""
    property bool descending: true
    function order(list) {
        const key = sortKey, direction = descending ? -1 : 1
        if (!key) return list
        return list.slice().sort((a,b) => {
            const x = (a.raw ?? a)[key], y = (b.raw ?? b)[key]
            if (!F.isNum(x)) return F.isNum(y) ? 1 : 0
            if (!F.isNum(y)) return -1
            return direction * (x - y)
        })
    }
    readonly property var sessionRows: tab === 'sessions' && model ? order(model.sessions) : []
    component SortHeader: P8AiText {
        required property string field
        required property string label
        required property string scope
        readonly property bool chosen: root.sortKey === field
        objectName: 'sort-' + scope + '-' + field
        text: label + (chosen ? (root.descending ? ' ↓' : ' ↑') : ' ↕')
        font.pixelSize: 10
        horizontalAlignment: Text.AlignRight
        verticalAlignment: Text.AlignVCenter
        Layout.preferredHeight: 24
        color: chosen || hit.containsMouse || activeFocus ? Theme.accent : Qt.alpha(Theme.text, .7)
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: 'Sort by ' + label + (chosen ? (root.descending ? ', descending' : ', ascending') : '')
        function toggle() {
            root.descending = !chosen || !root.descending
            root.sortKey = field
        }
        Accessible.onPressAction: toggle()
        Keys.onSpacePressed: toggle()
        Keys.onReturnPressed: toggle()
        MouseArea {
            id: hit
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: parent.toggle()
        }
    }
    readonly property int maxSessions: 50
    readonly property int collapsedRows: 8
    // Model and Day lists show the top rows and a "Show all (N)" toggle.
    property bool showAll: false
    readonly property bool wide: width >= 640
    readonly property bool narrow: width < 560
    readonly property real wCost: 68
    readonly property real wShare: 52
    readonly property real wTok: 58
    readonly property real wSess: 62
    function colorOf(key) { return U.providerColor(key, Theme.is_light) ?? Qt.alpha(Theme.text, .5) }
    // Normalised rows for the Model and Day tabs: {name, provider, color, value, share, sessions, tokens, cost, secondary}
    // `secondary` is the other metric: cost when the view shows tokens, tokens when it shows cost.
    function row(name, provider, color, a, share, sessions, pct) {
        const tokens = F.tok(a.tokens), cost = U.costText(a)
        return { raw: a, name, provider, color, value: U.valueText(a, metric), share, pct, sessions, tokens, cost, secondary: metric === "tokens" ? cost : tokens }
    }
    // v is a fraction (0.06 = 6%); anything under 0.1% reads "<0.1%".
    function pctText(v) { return v > 0 ? (v >= 0.001 ? (v * 100).toFixed(1) : '<0.1') + '%' : '—' }
    readonly property var allRows: {
        const m = root.model
        if (!m) return []
        if (tab === "model")
            return order(m.models.map(x => row(x.model || 'unknown', x.provider, colorOf(x.provider), x.a, U.share(x, metric), x.a.sessions, U.share(x, metric))))
        if (tab === "day") {
            const dmax = m.buckets.reduce((a, b) => Math.max(a, metric === "tokens" ? b.total.tokens : (b.total.cost || 0)), 0)
            const tot = metric === "tokens" ? m.total.tokens : (m.total.cost || 0)
            return order(m.buckets.filter(b => b.total.sessions > 0).reverse().map(b => {
                const v = metric === "tokens" ? b.total.tokens : (b.total.cost || 0)
                return row(b.label, '', Qt.alpha(Theme.text, .5), b.total, dmax > 0 ? v / dmax : 0, b.total.sessions, tot > 0 ? v / tot : 0)
            }))
        }
        return []
    }
    readonly property var rows: showAll ? allRows : allRows.slice(0, collapsedRows)
    // Day-tab column title follows the chart grain (All time groups long spans by week or month).
    readonly property string grainWord: root.model ? ({ hour: 'Hour', week: 'Week', month: 'Month' })[root.model.grain] ?? 'Day' : 'Day'
    bodySpacing: 0

    RowLayout {
        Layout.fillWidth: true
        Layout.bottomMargin: 12
        P8AiText { text: 'Breakdown'; font.pixelSize: 12; font.weight: Font.DemiBold; Layout.fillWidth: true }
        P8AiSeg {
            objectName: 'aiBreakdownTabs'
            options: [['model', 'Model'], ['day', root.grainWord === 'Hour' ? 'Day' : root.grainWord], ['sessions', 'Sessions'], ['activity', 'Activity']]
            value: root.tab
            onPicked: v => root.tab = v
        }
    }
    // header
    RowLayout {
        visible: root.tab === 'model' || root.tab === 'day'
        Layout.fillWidth: true
        Layout.bottomMargin: 4
        spacing: 8
        P8AiText { text: '#'; visible: root.tab === 'model'; dim: true; font.pixelSize: 10; Layout.preferredWidth: 14 }
        P8AiText { text: root.tab === 'model' ? 'Model' : root.grainWord; dim: true; font.pixelSize: 10; Layout.fillWidth: true }
        SortHeader { scope: 'aggregate'; field: root.metric; label: root.metric === 'tokens' ? 'Tokens' : 'Cost'; Layout.preferredWidth: root.wCost }
        P8AiText { text: 'Share'; dim: true; font.pixelSize: 10; Layout.preferredWidth: root.wShare; horizontalAlignment: Text.AlignRight }
        SortHeader { scope: 'aggregate'; field: root.metric === 'tokens' ? 'cost' : 'tokens'; label: root.metric === 'tokens' ? 'Cost' : 'Tokens'; Layout.preferredWidth: root.wTok }
        SortHeader { scope: 'aggregate'; field: 'sessions'; label: 'Sessions'; Layout.preferredWidth: root.wSess; visible: root.wide }
        SortHeader { scope: 'aggregate'; field: 'calls'; label: 'Calls'; Layout.preferredWidth: 46 }
    }
    Repeater {
        model: root.tab === 'model' || root.tab === 'day' ? root.rows.length : 0
        Item {
            id: r
            required property int index
            readonly property var modelData: root.rows[index] ?? ({ name: '', provider: '', color: 'transparent', value: '', share: 0, pct: 0, sessions: 0, tokens: '', cost: '', secondary: '' })
            Layout.fillWidth: true
            implicitHeight: 36
            Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; height: 1; color: Qt.alpha(Theme.text, .06) }
            RowLayout {
                anchors.fill: parent
                spacing: 8
                P8AiText { text: String(r.index + 1); visible: root.tab === 'model'; dim: true; num: true; font.pixelSize: 10; Layout.preferredWidth: 14 }
                ColumnLayout {
                    Layout.fillWidth: true; Layout.preferredWidth: 0
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 3
                    RowLayout {
                        spacing: 6
                        P8ProviderIcon { visible: root.tab === 'model'; provider: r.modelData.provider; size: 11 }
                        P8AiText { text: r.modelData.name; num: root.tab === 'model'; font.pixelSize: 11; Layout.fillWidth: true; Layout.preferredWidth: 0; elide: Text.ElideRight }
                    }
                    Rectangle {
                        Layout.preferredWidth: Math.max(2, parent.width * Math.max(0, Math.min(1, r.modelData.share)))
                        Layout.maximumWidth: parent.width
                        Layout.preferredHeight: 2; radius: 1
                        color: r.modelData.color
                    }
                }
                P8AiText { text: r.modelData.value; num: true; font.pixelSize: 11; font.weight: Font.Bold; Layout.preferredWidth: root.wCost; horizontalAlignment: Text.AlignRight }
                P8AiText { text: root.pctText(r.modelData.pct); dim: true; num: true; font.pixelSize: 10; Layout.preferredWidth: root.wShare; horizontalAlignment: Text.AlignRight }
                P8AiText { text: r.modelData.secondary; dim: true; num: true; font.pixelSize: 10; Layout.preferredWidth: root.wTok; horizontalAlignment: Text.AlignRight }
                P8AiText { text: String(r.modelData.sessions); visible: root.wide; dim: true; num: true; font.pixelSize: 10; Layout.preferredWidth: root.wSess; horizontalAlignment: Text.AlignRight }
                P8AiText { text: String(r.modelData.raw?.calls ?? '—'); dim: true; num: true; font.pixelSize: 10; Layout.preferredWidth: 46; horizontalAlignment: Text.AlignRight }
            }
        }
    }
    P8AiText {
        objectName: 'aiShowAll'
        visible: (root.tab === 'model' || root.tab === 'day') && root.allRows.length > root.collapsedRows
        Layout.topMargin: 8
        text: root.showAll ? 'Show less' : 'Show all (' + root.allRows.length + ')'
        font.pixelSize: 11; color: Theme.accent
        MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: root.showAll = !root.showAll }
    }
    P8AiText { visible: (root.tab === 'model' || root.tab === 'day') && root.rows.length === 0; text: 'No usage in this range'; dim: true; font.pixelSize: 11 }

    // Sessions
    RowLayout {
        visible: root.tab === 'sessions'
        Layout.fillWidth: true
        Layout.bottomMargin: 4
        spacing: 8
        SortHeader { scope: 'sessions'; field: 'startedAtS'; label: 'Session'; horizontalAlignment: Text.AlignLeft; Layout.fillWidth: true }
        P8AiText { text: 'Model'; dim: true; font.pixelSize: 10; Layout.preferredWidth: root.narrow ? 76 : 124 }
        SortHeader { scope: 'sessions'; field: 'cost'; label: 'Cost'; Layout.preferredWidth: 62 }
        SortHeader { scope: 'sessions'; field: 'tokens'; label: 'Tokens'; Layout.preferredWidth: 56 }
        SortHeader { scope: 'sessions'; field: 'calls'; label: 'Calls'; Layout.preferredWidth: 44 }
        SortHeader { scope: 'sessions'; field: 'durationS'; label: 'Time'; Layout.preferredWidth: 48 }
    }
    Repeater {
        model: root.tab === 'sessions' && root.model ? Math.min(root.maxSessions, root.model.sessions.length) : 0
        Item {
            id: s
            required property int index
            readonly property var modelData: root.sessionRows[index] ?? ({ title: '', project: '', envLabel: '', provider: '', model: '', cost: null, tokens: 0, calls: 0, durationS: null })
            Layout.fillWidth: true
            implicitHeight: 40
            Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; height: 1; color: Qt.alpha(Theme.text, .06) }
            RowLayout {
                anchors.fill: parent
                spacing: 8
                ColumnLayout {
                    Layout.fillWidth: true; Layout.preferredWidth: 0
                    spacing: 1
                    P8AiText { text: s.modelData.title || '(untitled)'; Layout.fillWidth: true; Layout.preferredWidth: 0; elide: Text.ElideRight; font.pixelSize: 11 }
                    P8AiText { text: [s.modelData.project, s.modelData.envLabel, s.modelData.source && s.modelData.source !== s.modelData.provider ? s.modelData.source : ''].filter(x => x).join(' · '); dim: true; font.pixelSize: 10; Layout.fillWidth: true; Layout.preferredWidth: 0; elide: Text.ElideRight }
                }
                RowLayout {
                    Layout.preferredWidth: root.narrow ? 76 : 124; Layout.maximumWidth: root.narrow ? 76 : 124
                    spacing: 5
                    P8ProviderIcon { provider: s.modelData.provider; size: 10 }
                    P8AiText { text: s.modelData.model; num: true; Layout.fillWidth: true; Layout.preferredWidth: 0; elide: Text.ElideRight; font.pixelSize: 10; dim: true }
                }
                P8AiText { text: U.sessionCostText(s.modelData); num: true; font.pixelSize: 11; font.weight: Font.Bold; Layout.preferredWidth: 62; horizontalAlignment: Text.AlignRight }
                P8AiText { text: F.tok(s.modelData.tokens); dim: true; num: true; font.pixelSize: 10; Layout.preferredWidth: 56; horizontalAlignment: Text.AlignRight }
                P8AiText { text: String(s.modelData.calls); dim: true; num: true; font.pixelSize: 10; Layout.preferredWidth: 44; horizontalAlignment: Text.AlignRight }
                P8AiText { text: U.durText(s.modelData.durationS); dim: true; num: true; font.pixelSize: 10; Layout.preferredWidth: 48; horizontalAlignment: Text.AlignRight }
            }
        }
    }
    P8AiText {
        visible: root.tab === 'sessions'
        Layout.topMargin: 8
        dim: true; font.pixelSize: 10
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
            P8AiText {
                text: root.model ? U.costText({ cost: root.model.heatSummary.cost > 0 ? root.model.heatSummary.cost : null, costPartial: root.model.heatSummary.costPartial, onlyIncluded: false }) : F.DASH
                font.pixelSize: 15; font.weight: Font.Bold; num: true
            }
            P8AiText { text: '13 weeks'; dim: true; font.pixelSize: 11; Layout.bottomMargin: 6 }
            RowLayout {
                Layout.fillWidth: true
                P8AiText { text: 'Active days'; dim: true; font.pixelSize: 11; Layout.fillWidth: true }
                P8AiText { text: root.model ? String(root.model.heatSummary.activeDays) : F.DASH; font.pixelSize: 11 }
            }
            RowLayout {
                Layout.fillWidth: true
                P8AiText { text: 'Busiest day'; dim: true; font.pixelSize: 11; Layout.fillWidth: true }
                P8AiText { text: root.model && root.model.heatSummary.busiest ? root.model.heatSummary.busiest.label : F.DASH; font.pixelSize: 11 }
            }
            RowLayout {
                Layout.fillWidth: true
                P8AiText { text: 'Current streak'; dim: true; font.pixelSize: 11; Layout.fillWidth: true }
                P8AiText { text: root.model ? root.model.heatSummary.streak + ' d' : F.DASH; font.pixelSize: 11 }
            }
        }
    }
}
