pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AiUsageModel.js" as U
import "P8LiveFormat.js" as F

// Flat five-column totals, stacked "Tokens by type" bar, and a collapsible secondary summary strip
// (per-session summary, session classifications, and workload metrics).
P8AiCard {
    id: root
    property var model: null
    property bool detailsExpanded: false

    readonly property var t: model ? model.total : null
    readonly property var ss: model && model.sessionStats ? model.sessionStats : null
    readonly property real speedScale: Math.max(.5, Math.min(2, Theme.animation_speed / 100))
    readonly property var parts: t ? [
        { label: 'Input', value: t.input, color: Qt.alpha(Theme.text, .62) },
        { label: 'Cache read', value: t.cacheRead, color: Qt.alpha(Theme.text, .28) },
        { label: 'Cache write', value: t.cacheWrite, color: Qt.alpha(Theme.text, .78) },
        { label: 'Output', value: t.output, color: Theme.text }
    ] : []
    readonly property var cells: t ? [
        { k: 'Processed tokens', v: F.tok(t.tokens), h: '' },
        { k: 'Cached input', v: F.tok(t.cacheRead), h: '' },
        { k: 'Uncached input', v: F.tok(t.uncached), h: '' },
        { k: 'Output', v: F.tok(t.output), h: '' },
        { k: 'Cache savings', v: U.savingsText(t), h: savingsHint }
    ] : []
    readonly property string savingsHint: !t ? '' : t.savings === null ? (t.cachedUnpriced > 0 ? 'n/a · unpriced model' : '') : (t.savingsPartial ? 'partial' : '')

    readonly property bool workKnown: !!(t && t.workKnown)
    readonly property bool workPartial: !!(t && t.workPartial)
    readonly property string workQualifier: workKnown && workPartial ? 'Hermes only' : ''

    function isNum(v) { return typeof v === 'number' && isFinite(v) }
    function smallUsd(v) {
        if (!isNum(v)) return F.DASH
        if (v > 0 && v < 0.001) return '< $0.001'
        if (v > 0 && v < 0.01) return '$' + v.toFixed(3)
        return U.usd(v)
    }
    function countText(v) { return isNum(v) ? String(Math.round(v)) : F.DASH }
    function workVal(field) {
        if (!t || !workKnown) return F.DASH
        if (typeof U.workText === 'function' && U.workText(t, field) === F.DASH) return F.DASH
        return isNum(t[field]) ? F.tok(t[field]) : F.DASH
    }
    function costPerCallText() {
        if (!ss || !isNum(ss.costPerCall)) return F.DASH
        return (ss.costPerCallPartial ? '\u2265 ' : '') + smallUsd(ss.costPerCall)
    }
    function callsPerSessionText() {
        if (!ss || !isNum(ss.callsPerSession)) return F.DASH
        return ss.callsPerSession >= 10 ? ss.callsPerSession.toFixed(0) : ss.callsPerSession.toFixed(1)
    }
    function priciestCostText() {
        if (!ss || !ss.priciest) return F.DASH
        return U.sessionCostText(ss.priciest)
    }
    function priciestTitleText() {
        if (!ss || !ss.priciest) return ''
        return ss.priciest.title || '(untitled)'
    }

    readonly property string previewText: {
        if (!t) return ''
        if (!ss) return 'API calls ' + (isNum(t.calls) ? F.tok(t.calls) : F.DASH)
        const parts = [
            'Avg ' + smallUsd(ss.avgCost),
            'Median ' + smallUsd(ss.medianCost),
            costPerCallText() + '/call',
            (isNum(t.calls) ? F.tok(t.calls) : F.DASH) + ' calls'
        ]
        return parts.join(' · ')
    }

    readonly property var sessionSummaryCells: ss || t ? [
        { id: 'aiTotalsAvg', k: 'Avg session', v: smallUsd(ss?.avgCost), h: '' },
        { id: 'aiTotalsMedian', k: 'Median session', v: smallUsd(ss?.medianCost), h: '' },
        { id: 'aiTotalsCostPerCall', k: 'Cost / API call', v: costPerCallText(), h: '' },
        { id: 'aiTotalsPriciest', k: 'Priciest session', v: priciestCostText(), h: priciestTitleText() }
    ] : []

    readonly property var classItems: ss || t ? [
        { id: 'aiTotalsPriced', k: 'Priced', v: countText(ss?.priced), h: '' },
        { id: 'aiTotalsIncluded', k: 'Included', v: countText(ss?.included), h: '' },
        { id: 'aiTotalsUnpriced', k: 'Unpriced', v: countText(ss?.unpriced), h: '' },
        { id: 'aiTotalsEmpty', k: 'Empty (all time)', v: countText(ss?.empty), h: '' },
        { id: 'aiTotalsSubagents', k: 'Sub-agents', v: workVal('subagents'), h: workQualifier }
    ] : []

    readonly property var workloadCells: ss || t ? [
        { id: 'aiTotalsApiCalls', k: 'API calls', v: t && isNum(t.calls) ? F.tok(t.calls) : F.DASH, h: '' },
        { id: 'aiTotalsCallsPerSession', k: 'Calls / session', v: callsPerSessionText(), h: '' },
        { id: 'aiTotalsReasoning', k: 'Reasoning', v: t && isNum(t.reasoning) ? F.tok(t.reasoning) : F.DASH, h: '' },
        { id: 'aiTotalsAvgDuration', k: 'Avg length', v: U.durText(ss?.avgDurationS), h: '' },
        { id: 'aiTotalsTotalActive', k: 'Active time', v: U.durText(ss?.totalActiveS), h: '' },
        { id: 'aiTotalsTools', k: 'Tool calls', v: workVal('tools'), h: workQualifier },
        { id: 'aiTotalsMessages', k: 'Messages', v: workVal('messages'), h: workQualifier }
    ] : []

    bodySpacing: 12
    P8AiText { text: 'Totals'; font.pixelSize: 13; font.weight: Font.DemiBold }
    GridLayout {
        Layout.fillWidth: true
        columns: root.width < 560 ? 3 : 5
        columnSpacing: 8; rowSpacing: 10
        Repeater {
            model: root.t ? 5 : 0
            ColumnLayout {
                id: cell
                required property int index
                readonly property var modelData: root.cells[index] ?? ({ k: '', v: '', h: '' })
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                spacing: 2
                P8AiText { text: cell.modelData.k; dim: true; font.pixelSize: 11; Layout.fillWidth: true; Layout.preferredWidth: 0; elide: Text.ElideRight }
                P8AiText { objectName: 'aiTotal' + cell.index; text: cell.modelData.v; num: true; font.pixelSize: 13; font.weight: Font.DemiBold }
                P8AiText { visible: cell.modelData.h !== ''; text: cell.modelData.h; dim: true; font.pixelSize: 10 }
            }
        }
    }
    Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha(Theme.text, .07) }
    RowLayout {
        Layout.fillWidth: true
        P8AiText { text: 'Tokens by type'; font.pixelSize: 13; font.weight: Font.DemiBold; Layout.fillWidth: true }
        P8AiText {
            objectName: 'aiCacheHit'
            visible: root.t && root.t.cacheHit !== null
            text: root.t ? U.hitText(root.t) + ' cache hit' : ''
            dim: true; num: true; font.pixelSize: 11
        }
    }
    Rectangle {
        Layout.fillWidth: true; height: 6; radius: 3; color: Qt.alpha(Theme.text, .06); clip: true
        Row {
            anchors.fill: parent
            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    readonly property var modelData: root.parts[index] ?? ({ value: 0, color: 'transparent', label: '' })
                    width: root.t && root.t.tokens > 0 ? parent.width * modelData.value / root.t.tokens : 0
                    height: parent.height
                    color: modelData.color
                }
            }
        }
    }
    Flow {
        Layout.fillWidth: true
        spacing: 14
        Repeater {
            model: 4
            Row {
                id: leg
                required property int index
                readonly property var modelData: root.parts[index] ?? ({ value: 0, color: 'transparent', label: '' })
                spacing: 5
                Rectangle { width: 7; height: 7; radius: 2; color: leg.modelData.color; anchors.verticalCenter: parent.verticalCenter }
                P8AiText { text: leg.modelData.label; dim: true; font.pixelSize: 11 }
                P8AiText { text: F.tok(leg.modelData.value); num: true; font.pixelSize: 11 }
            }
        }
    }

    // Secondary compact summary strip (collapsed by default with a quiet "More" disclosure)
    Rectangle { visible: !!root.t; Layout.fillWidth: true; height: 1; color: Qt.alpha(Theme.text, .07) }
    Item {
        id: toggleRow
        objectName: 'aiTotalsMoreToggle'
        visible: !!root.t
        Layout.fillWidth: true
        implicitHeight: 22
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: (root.detailsExpanded ? 'Hide' : 'Show') + ' session summary and workload details'
        Accessible.onPressAction: root.detailsExpanded = !root.detailsExpanded
        Keys.onReturnPressed: root.detailsExpanded = !root.detailsExpanded
        Keys.onSpacePressed: root.detailsExpanded = !root.detailsExpanded

        RowLayout {
            anchors.fill: parent
            spacing: 8
            P8AiText {
                objectName: 'aiTotalsSummaryPreview'
                text: root.previewText
                dim: true; num: true; font.pixelSize: 11
                Layout.fillWidth: true; Layout.preferredWidth: 0
                elide: Text.ElideRight
            }
            P8AiText {
                objectName: 'aiTotalsMoreLabel'
                text: root.detailsExpanded ? 'Less \u25be' : 'More \u25b8'
                font.pixelSize: 11; font.weight: Font.Medium
                color: toggleHit.containsMouse || toggleRow.activeFocus ? Theme.accent : Theme.text_secondary
            }
        }
        MouseArea {
            id: toggleHit
            anchors.fill: parent
            anchors.margins: -4
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.detailsExpanded = !root.detailsExpanded
        }
    }

    Item {
        id: detailsClip
        objectName: 'aiTotalsDetails'
        readonly property real targetHeight: root.detailsExpanded && detailsLoader.item ? detailsLoader.item.implicitHeight : 0
        visible: !!root.t && (root.detailsExpanded || height > 0)
        Layout.fillWidth: true
        Layout.preferredHeight: height
        implicitHeight: height
        height: targetHeight
        clip: true
        Behavior on height {
            enabled: !Theme.reduce_motion
            NumberAnimation { duration: Math.round(220 / root.speedScale); easing.type: Easing.OutCubic }
        }

        Loader {
            id: detailsLoader
            active: !!root.t && (root.detailsExpanded || detailsClip.height > 0)
            width: detailsClip.width
            sourceComponent: ColumnLayout {
                width: detailsClip.width
                spacing: 12

                // Per-session summary
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        P8AiText { text: 'Per session'; font.pixelSize: 11; font.weight: Font.DemiBold; Layout.fillWidth: true }
                        P8AiText {
                            objectName: 'aiTotalsTruncatedNote'
                            visible: !!(root.ss && root.ss.truncated)
                            text: root.ss ? 'latest ' + root.ss.count + ' sessions' : ''
                            dim: true; font.pixelSize: 10
                        }
                    }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: root.width < 560 ? 2 : 4
                        columnSpacing: 12; rowSpacing: 8
                        Repeater {
                            model: root.sessionSummaryCells.length
                            ColumnLayout {
                                id: sCell
                                required property int index
                                readonly property var item: root.sessionSummaryCells[index] ?? ({ id: '', k: '', v: '', h: '' })
                                Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.alignment: Qt.AlignTop
                                spacing: 2
                                P8AiText { text: sCell.item.k; dim: true; font.pixelSize: 11; Layout.fillWidth: true; Layout.preferredWidth: 0; elide: Text.ElideRight }
                                P8AiText { objectName: sCell.item.id; text: sCell.item.v; num: true; font.pixelSize: 12; font.weight: Font.DemiBold }
                                P8AiText { visible: sCell.item.h !== ''; text: sCell.item.h; dim: true; font.pixelSize: 10; Layout.fillWidth: true; Layout.preferredWidth: 0; elide: Text.ElideRight }
                            }
                        }
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 14
                        Repeater {
                            model: root.classItems.length
                            Row {
                                id: cItem
                                required property int index
                                readonly property var item: root.classItems[index] ?? ({ id: '', k: '', v: '', h: '' })
                                spacing: 5
                                P8AiText { text: cItem.item.k; dim: true; font.pixelSize: 11 }
                                P8AiText { objectName: cItem.item.id; text: cItem.item.v; num: true; font.pixelSize: 11; font.weight: Font.DemiBold }
                                P8AiText { visible: cItem.item.h !== ''; text: '(' + cItem.item.h + ')'; dim: true; font.pixelSize: 10 }
                            }
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha(Theme.text, .06) }

                // Workload
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        P8AiText { text: 'Workload'; font.pixelSize: 11; font.weight: Font.DemiBold; Layout.fillWidth: true }
                        P8AiText {
                            objectName: 'aiTotalsHermesOnlyNote'
                            visible: root.workQualifier !== ''
                            text: 'Sub-agents, tools & messages: ' + root.workQualifier
                            dim: true; font.pixelSize: 10
                        }
                    }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: root.width < 560 ? 2 : 4
                        columnSpacing: 12; rowSpacing: 8
                        Repeater {
                            model: root.workloadCells.length
                            ColumnLayout {
                                id: wCell
                                required property int index
                                readonly property var item: root.workloadCells[index] ?? ({ id: '', k: '', v: '', h: '' })
                                Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.alignment: Qt.AlignTop
                                spacing: 2
                                P8AiText { text: wCell.item.k; dim: true; font.pixelSize: 11; Layout.fillWidth: true; Layout.preferredWidth: 0; elide: Text.ElideRight }
                                P8AiText { objectName: wCell.item.id; text: wCell.item.v; num: true; font.pixelSize: 12; font.weight: Font.DemiBold }
                                P8AiText { visible: wCell.item.h !== ''; text: wCell.item.h; dim: true; font.pixelSize: 10 }
                            }
                        }
                    }
                }
            }
        }
    }
}
