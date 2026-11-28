pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8AiModel.js" as Ai
import "P8LiveFormat.js" as F

ColumnLayout {
    id: root
    required property var projection
    required property string periodLabel
    property var periodLabels: ['Today', '7 days', '30 days']
    property int periodIndex: 0
    required property real now
    signal connectProvider(string provider)
    signal selectPeriod(int index)
    spacing: 10
    function tint(family) { return family === 'claude' ? F.CLAUDE : family === 'codex' ? F.CODEX : Qt.alpha(Theme.text, 0.78); }
    function clockStr(s) {
        const sec = Math.max(0, Math.round(s || 0));
        const m = Math.floor(sec / 60);
        const h = Math.floor(m / 60);
        return h + ':' + String(m % 60).padStart(2, '0');
    }
    component Split: RowLayout {
        id: split
        required property var parts
        property bool vertical: false
        spacing: 2
        Repeater {
            model: ['claude', 'codex', 'other']
            Rectangle {
                required property string modelData
                required property int index
                readonly property real partVal: split.parts[index] ?? 0
                visible: partVal > 0
                radius: 2
                color: root.tint(modelData)
                Layout.fillWidth: true
                Layout.preferredWidth: partVal
                Layout.fillHeight: true
            }
        }
    }
    component Shares: P8LiveCard {
        id: shares
        required property string title
        required property var rows
        property bool project: false
        readonly property real peak: Math.max(.001, ...rows.map(r => r.cost ?? 0))
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        Layout.fillHeight: true
        Layout.minimumHeight: 96
        P8LiveHeader { title: shares.title; kind: shares.project ? 'project' : 'models'; Layout.bottomMargin: 2 }
        P8LiveText { text: 'No recorded activity'; hint: true; visible: shares.rows.length === 0; Layout.topMargin: 8 }
        Repeater {
            model: shares.rows.map(r => r.name)   // keyed by name: equal rows keep their bars
            RowLayout {
                id: shareRow
                required property string modelData
                readonly property var rowData: shares.rows.find(r => r.name === modelData) ?? ({ name: modelData, family: "", cost: null })
                Layout.fillWidth: true
                Layout.preferredHeight: 19
                spacing: 6
                P8LiveText { text: shareRow.rowData.name; elide: Text.ElideRight; Layout.fillWidth: true; Layout.preferredWidth: 1 }
                Rectangle {
                    Layout.preferredWidth: 44
                    Layout.preferredHeight: 4
                    radius: 2
                    color: "transparent"
                    Rectangle {
                        readonly property real targetRatio: Math.max(3 / 44, (shareRow.rowData.cost ?? 0) / shares.peak)
                        property real shownRatio: targetRatio
                        Behavior on shownRatio { enabled: !Theme.reduce_motion; NumberAnimation { duration: Math.round(280 / Math.max(0.5, Math.min(2, Theme.animation_speed / 100))); easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] } }
                        width: Math.max(3, parent.width * shownRatio)
                        height: parent.height
                        radius: 2
                        color: shares.project ? Qt.alpha(Theme.text, 0.85) : root.tint(shareRow.rowData.family)
                    }
                }
                P8LiveText {
                    text: Ai.money(shareRow.rowData.cost)
                    hint: true
                    horizontalAlignment: Text.AlignRight
                    Layout.minimumWidth: 40
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 10
        Repeater {
            model: root.projection.accounts.map(a => a.id)   // keys only: equal lists never rebuild the cards
            P8LiveCard {
                id: provider
                required property string modelData
                readonly property var acct: root.projection.accounts.find(a => a.id === modelData) ?? ({ id: modelData, name: '', family: '', plan: null, windows: [] })
                readonly property color famTint: root.tint(acct.family)
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.fillHeight: true
                Layout.minimumHeight: 96
                P8LiveHeader {
                    Layout.fillWidth: true
                    title: provider.acct.name
                    kind: provider.acct.family
                    tint: provider.famTint
                    P8LiveBadge { text: provider.acct.plan ?? ''; visible: text !== ''; tint: provider.famTint }
                    Rectangle {
                        width: 5; height: 5; radius: 2.5
                        color: provider.famTint
                        visible: root.projection.running.some(r => r.family === provider.acct.family)
                    }
                }
                Repeater {
                    model: provider.acct.windows.map(w => w.label)   // keyed by label: a poll never rebuilds a bar
                    ColumnLayout {
                        id: limit
                        required property string modelData
                        required property int index
                        readonly property var win: provider.acct.windows[index] ?? ({ label: modelData, reset: null, used: null, pace: null })
                        readonly property bool overPace: index > 0 && win.used !== null && win.pace !== null && win.used / 100 > win.pace
                        Layout.fillWidth: true
                        Layout.topMargin: index > 0 ? 4 : 0
                        spacing: 2
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            P8LiveText { text: limit.win.label }
                            P8LiveText { text: '⟳ ' + Ai.resetTime(limit.win.reset, root.now); hint: true }
                            Item { Layout.fillWidth: true }
                            P8Text {
                                text: limit.win.used === null ? '—' : Math.round(limit.win.used)+'%'
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                font.features: ({ "tnum": 1 })
                                color: limit.overPace ? F.AMBER : Theme.text
                            }
                        }
                        P8LiveMeter {
                            Layout.fillWidth: true
                            barHeight: 9
                            value: limit.win.used ?? 0
                            pace: limit.win.pace === null ? -1 : limit.win.pace*100
                            tint: limit.overPace ? F.AMBER : provider.famTint
                            label: provider.acct.name + ' ' + limit.win.label + ' usage'
                        }
                    }
                }
                RowLayout {
                    visible: provider.acct.windows.length === 0
                    Layout.fillWidth: true
                    P8LiveText { text: 'Not connected'; hint: true; Layout.fillWidth: true }
                    P8Button { text: 'Sign in'; onClicked: root.connectProvider(provider.acct.id) }
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 10
        P8LiveCard {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1; Layout.minimumHeight: 96
            P8LiveHeader {
                title: 'Spending'; kind: 'spend'
                Rectangle {
                    implicitWidth: perRow.implicitWidth + 16
                    implicitHeight: 20
                    radius: 10
                    color: perMa.containsMouse ? Theme.v_hover : Theme.v_fill_hi
                    RowLayout {
                        id: perRow
                        anchors.centerIn: parent
                        spacing: 6
                        P8LiveText { text: root.periodLabel; color: Theme.text }
                        P8LiveText { text: '▾'; hint: true }
                    }
                    MouseArea {
                        id: perMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: spendMenu.popup()
                    }
                    Menu {
                        id: spendMenu
                        Repeater {
                            model: root.periodLabels
                            MenuItem {
                                required property string modelData
                                required property int index
                                text: modelData
                                onTriggered: root.selectPeriod(index)
                            }
                        }
                    }
                }
            }
            RowLayout {
                spacing: 6
                P8Text {
                    text: (root.projection.partial && root.projection.cost !== null ? '≥ ' : '') + Ai.money(root.projection.cost)
                    font.pixelSize: 22; font.weight: Font.DemiBold; font.features: ({ "tnum": 1 })
                }
                P8LiveText { text: 'API value'; hint: true; Layout.fillWidth: true }
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 4
                Layout.topMargin: 4
                Layout.bottomMargin: 4
                radius: 2
                color: Qt.rgba(1, 1, 1, 0.08)
                Split { anchors.fill: parent; parts: root.projection.split }
            }
            P8LiveText { Layout.fillWidth: true; elide: Text.ElideRight; hint: true; text: Ai.tokens(root.projection.tokens) + ' tokens' + (root.projection.cache === null ? '' : ' · '+Math.round(root.projection.cache*100)+'% from cache') }
        }
        P8LiveCard {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1; Layout.minimumHeight: 96
            P8LiveHeader {
                Layout.fillWidth: true
                title: 'Now'; kind: 'now'
                P8LiveText { text: '+' + (root.projection.running.length - 2); visible: root.projection.running.length > 2; hint: true }
                Rectangle {
                    width: 5; height: 5; radius: 2.5
                    visible: root.projection.running.length > 0
                    color: root.projection.running.length > 0 ? root.tint(root.projection.running[0].family) : F.CLAUDE
                }
            }
            P8LiveText { text: 'No active sessions'; hint: true; visible: root.projection.running.length === 0; Layout.topMargin: 8 }
            Repeater {
                model: root.projection.running.slice(0,2).map(r => r.project + "|" + r.model)   // keyed: a poll keeps the row
                ColumnLayout {
                    id: run
                    required property string modelData
                    readonly property var rd: root.projection.running.find(r => r.project + "|" + r.model === modelData) ?? ({ family: "", project: "", model: "", start: 0, output: 0, cost: null })
                    required property int index
                    Layout.fillWidth: true
                    Layout.topMargin: index > 0 ? 4 : 0
                    spacing: 1
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        P8LiveGlyph { kind: run.rd.family; tint: root.tint(run.rd.family); implicitWidth: 9; implicitHeight: 9 }
                        P8LiveText { text: run.rd.project; elide: Text.ElideRight; Layout.fillWidth: true; font.weight: Font.DemiBold }
                        P8LiveText { text: root.clockStr(Math.max(0, root.now/1000 - run.rd.start)); color: root.tint(run.rd.family) }
                    }
                    P8LiveText { Layout.fillWidth: true; elide: Text.ElideRight; hint: true; text: run.rd.model + ' · ' + Ai.tokens(run.rd.output) + ' written · ' + Ai.money(run.rd.cost) }
                }
            }
        }
    }
    P8LiveCard {
        id: trend
        Layout.fillWidth: true
        Layout.minimumHeight: 118
        readonly property var bucketsList: root.projection.buckets
        readonly property real peak: Math.max(.001, ...bucketsList.map(b => b.cost ?? 0))
        P8LiveHeader {
            Layout.fillWidth: true
            title: 'Trend'; kind: 'trend'
            P8LiveText { text: root.periodLabel + ' · ' + Ai.money(root.projection.cost); hint: true }
        }
        P8LiveText { text: 'Trend unavailable'; hint: true; visible: trend.bucketsList.length === 0; Layout.topMargin: 8 }
        RowLayout {
            spacing: 4
            visible: trend.bucketsList.length > 0
            Layout.fillWidth: true
            Layout.preferredHeight: 59
            Repeater {
                model: trend.bucketsList.map((b, i) => String(b.key) + '#' + i)
                Item {
                    id: slot
                    required property string modelData
                    required property int index
                    readonly property var bucket: trend.bucketsList[index] ?? ({ key: "", cost: 0, tokens: 0, parts: [0, 0, 0] })
                    readonly property var partsList: bucket.parts ?? [0, 0, 0]
                    readonly property real pOther: Math.max(0, partsList[2] ?? 0)
                    readonly property real pCodex: Math.max(0, partsList[1] ?? 0)
                    readonly property real pClaude: Math.max(0, partsList[0] ?? 0)
                    readonly property real partDenom: Math.max(1.0, pOther + pCodex + pClaude)
                    readonly property int topSegIdx: pOther > 0 ? 0 : (pCodex > 0 ? 1 : (pClaude > 0 ? 2 : -1))
                    Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.fillHeight: true
                    Rectangle {
                        id: barTrack
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: Math.max(2, parent.height * (slot.bucket.cost ?? 0) / trend.peak)
                        topLeftRadius: 3
                        topRightRadius: 3
                        bottomLeftRadius: 0
                        bottomRightRadius: 0
                        color: Theme.is_light ? Qt.alpha(Theme.text, 0.12) : Qt.rgba(1, 1, 1, 0.12)
                        Column {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            spacing: 0
                            Repeater {
                                model: ['other', 'codex', 'claude']
                                Rectangle {
                                    required property string modelData
                                    required property int index
                                    readonly property real segVal: index === 0 ? slot.pOther : (index === 1 ? slot.pCodex : slot.pClaude)
                                    readonly property bool isTop: index === slot.topSegIdx
                                    readonly property real segH: barTrack.height * segVal / slot.partDenom
                                    visible: segVal > 0
                                    width: parent.width
                                    height: segH
                                    color: root.tint(modelData)
                                    topLeftRadius: isTop ? Math.min(3, segH) : 0
                                    topRightRadius: isTop ? Math.min(3, segH) : 0
                                    bottomLeftRadius: 0
                                    bottomRightRadius: 0
                                }
                            }
                        }
                    }
                    Accessible.name: String(slot.bucket.key) + ' · ' + Ai.money(slot.bucket.cost) + ' · ' + Ai.tokens(slot.bucket.tokens) + ' tokens'
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4
            visible: trend.bucketsList.length > 0
            Repeater {
                model: 3
                P8LiveText {
                    required property int index
                    readonly property var labels: root.periodLabel === 'Today' ? ['12 AM', '12 PM', '11 PM']
                        : [0, Math.floor(trend.bucketsList.length / 2), trend.bucketsList.length - 1].map(i => trend.bucketsList[i]?.key ?? '')
                    Layout.fillWidth: true
                    horizontalAlignment: [Text.AlignLeft, Text.AlignHCenter, Text.AlignRight][index]
                    hint: true
                    text: String(labels[index] ?? '')
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 10
        Shares { title: 'Models'; rows: root.projection.models; project: false }
        Shares { title: 'Projects'; rows: root.projection.projects; project: true }
    }
    P8LiveCard {
        Layout.fillWidth: true
        Layout.minimumHeight: 118
        P8LiveHeader { title: 'Activity'; kind: 'activity'
            RowLayout {
                visible: root.projection.streak !== null && root.projection.streak !== undefined
                spacing: 2
                P8LiveGlyph { kind: 'flame'; tint: F.AMBER; implicitWidth: 10; implicitHeight: 10 }
                P8LiveText { text: String(root.projection.streak ?? ''); color: F.AMBER }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 10
            spacing: 14
            GridLayout {
                id: grid
                flow: GridLayout.TopToBottom
                rows: 7
                rowSpacing: 4; columnSpacing: 4
                readonly property var recentDays: root.projection.days.slice(-91)
                readonly property real peak: Math.max(.001, ...root.projection.days.map(b => b.cost ?? 0))
                Repeater {
                    model: grid.recentDays.map((d, i) => String(d.key ?? i) + '#' + i)
                    Rectangle {
                        required property string modelData
                        required property int index
                        readonly property var day: grid.recentDays[index] ?? ({ key: "", cost: 0, sessions: 0 })
                        Layout.preferredWidth: 8; Layout.preferredHeight: 8
                        radius: 2
                        color: day.cost > 0 ? (Theme.is_light ? Theme.accent : "#ffffff") : (Theme.is_light ? Theme.v_fill_hi : Qt.rgba(1, 1, 1, 0.065))
                        opacity: day.cost > 0 ? .15 + .8 * Math.sqrt(day.cost / grid.peak) : 1
                        Accessible.name: String(day.key) + ' · ' + Ai.money(day.cost) + ' · ' + day.sessions + ' sessions'
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                P8Text { text: Ai.money(root.projection.total,0); font.pixelSize: 18; font.weight: Font.DemiBold; font.features: ({ "tnum": 1 }) }
                P8LiveText { text: '13 weeks'; hint: true; Layout.bottomMargin: 6 }
                RowLayout {
                    Layout.fillWidth: true
                    P8LiveText { text: 'Active days'; hint: true; Layout.fillWidth: true }
                    P8LiveText { text: String(root.projection.activeDays ?? '—') }
                }
                RowLayout {
                    Layout.fillWidth: true
                    P8LiveText { text: 'Busiest day'; hint: true; Layout.fillWidth: true }
                    P8LiveText { text: root.projection.busiest }
                }
            }
        }
    }
    P8LiveText { Layout.fillWidth: true; Layout.leftMargin: 4; Layout.rightMargin: 4; wrapMode: Text.Wrap; hint: true; opacity: 0.7; text: 'API-equivalent estimates, not subscription charges. ' + (root.projection.cohort ? 'Session-start cohorts, not per-call calendar spend.' : 'Local accounting unavailable.') }
}
