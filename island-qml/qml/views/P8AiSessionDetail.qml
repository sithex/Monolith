pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AiUsageModel.js" as U
import "P8LiveFormat.js" as F

// Inline expandable detail drawer for a single Sessions row in Breakdown.
Item {
    id: root
    property var session: null
    property var sessionStats: null
    property bool copied: false
    property bool copyError: false

    readonly property var s: session ?? ({})
    readonly property string sessionId: typeof s.id === "string" ? s.id : ""
    readonly property bool hasId: sessionId !== ""
    readonly property real inputTok: isNum(s.input) ? s.input : 0
    readonly property real cacheReadTok: isNum(s.cacheRead) ? s.cacheRead : 0
    readonly property real cacheWriteTok: isNum(s.cacheWrite) ? s.cacheWrite : 0
    readonly property real outputTok: isNum(s.output) ? s.output : 0
    readonly property real mixTotal: inputTok + cacheReadTok + cacheWriteTok + outputTok
    readonly property var parts: [
        { label: "Input", value: inputTok, color: Qt.alpha(Theme.text, .62) },
        { label: "Cache read", value: cacheReadTok, color: Qt.alpha(Theme.text, .28) },
        { label: "Cache write", value: cacheWriteTok, color: Qt.alpha(Theme.text, .78) },
        { label: "Output", value: outputTok, color: Theme.text }
    ]
    readonly property var modelsList: {
        const list = s.models
        if (Array.isArray(list) && list.length > 0) return list
        if (list && typeof list.length === "number" && list.length > 0) return Array.prototype.slice.call(list)
        if (s.model) return [{ model: s.model, provider: s.provider || "other", calls: s.calls, tokens: s.tokens, costUsd: nn(s.cost) }]
        return []
    }
    readonly property string medianRatio: {
        if (!session) return ""
        if (typeof U.medianRatioText === "function") return U.medianRatioText(session, sessionStats)
        const c = nn(session.cost), m = nn(sessionStats?.medianCost)
        if (c === null || m === null || m <= 0) return ""
        return (c / m).toFixed(1) + "\u00d7 median"
    }
    readonly property bool hasWorkCounts: isNum(s.messages) || isNum(s.tools)

    function nn(v) { return typeof v === "number" && isFinite(v) ? v : null }
    function isNum(v) { return typeof v === "number" && isFinite(v) }
    function smallUsd(v) {
        if (!isNum(v)) return F.DASH
        if (v > 0 && v < 0.001) return "< $0.001"
        if (v > 0 && v < 0.01) return "$" + v.toFixed(3)
        return U.usd(v)
    }
    function costPerCallText() {
        const cpc = nn(s.costPerCall)
        if (cpc === null) return F.DASH
        return (s.costPartial === true ? "\u2265 " : "") + smallUsd(cpc)
    }
    function savingsText() {
        const sv = nn(s.cacheSavings)
        if (sv === null) return F.DASH
        return sv > 0 && sv < 0.01 ? "< $0.01" : U.usd(sv)
    }
    function cacheHitText() {
        const h = nn(s.cacheHit)
        if (h !== null) return U.hitText({ cacheHit: h })
        const prompt = inputTok + cacheReadTok + cacheWriteTok
        return prompt > 0 && s.cacheHit === undefined ? U.hitText({ cacheHit: cacheReadTok / prompt }) : F.DASH
    }
    function startTimeText() {
        const sec = nn(s.startedAtS)
        if (sec === null || sec <= 0) return F.DASH
        const d = new Date(sec * 1000)
        return U.MONTHS[d.getMonth()] + " " + d.getDate() + ", " + U.pad2(d.getHours()) + ":" + U.pad2(d.getMinutes())
    }
    function modelCostText(m) {
        const c = nn(m?.costUsd)
        if (c === null) return s.included === true ? "included" : F.DASH
        return c > 0 && c < 0.01 ? "< $0.01" : U.usd(c)
    }
    function copySessionId() {
        if (!hasId) return
        copied = false
        copyError = false
        bridge.call("terminal_copy", { text: sessionId }).then(() => {
            root.copied = true
            copyResetTimer.restart()
        }, () => {
            root.copyError = true
            copyResetTimer.restart()
        })
    }

    onSessionIdChanged: {
        copied = false
        copyError = false
        copyResetTimer.stop()
    }

    implicitHeight: card.implicitHeight + 8

    P8LiveCall { id: bridge }
    Timer {
        id: copyResetTimer
        interval: 1800
        repeat: false
        onTriggered: {
            root.copied = false
            root.copyError = false
        }
    }

    component Pill: Rectangle {
        property alias text: pillLabel.text
        property color tint: "transparent"
        property bool accent: false
        implicitWidth: pillLabel.implicitWidth + 12
        implicitHeight: 20
        radius: 5
        color: accent ? Qt.alpha(Theme.accent, Theme.is_light ? .12 : .16)
                      : (tint !== Qt.rgba(0, 0, 0, 0) ? tint : Qt.alpha(Theme.text, Theme.is_light ? .06 : .07))
        P8AiText {
            id: pillLabel
            anchors.centerIn: parent
            font.pixelSize: 11
            font.weight: parent.accent ? Font.DemiBold : Font.Normal
            color: parent.accent ? Theme.accent : Theme.text_secondary
        }
    }

    component MetricCell: ColumnLayout {
        required property string label
        required property string value
        property string badge: ""
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        spacing: 2
        P8AiText { text: parent.label; dim: true; font.pixelSize: 11; Layout.fillWidth: true; elide: Text.ElideRight }
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            P8AiText { text: parent.parent.value; num: true; font.pixelSize: 12; font.weight: Font.DemiBold }
            Rectangle {
                visible: parent.parent.badge !== ""
                implicitWidth: badgeText.implicitWidth + 10
                implicitHeight: 18
                radius: 4
                color: Qt.alpha(Theme.accent, Theme.is_light ? .12 : .16)
                P8AiText {
                    id: badgeText
                    objectName: "aiDetailMedianRatio"
                    anchors.centerIn: parent
                    text: parent.parent.parent.badge
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    num: true
                    color: Theme.accent
                }
            }
        }
    }

    Rectangle {
        id: card
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: 2
        implicitHeight: inner.implicitHeight + 20
        radius: 8
        color: Theme.is_light ? Qt.alpha(Theme.text, .028) : Qt.alpha(Theme.text, .032)
        border.width: 1
        border.color: Theme.is_light ? Qt.alpha(Theme.text, .09) : Qt.alpha(Theme.text, .08)

        ColumnLayout {
            id: inner
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            anchors.topMargin: 10
            spacing: 10

            // Header: full title + project / env / source / sub-agent / start time / duration
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                P8AiText {
                    objectName: "aiDetailTitle"
                    text: root.s.title || "(untitled)"
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Pill { text: root.s.project || "No project" }
                    Pill {
                        readonly property string envText: root.s.envLabel || (root.s.env ? U.envLabel(root.s.env) : "")
                        visible: envText !== ""
                        text: envText
                    }
                    Pill {
                        readonly property string envText: root.s.envLabel || (root.s.env ? U.envLabel(root.s.env) : "")
                        readonly property string srcText: root.s.source || ""
                        visible: srcText !== "" && srcText.toLowerCase() !== envText.toLowerCase()
                        text: srcText
                    }
                    Pill { visible: root.s.subagent === true; text: "Sub-agent"; accent: true }
                    P8AiText {
                        text: root.startTimeText() + " · " + U.durText(root.nn(root.s.durationS))
                        dim: true; num: true; font.pixelSize: 11
                        height: 20
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }

            // Primary stats: cost + median ratio, cost/call, cache savings, cache hit, reasoning (+ messages/tools when known)
            GridLayout {
                Layout.fillWidth: true
                columns: root.width < 520 ? 2 : 4
                columnSpacing: 12
                rowSpacing: 8
                MetricCell {
                    objectName: "aiDetailCost"
                    label: "Cost"
                    value: root.session ? U.sessionCostText(root.s) : F.DASH
                    badge: root.medianRatio
                }
                MetricCell {
                    objectName: "aiDetailCostPerCall"
                    label: "Cost / call"
                    value: root.costPerCallText()
                }
                MetricCell {
                    objectName: "aiDetailSavings"
                    label: "Cache savings"
                    value: root.savingsText()
                }
                MetricCell {
                    objectName: "aiDetailCacheHit"
                    label: "Cache hit"
                    value: root.cacheHitText()
                }
                MetricCell {
                    objectName: "aiDetailReasoning"
                    label: "Reasoning"
                    // Claude Code logs no separate reasoning count (thinking is inside output): 0 there means unknown.
                    value: !root.isNum(root.s.reasoning) || (root.s.reasoning === 0 && root.s.source === "claude-code") ? F.DASH : F.tok(root.s.reasoning)
                }
                MetricCell {
                    visible: root.hasWorkCounts
                    objectName: "aiDetailMessages"
                    label: "Messages"
                    value: root.isNum(root.s.messages) ? F.tok(root.s.messages) : F.DASH
                }
                MetricCell {
                    visible: root.hasWorkCounts
                    objectName: "aiDetailTools"
                    label: "Tool calls"
                    value: root.isNum(root.s.tools) ? F.tok(root.s.tools) : F.DASH
                }
            }

            // 4-part token mix bar + legend
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                RowLayout {
                    Layout.fillWidth: true
                    P8AiText { text: "Token mix"; dim: true; font.pixelSize: 11; Layout.fillWidth: true }
                    P8AiText { text: F.tok(root.mixTotal) + " tokens"; dim: true; num: true; font.pixelSize: 11 }
                }
                Rectangle {
                    objectName: "aiDetailMixBar"
                    Layout.fillWidth: true
                    height: 6
                    radius: 3
                    color: Qt.alpha(Theme.text, .06)
                    clip: true
                    Row {
                        anchors.fill: parent
                        Repeater {
                            model: 4
                            Rectangle {
                                required property int index
                                readonly property var part: root.parts[index] ?? ({ value: 0, color: "transparent" })
                                objectName: "aiDetailMixPart" + index
                                width: root.mixTotal > 0 ? parent.width * part.value / root.mixTotal : 0
                                height: parent.height
                                color: part.color
                            }
                        }
                    }
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 12
                    Repeater {
                        model: 4
                        Row {
                            id: leg
                            required property int index
                            readonly property var part: root.parts[index] ?? ({ value: 0, color: "transparent", label: "" })
                            spacing: 5
                            Rectangle { width: 7; height: 7; radius: 2; color: leg.part.color; anchors.verticalCenter: parent.verticalCenter }
                            P8AiText { text: leg.part.label; dim: true; font.pixelSize: 11 }
                            P8AiText { text: F.tok(leg.part.value); num: true; font.pixelSize: 11 }
                        }
                    }
                }
            }

            // Models used
            ColumnLayout {
                visible: root.modelsList.length > 0
                Layout.fillWidth: true
                spacing: 4
                P8AiText { text: "Models used"; dim: true; font.pixelSize: 11 }
                Repeater {
                    model: root.modelsList.length
                    RowLayout {
                        id: mRow
                        required property int index
                        readonly property var m: root.modelsList[index] ?? ({})
                        Layout.fillWidth: true
                        spacing: 8
                        P8ProviderIcon { provider: mRow.m.provider || root.s.provider || "other"; size: 11 }
                        P8AiText {
                            text: mRow.m.model || "unknown"
                            num: true; font.pixelSize: 11
                            Layout.fillWidth: true; Layout.preferredWidth: 0
                            elide: Text.ElideRight
                        }
                        P8AiText {
                            text: (root.isNum(mRow.m.calls) ? mRow.m.calls + " calls" : F.DASH)
                            dim: true; num: true; font.pixelSize: 11
                        }
                        P8AiText {
                            text: root.isNum(mRow.m.tokens) ? F.tok(mRow.m.tokens) : F.DASH
                            dim: true; num: true; font.pixelSize: 11
                            Layout.preferredWidth: 52; horizontalAlignment: Text.AlignRight
                        }
                        P8AiText {
                            text: root.modelCostText(mRow.m)
                            num: true; font.pixelSize: 11; font.weight: Font.DemiBold
                            Layout.preferredWidth: 60; horizontalAlignment: Text.AlignRight
                        }
                    }
                }
            }

            // Copy session ID action (hidden when id is null/empty)
            RowLayout {
                objectName: "aiDetailCopyRow"
                visible: root.hasId
                Layout.fillWidth: true
                spacing: 8
                P8AiText {
                    text: root.sessionId
                    dim: true; num: true; font.pixelSize: 11
                    Layout.fillWidth: true; Layout.preferredWidth: 0
                    elide: Text.ElideMiddle
                }
                P8Button {
                    objectName: "aiCopySessionId"
                    text: root.copied ? "Copied" : (root.copyError ? "Copy failed" : "Copy session ID")
                    font.pixelSize: 11
                    onClicked: root.copySessionId()
                }
            }
        }
    }
}
