pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AiUsageModel.js" as U
import "P8LiveFormat.js" as F

// Breakdown card: Model | Day | Projects | Sessions | Activity.
// Uses stable-keyed positioned rows inside plain Item containers so re-sorting glides rows with a
// staggered cascade, climber z-lift, fleeting rank-delta badges, active-column spotlight and bar morph.
P8AiCard {
    id: root
    property var model: null
    property string metric: "cost"
    property string tab: "model"
    property string sortKey: ""
    property bool descending: true
    property bool showAll: false
    property string expandedKey: ""

    // Set false during initial mount and tab switches so delegates appear directly without flying in from y=0.
    property bool ready: false
    property bool snapDrawer: false

    readonly property real speedScale: Math.max(.5, Math.min(2, Theme.animation_speed / 100))
    readonly property int maxSessions: 50
    readonly property int collapsedRows: 8
    readonly property int aggRowH: 38
    readonly property int sessionRowH: 44
    readonly property bool wide: width >= 640
    readonly property bool narrow: width < 560
    readonly property real wCost: 68
    readonly property real wShare: 52
    readonly property real wTok: 60
    readonly property real wSess: 66
    readonly property string grainWord: root.model ? ({ hour: 'Hour', week: 'Week', month: 'Month' })[root.model.grain] ?? 'Day' : 'Day'
    readonly property string activeAggCol: root.sortKey !== '' ? root.sortKey : root.metric
    readonly property string filterSignature: root.model
        ? [root.model.filter?.env ?? '', root.model.filter?.provider ?? '', root.model.filter?.range ?? root.model.range ?? '', root.model.filter?.metric ?? root.metric].join('|')
        : ''

    function arr(v) { return Array.isArray(v) ? v : (v && typeof v === 'object' && typeof v.length === 'number') ? Array.prototype.slice.call(v) : [] }
    function num(v) { return typeof v === 'number' && isFinite(v) ? v : 0 }
    function colorOf(key) { return U.providerColor(key, Theme.is_light) ?? Qt.alpha(Theme.text, .5) }
    function pctText(v) { return v > 0 ? (v >= 0.001 ? (v * 100).toFixed(1) : '<0.1') + '%' : '—' }

    // Assign stable string keys before sorting; disambiguate only if a minimal test fixture contains duplicate keys.
    function assignStableKeys(items, keyFn) {
        const seen = ({})
        return items.map(item => {
            const base = String(keyFn(item))
            const count = (seen[base] || 0) + 1
            seen[base] = count
            return count === 1 ? base : (base + '#' + count)
        })
    }

    function order(list) {
        const key = sortKey, direction = descending ? -1 : 1
        if (!key) return list
        return list.slice().sort((a, b) => {
            const x = (a.raw ?? a)[key], y = (b.raw ?? b)[key]
            if (!F.isNum(x)) return F.isNum(y) ? 1 : 0
            if (!F.isNum(y)) return -1
            return direction * (x - y)
        })
    }

    function row(key, name, provider, color, a, share, sessions, pct) {
        const tokens = F.tok(a.tokens), cost = U.costText(a)
        return { key, raw: a, name, provider, color, value: U.valueText(a, metric), share, pct, sessions, tokens, cost, secondary: metric === "tokens" ? cost : tokens }
    }

    readonly property var allRows: {
        const m = root.model
        if (!m) return []
        const sk = root.activeAggCol
        if (tab === "model") {
            const list = arr(m.models)
            const keys = assignStableKeys(list, x => (x.provider || '') + '|' + (x.model || 'unknown'))
            const tot = list.reduce((acc, x) => acc + num((x.a || {})[sk]), 0)
            return order(list.map((x, i) => {
                const a = x.a || ({})
                const val = num(a[sk])
                const s = (sk === 'cost' || sk === 'tokens') && x.shareCost !== undefined
                    ? U.share(x, sk)
                    : (tot > 0 ? val / tot : 0)
                return row(keys[i], x.model || 'unknown', x.provider, colorOf(x.provider), a, s, a.sessions, s)
            }))
        }
        if (tab === "day") {
            const list = arr(m.buckets).filter(b => b.total && b.total.sessions > 0).reverse()
            const keys = assignStableKeys(list, b => b.key || (b.date ? b.date : (b.ts ? String(b.ts) : b.label)))
            const dmax = list.reduce((acc, b) => Math.max(acc, num((b.total || {})[sk])), 0)
            const dtot = list.reduce((acc, b) => acc + num((b.total || {})[sk]), 0)
            const tot = (sk === 'cost' || sk === 'tokens') && m.total ? num(m.total[sk]) : dtot
            return order(list.map((b, i) => {
                const a = b.total || ({})
                const v = num(a[sk])
                return row(keys[i], b.label, '', Qt.alpha(Theme.text, .5), a, dmax > 0 ? v / dmax : 0, a.sessions, tot > 0 ? v / tot : 0)
            }))
        }
        if (tab === "projects") {
            const list = arr(m.projects)
            const keys = assignStableKeys(list, p => (p.key !== undefined && p.key !== null && p.key !== '') ? p.key : (p.project || p.label || ''))
            const tot = list.reduce((acc, p) => acc + num((p.a || {})[sk]), 0)
            return order(list.map((p, i) => {
                const a = p.a || ({})
                const label = p.label || (p.project ? p.project : 'No project')
                const val = num(a[sk])
                const s = (sk === 'cost' || sk === 'tokens') && p.shareCost !== undefined
                    ? U.share(p, sk)
                    : (tot > 0 ? val / tot : 0)
                return row(keys[i], label, '', Theme.accent, a, s, a.sessions || 0, s)
            }))
        }
        return []
    }
    readonly property var rows: showAll ? allRows : allRows.slice(0, collapsedRows)

    readonly property var sessionRows: {
        if (tab !== 'sessions' || !model) return []
        const rawList = arr(model.sessions)
        const keys = assignStableKeys(rawList, s => s.key || s.id || (String(s.startedAtS ?? '') + '|' + (s.title || '')))
        return order(rawList.map((s, i) => Object.assign({}, s, { _key: keys[i] })))
    }
    readonly property var visibleSessionRows: sessionRows.slice(0, maxSessions)

    readonly property var aggMaps: {
        const byKey = ({}), rankByKey = ({}), keys = []
        for (let i = 0; i < rows.length; ++i) {
            const r = rows[i]
            byKey[r.key] = r
            rankByKey[r.key] = i
            keys.push(r.key)
        }
        return { byKey, rankByKey, keys }
    }
    readonly property var sessionMaps: {
        const byKey = ({}), rankByKey = ({}), keys = []
        for (let i = 0; i < visibleSessionRows.length; ++i) {
            const s = visibleSessionRows[i]
            byKey[s._key] = s
            rankByKey[s._key] = i
            keys.push(s._key)
        }
        return { byKey, rankByKey, keys }
    }
    readonly property int expandedRank: (tab === 'sessions' && expandedKey !== '') ? (sessionMaps.rankByKey[expandedKey] ?? -1) : -1

    function collapseDrawerImmediate() {
        if (expandedKey === '') return
        snapDrawer = true
        expandedKey = ''
        Qt.callLater(() => { snapDrawer = false })
    }

    function toggleSession(key) {
        if (!key) return
        expandedKey = expandedKey === key ? '' : key
    }

    function syncKeyModels() {
        const isAgg = tab === 'model' || tab === 'day' || tab === 'projects'
        aggKeyModel.sync(isAgg ? aggMaps.keys : [])
        sessionKeyModel.sync(tab === 'sessions' ? sessionMaps.keys : [])
    }

    Component.onCompleted: {
        syncKeyModels()
        root.ready = true
    }
    onTabChanged: {
        ready = false
        showAll = false
        sortKey = ""
        collapseDrawerImmediate()
        syncKeyModels()
        ready = true
    }
    onMetricChanged: collapseDrawerImmediate()
    onSortKeyChanged: collapseDrawerImmediate()
    onDescendingChanged: collapseDrawerImmediate()
    onFilterSignatureChanged: collapseDrawerImmediate()
    onAggMapsChanged: aggKeyModel.sync((tab === 'model' || tab === 'day' || tab === 'projects') ? aggMaps.keys : [])
    onSessionMapsChanged: sessionKeyModel.sync(tab === 'sessions' ? sessionMaps.keys : [])

    KeyedModel { id: aggKeyModel }
    KeyedModel { id: sessionKeyModel }

    component SortHeader: P8AiText {
        required property string field
        required property string label
        required property string scope
        readonly property bool chosen: root.sortKey === field
        objectName: 'sort-' + scope + '-' + field
        text: label + (chosen ? (root.descending ? ' ↓' : ' ↑') : ' ↕')
        font.pixelSize: 11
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

    component RankDeltaBadge: P8AiText {
        required property int delta
        required property real badgeOpacity
        objectName: 'aiRankDelta'
        visible: badgeOpacity > 0 && delta !== 0
        opacity: badgeOpacity
        text: (delta > 0 ? '+' : '') + delta
        color: delta > 0 ? '#34d399' : '#f87171'
        num: true
        font.pixelSize: 10
        font.weight: Font.DemiBold
    }

    bodySpacing: 0

    RowLayout {
        Layout.fillWidth: true
        Layout.bottomMargin: 12
        P8AiText { text: 'Breakdown'; font.pixelSize: 13; font.weight: Font.DemiBold; Layout.fillWidth: true }
        P8AiSeg {
            objectName: 'aiBreakdownTabs'
            options: [
                ['model', 'Model'],
                ['day', root.grainWord === 'Hour' ? 'Day' : root.grainWord],
                ['projects', 'Projects'],
                ['sessions', 'Sessions'],
                ['activity', 'Activity']
            ]
            value: root.tab
            onPicked: v => root.tab = v
        }
    }

    // Aggregate header (Model / Day / Projects)
    RowLayout {
        visible: root.tab === 'model' || root.tab === 'day' || root.tab === 'projects'
        Layout.fillWidth: true
        Layout.bottomMargin: 4
        spacing: 8
        P8AiText { text: '#'; visible: root.tab === 'model' || root.tab === 'projects'; dim: true; font.pixelSize: 11; Layout.preferredWidth: 20 }
        P8AiText {
            text: root.tab === 'model' ? 'Model' : root.tab === 'projects' ? 'Project' : root.grainWord
            dim: true; font.pixelSize: 11; Layout.fillWidth: true
        }
        SortHeader { scope: 'aggregate'; field: root.metric; label: root.metric === 'tokens' ? 'Tokens' : 'Cost'; Layout.preferredWidth: root.wCost }
        P8AiText { text: 'Share'; dim: true; font.pixelSize: 11; Layout.preferredWidth: root.wShare; horizontalAlignment: Text.AlignRight }
        SortHeader { scope: 'aggregate'; field: root.metric === 'tokens' ? 'cost' : 'tokens'; label: root.metric === 'tokens' ? 'Cost' : 'Tokens'; Layout.preferredWidth: root.wTok }
        SortHeader { scope: 'aggregate'; field: 'sessions'; label: 'Sessions'; Layout.preferredWidth: root.wSess; visible: root.wide }
        SortHeader { scope: 'aggregate'; field: 'calls'; label: 'Calls'; Layout.preferredWidth: 48 }
    }

    // Positioned aggregate rows container (Model / Day / Projects)
    Item {
        id: aggContainer
        objectName: 'aiAggRowsContainer'
        visible: root.tab === 'model' || root.tab === 'day' || root.tab === 'projects'
        Layout.fillWidth: true
        implicitHeight: aggKeyModel.count * root.aggRowH
        Layout.preferredHeight: implicitHeight
        clip: true

        Repeater {
            id: aggRepeater
            model: aggKeyModel
            Item {
                id: r
                required property string key
                readonly property string rowKey: key
                readonly property int rank: root.aggMaps.rankByKey[rowKey] ?? -1
                readonly property var modelData: root.aggMaps.byKey[rowKey] ?? ({ name: '', provider: '', color: 'transparent', value: '', share: 0, pct: 0, sessions: 0, tokens: '', cost: '', secondary: '' })
                readonly property bool isPrimarySpotlight: root.activeAggCol === root.metric
                readonly property bool isSecondarySpotlight: root.activeAggCol === (root.metric === 'tokens' ? 'cost' : 'tokens')
                readonly property bool isSessionsSpotlight: root.activeAggCol === 'sessions'
                readonly property bool isCallsSpotlight: root.activeAggCol === 'calls'

                property int prevRank: -1
                property int rankDelta: 0
                property real badgeOpacity: 0
                property bool climbing: false
                property bool _settled: false

                objectName: 'aiAggRow'
                width: aggContainer.width
                height: root.aggRowH
                visible: rank >= 0
                y: Math.max(0, rank) * root.aggRowH
                z: climbing && aggYAnim.running ? 2 : 1

                Behavior on y {
                    enabled: !Theme.reduce_motion && root.ready && r._settled
                    SequentialAnimation {
                        id: aggYAnim
                        PauseAnimation { duration: Math.round(Math.max(0, r.rank) * 24 / root.speedScale) }
                        NumberAnimation {
                            duration: Math.round(440 / root.speedScale)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: [0.16, 1.0, 0.3, 1.0, 1.0, 1.0]
                        }
                    }
                }
                Behavior on badgeOpacity {
                    enabled: !Theme.reduce_motion && r.badgeOpacity === 0
                    NumberAnimation { duration: Math.round(240 / root.speedScale); easing.type: Easing.OutCubic }
                }
                Timer {
                    id: aggBadgeHold
                    interval: Math.round(950 / root.speedScale)
                    repeat: false
                    onTriggered: r.badgeOpacity = 0
                }
                Component.onCompleted: {
                    prevRank = rank
                    _settled = true
                }
                onRankChanged: {
                    if (rank < 0) return
                    if (!_settled || !root.ready || prevRank < 0) {
                        prevRank = rank
                        return
                    }
                    if (rank === prevRank) return
                    const delta = prevRank - rank
                    climbing = !Theme.reduce_motion && delta > 0
                    prevRank = rank
                    if (Theme.reduce_motion) {
                        rankDelta = 0
                        badgeOpacity = 0
                        aggBadgeHold.stop()
                        return
                    }
                    rankDelta = delta
                    badgeOpacity = 1
                    aggBadgeHold.restart()
                }

                Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; height: 1; color: Qt.alpha(Theme.text, .06) }
                RowLayout {
                    anchors.fill: parent
                    spacing: 8
                    P8AiText {
                        text: r.rank >= 0 ? String(r.rank + 1) : ''
                        visible: root.tab === 'model' || root.tab === 'projects'
                        dim: true; num: true; font.pixelSize: 11; Layout.preferredWidth: 20
                    }
                    ColumnLayout {
                        Layout.fillWidth: true; Layout.preferredWidth: 0
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 3
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            RankDeltaBadge { delta: r.rankDelta; badgeOpacity: r.badgeOpacity }
                            P8ProviderIcon { visible: root.tab === 'model'; provider: r.modelData.provider; size: 11 }
                            P8AiText {
                                text: r.modelData.name
                                num: root.tab === 'model'
                                font.pixelSize: 12
                                Layout.fillWidth: true; Layout.preferredWidth: 0
                                elide: Text.ElideRight
                            }
                        }
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 2
                            Rectangle {
                                objectName: 'aiShareBar'
                                height: 2; radius: 1
                                width: Math.max(2, parent.width * Math.max(0, Math.min(1, r.modelData.share)))
                                color: r.modelData.color
                                Behavior on width {
                                    enabled: !Theme.reduce_motion && root.ready && r._settled
                                    NumberAnimation { duration: Math.round(400 / root.speedScale); easing.type: Easing.OutCubic }
                                }
                            }
                        }
                    }
                    P8AiText {
                        text: r.modelData.value
                        dim: !r.isPrimarySpotlight
                        num: true; font.pixelSize: 12
                        font.weight: r.isPrimarySpotlight ? Font.Bold : Font.Normal
                        Layout.preferredWidth: root.wCost; horizontalAlignment: Text.AlignRight
                    }
                    P8AiText {
                        text: root.pctText(r.modelData.pct)
                        dim: true; num: true; font.pixelSize: 11
                        Layout.preferredWidth: root.wShare; horizontalAlignment: Text.AlignRight
                    }
                    P8AiText {
                        text: r.modelData.secondary
                        dim: !r.isSecondarySpotlight
                        num: true; font.pixelSize: r.isSecondarySpotlight ? 12 : 11
                        font.weight: r.isSecondarySpotlight ? Font.Bold : Font.Normal
                        Layout.preferredWidth: root.wTok; horizontalAlignment: Text.AlignRight
                    }
                    P8AiText {
                        text: String(r.modelData.sessions)
                        visible: root.wide
                        dim: !r.isSessionsSpotlight
                        num: true; font.pixelSize: r.isSessionsSpotlight ? 12 : 11
                        font.weight: r.isSessionsSpotlight ? Font.Bold : Font.Normal
                        Layout.preferredWidth: root.wSess; horizontalAlignment: Text.AlignRight
                    }
                    P8AiText {
                        text: String(r.modelData.raw?.calls ?? '—')
                        dim: !r.isCallsSpotlight
                        num: true; font.pixelSize: r.isCallsSpotlight ? 12 : 11
                        font.weight: r.isCallsSpotlight ? Font.Bold : Font.Normal
                        Layout.preferredWidth: 48; horizontalAlignment: Text.AlignRight
                    }
                }
            }
        }
    }

    P8AiText {
        objectName: 'aiShowAll'
        visible: (root.tab === 'model' || root.tab === 'day' || root.tab === 'projects') && root.allRows.length > root.collapsedRows
        Layout.topMargin: 8
        text: root.showAll ? 'Show less' : 'Show all (' + root.allRows.length + ')'
        font.pixelSize: 11; color: Theme.accent
        MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: root.showAll = !root.showAll }
    }
    P8AiText {
        objectName: 'aiProjectsTruncated'
        visible: root.tab === 'projects' && root.model && root.model.projectsTruncated === true
        Layout.topMargin: 6
        dim: true; font.pixelSize: 11
        text: 'Some project rows were omitted due to the payload row cap'
    }
    P8AiText {
        visible: (root.tab === 'model' || root.tab === 'day' || root.tab === 'projects') && root.rows.length === 0
        text: root.tab === 'projects' ? 'No projects in this range' : 'No usage in this range'
        dim: true; font.pixelSize: 11
    }

    // Sessions header
    RowLayout {
        visible: root.tab === 'sessions'
        Layout.fillWidth: true
        Layout.bottomMargin: 4
        spacing: 8
        SortHeader { scope: 'sessions'; field: 'startedAtS'; label: 'Session'; horizontalAlignment: Text.AlignLeft; Layout.fillWidth: true }
        P8AiText { text: 'Model'; dim: true; font.pixelSize: 11; Layout.preferredWidth: root.narrow ? 76 : 124 }
        SortHeader { scope: 'sessions'; field: 'cost'; label: 'Cost'; Layout.preferredWidth: 64 }
        SortHeader { scope: 'sessions'; field: 'tokens'; label: 'Tokens'; Layout.preferredWidth: 58 }
        SortHeader { scope: 'sessions'; field: 'calls'; label: 'Calls'; Layout.preferredWidth: 46 }
        SortHeader { scope: 'sessions'; field: 'durationS'; label: 'Time'; Layout.preferredWidth: 52 }
    }

    // Positioned Sessions rows container (supports inline B2 session detail drawer + A5 reorder)
    Item {
        id: sessionsContainer
        objectName: 'aiSessionRowsContainer'
        visible: root.tab === 'sessions'
        Layout.fillWidth: true
        clip: true
        property var drawerHeights: ({})
        function setDrawerHeight(k, h) {
            if ((drawerHeights[k] || 0) === h) return
            const next = Object.assign({}, drawerHeights)
            if (h <= 0) delete next[k]
            else next[k] = h
            drawerHeights = next
        }
        function offsetBefore(rank) {
            if (rank <= 0) return 0
            let sum = 0
            const keys = root.sessionMaps.keys
            for (let i = 0; i < rank && i < keys.length; ++i)
                sum += drawerHeights[keys[i]] || 0
            return sum
        }
        readonly property real totalDrawerH: {
            let sum = 0
            const vals = drawerHeights
            for (const k in vals) sum += vals[k] || 0
            return sum
        }
        implicitHeight: sessionKeyModel.count * root.sessionRowH + totalDrawerH
        Layout.preferredHeight: implicitHeight

        Repeater {
            id: sessionRepeater
            model: sessionKeyModel
            Item {
                id: s
                required property string key
                readonly property string rowKey: key
                readonly property int rank: root.sessionMaps.rankByKey[rowKey] ?? -1
                readonly property var modelData: root.sessionMaps.byKey[rowKey] ?? ({ title: '', project: '', envLabel: '', provider: '', model: '', cost: null, tokens: 0, calls: 0, durationS: null })
                readonly property bool expanded: root.expandedKey !== '' && root.expandedKey === rowKey
                readonly property string spotKey: (root.sortKey === 'cost' || root.sortKey === 'tokens' || root.sortKey === 'calls' || root.sortKey === 'durationS') ? root.sortKey : 'cost'

                property int prevRank: -1
                property int rankDelta: 0
                property real badgeOpacity: 0
                property bool climbing: false
                property bool _settled: false
                property real rankY: Math.max(0, rank) * root.sessionRowH
                readonly property real drawerOffsetY: sessionsContainer.offsetBefore(rank)

                objectName: 'aiSessionRow'
                width: sessionsContainer.width
                height: root.sessionRowH + drawerBox.height
                visible: rank >= 0
                y: rankY + drawerOffsetY
                z: climbing && sessYAnim.running ? 2 : 1

                Behavior on rankY {
                    enabled: !Theme.reduce_motion && root.ready && s._settled
                    SequentialAnimation {
                        id: sessYAnim
                        PauseAnimation { duration: Math.round(Math.max(0, s.rank) * 24 / root.speedScale) }
                        NumberAnimation {
                            duration: Math.round(440 / root.speedScale)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: [0.16, 1.0, 0.3, 1.0, 1.0, 1.0]
                        }
                    }
                }
                Behavior on badgeOpacity {
                    enabled: !Theme.reduce_motion && s.badgeOpacity === 0
                    NumberAnimation { duration: Math.round(240 / root.speedScale); easing.type: Easing.OutCubic }
                }
                Timer {
                    id: sessBadgeHold
                    interval: Math.round(950 / root.speedScale)
                    repeat: false
                    onTriggered: s.badgeOpacity = 0
                }
                Component.onCompleted: {
                    prevRank = rank
                    _settled = true
                }
                Component.onDestruction: sessionsContainer.setDrawerHeight(s.rowKey, 0)
                onRankChanged: {
                    if (rank < 0) return
                    if (!_settled || !root.ready || prevRank < 0) {
                        prevRank = rank
                        return
                    }
                    if (rank === prevRank) return
                    const delta = prevRank - rank
                    climbing = !Theme.reduce_motion && delta > 0
                    prevRank = rank
                    if (Theme.reduce_motion) {
                        rankDelta = 0
                        badgeOpacity = 0
                        sessBadgeHold.stop()
                        return
                    }
                    rankDelta = delta
                    badgeOpacity = 1
                    sessBadgeHold.restart()
                }

                Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; height: 1; color: Qt.alpha(Theme.text, .06) }

                Item {
                    id: rowBar
                    width: parent.width
                    height: root.sessionRowH
                    activeFocusOnTab: root.tab === 'sessions'
                    Accessible.role: Accessible.Button
                    Accessible.name: (s.modelData.title || '(untitled)') + ', ' + U.sessionCostText(s.modelData)
                    Accessible.onPressAction: root.toggleSession(s.rowKey)
                    Keys.onReturnPressed: root.toggleSession(s.rowKey)
                    Keys.onSpacePressed: root.toggleSession(s.rowKey)

                    Rectangle {
                        anchors.fill: parent
                        anchors.topMargin: 1
                        radius: 6
                        color: s.expanded || rowMouse.containsMouse || rowBar.activeFocus
                            ? Qt.alpha(Theme.text, s.expanded ? .05 : .035)
                            : 'transparent'
                    }

                    RowLayout {
                        anchors.fill: parent
                        spacing: 8
                        ColumnLayout {
                            Layout.fillWidth: true; Layout.preferredWidth: 0
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 1
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 5
                                RankDeltaBadge { delta: s.rankDelta; badgeOpacity: s.badgeOpacity }
                                P8AiText {
                                    text: s.modelData.title || '(untitled)'
                                    Layout.fillWidth: true; Layout.preferredWidth: 0
                                    elide: Text.ElideRight; font.pixelSize: 12
                                    font.weight: s.expanded ? Font.DemiBold : Font.Normal
                                }
                            }
                            P8AiText {
                                text: [s.modelData.project, s.modelData.envLabel, s.modelData.source && s.modelData.source !== s.modelData.provider ? s.modelData.source : ''].filter(x => x).join(' · ')
                                dim: true; font.pixelSize: 11
                                Layout.fillWidth: true; Layout.preferredWidth: 0; elide: Text.ElideRight
                            }
                        }
                        RowLayout {
                            Layout.preferredWidth: root.narrow ? 76 : 124; Layout.maximumWidth: root.narrow ? 76 : 124
                            spacing: 5
                            P8ProviderIcon { provider: s.modelData.provider; size: 11 }
                            P8AiText { text: s.modelData.model; num: true; Layout.fillWidth: true; Layout.preferredWidth: 0; elide: Text.ElideRight; font.pixelSize: 11; dim: true }
                        }
                        P8AiText {
                            text: U.sessionCostText(s.modelData)
                            dim: s.spotKey !== 'cost'
                            num: true; font.pixelSize: s.spotKey === 'cost' ? 12 : 11
                            font.weight: s.spotKey === 'cost' ? Font.Bold : Font.Normal
                            Layout.preferredWidth: 64; horizontalAlignment: Text.AlignRight
                        }
                        P8AiText {
                            text: F.tok(s.modelData.tokens)
                            dim: s.spotKey !== 'tokens'
                            num: true; font.pixelSize: s.spotKey === 'tokens' ? 12 : 11
                            font.weight: s.spotKey === 'tokens' ? Font.Bold : Font.Normal
                            Layout.preferredWidth: 58; horizontalAlignment: Text.AlignRight
                        }
                        P8AiText {
                            text: String(s.modelData.calls)
                            dim: s.spotKey !== 'calls'
                            num: true; font.pixelSize: s.spotKey === 'calls' ? 12 : 11
                            font.weight: s.spotKey === 'calls' ? Font.Bold : Font.Normal
                            Layout.preferredWidth: 46; horizontalAlignment: Text.AlignRight
                        }
                        P8AiText {
                            text: U.durText(s.modelData.durationS)
                            dim: s.spotKey !== 'durationS'
                            num: true; font.pixelSize: s.spotKey === 'durationS' ? 12 : 11
                            font.weight: s.spotKey === 'durationS' ? Font.Bold : Font.Normal
                            Layout.preferredWidth: 52; horizontalAlignment: Text.AlignRight
                        }
                    }

                    MouseArea {
                        id: rowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            rowBar.forceActiveFocus()
                            root.toggleSession(s.rowKey)
                        }
                    }
                }

                Item {
                    id: drawerBox
                    objectName: 'aiSessionDrawerBox'
                    y: root.sessionRowH
                    width: parent.width
                    clip: true
                    height: s.expanded && detailLoader.item ? detailLoader.item.implicitHeight : 0
                    onHeightChanged: sessionsContainer.setDrawerHeight(s.rowKey, height)
                    Behavior on height {
                        enabled: !Theme.reduce_motion && !root.snapDrawer && root.ready && s._settled
                        NumberAnimation { duration: Math.round(240 / root.speedScale); easing.type: Easing.OutCubic }
                    }
                    Loader {
                        id: detailLoader
                        active: s.expanded || drawerBox.height > 0
                        width: drawerBox.width
                        sourceComponent: P8AiSessionDetail {
                            session: s.modelData
                            sessionStats: root.model ? (root.model.sessionStats ?? null) : null
                        }
                    }
                }
            }
        }
    }

    P8AiText {
        visible: root.tab === 'sessions'
        Layout.topMargin: 8
        dim: true; font.pixelSize: 11
        text: !root.model ? '' : root.model.sessions.length === 0 ? 'No sessions in this range'
            : (root.model.sessions.length > root.maxSessions ? 'Showing ' + root.maxSessions + ' of ' + root.model.sessions.length + ' · ' : '')
              + (root.model.sessionsTruncated ? 'older sessions are not listed' : '')
    }

    // Activity: 13-week heatmap (gated so 0 delegates live off the Activity tab)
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
                objectName: 'aiHeatmapRepeater'
                model: root.tab === 'activity' ? grid.days.length : 0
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
