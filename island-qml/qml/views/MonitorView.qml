pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8Metrics.js" as Metrics

ColumnLayout {
    id: root
    objectName: "monitorView"
    required property bool active
    property var viewData: null
    readonly property bool hasSample: system.value !== null && cost.value !== null
    readonly property bool samplingRates: system.samples < 2 && system.error === ""
    readonly property bool hasRates: !samplingRates
    property bool processes: false
    spacing: 12

    function takeLanding() {
        const target = viewData ? viewData.takeLanding("monitor") : null;
        if (!target)
            return;
        processes = true;
        processesView.showProcess(target.key, target.name);
    }
    Connections {
        target: root.viewData
        function onLandingChanged() { root.takeLanding(); }
    }
    Component.onCompleted: takeLanding()
    Rectangle {
        Layout.alignment: Qt.AlignLeft
        implicitWidth: tabRow.implicitWidth + 4
        implicitHeight: 30
        radius: 10
        color: Theme.v_fill

        RowLayout {
            id: tabRow
            anchors.fill: parent
            anchors.margins: 2
            spacing: 2

            Repeater {
                model: [{ label: "Overview", isProc: false }, { label: "Processes", isProc: true }]
                Rectangle {
                    id: monTab
                    required property var modelData
                    readonly property bool activeTab: root.processes === modelData.isProc
                    Layout.preferredWidth: tabTxt.implicitWidth + 20
                    Layout.fillHeight: true
                    radius: 8
                    color: activeTab ? Theme.v_fill_hi : (tabMa.containsMouse ? Theme.v_hover : "transparent")
                    P8Text {
                        id: tabTxt
                        anchors.centerIn: parent
                        text: monTab.modelData.label
                        color: monTab.activeTab ? Theme.text : Theme.text_secondary
                    }
                    MouseArea {
                        id: tabMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.processes = monTab.modelData.isProc
                    }
                }
            }
        }
    }

    P8Poll { id: system; command: "system_stats"; active: root.active && !root.processes }
    P8Poll { id: cost; command: "monolith_cost"; active: system.active }

    AppScrollPane {
        id: overview
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: !root.processes
        contentWidth: width
        contentHeight: summary.implicitHeight
        Layout.preferredHeight: summary.implicitHeight
        ColumnLayout {
            id: summary
            width: overview.width - 10
            spacing: 12
            P8Text {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: Theme.text_hint
                text: system.value ? [system.value.hostname, system.value.platform, system.value.cpuCount == null ? "CPU count unavailable" : system.value.cpuCount + " CPUs"].filter(Boolean).join(" · ") : "Reading hardware…"
            }
            P8Text { visible: system.error !== ""; text: system.error; color: Theme.error; Layout.fillWidth: true; wrapMode: Text.Wrap }
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                P8Gauge {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    title: "CPU"
                    loading: root.samplingRates
                    percent: system.value?.cpu ?? null
                    hint: system.value?.uptime == null ? "Uptime unavailable" : "Uptime " + Math.floor(system.value.uptime / 3600) + "h " + Math.floor(system.value.uptime / 60) % 60 + "m"
                }
                P8Gauge {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    title: "Memory"
                    percent: system.value?.memPct ?? null
                    hint: Metrics.bytes(system.value?.memUsed) + " of " + Metrics.bytes(system.value?.memTotal)
                }
            }
            P8Gauge {
                Layout.fillWidth: true
                title: "Disk"
                percent: system.value?.disk?.percent ?? null
                hint: system.value?.disk ? Metrics.bytes(system.value.disk.used) + " used · " + Metrics.bytes(system.value.disk.available) + " available · " + system.value.disk.path : "Disk unavailable"
            }
            P8Card {
                Layout.fillWidth: true
                P8Text { text: "Load · 1 / 5 / 15 min"; font.weight: Font.DemiBold }
                P8Text { text: system.value?.loadAverage?.map(n => n.toFixed(2)).join(" / ") ?? "Unavailable" }
                P8Text { text: "Network · receive / send"; font.weight: Font.DemiBold; Layout.topMargin: 8 }
                P8Text {
                    text: system.value?.network ? "↓ " + Metrics.bytes(system.value.network.rxBytesPerSecond) + "/s · ↑ " + Metrics.bytes(system.value.network.txBytesPerSecond) + "/s" : root.samplingRates ? "Sampling…" : "Unavailable"
                }
                P8Text { text: "All non-loopback interfaces, including virtual adapters."; color: Theme.text_hint; Layout.fillWidth: true; wrapMode: Text.Wrap }
            }
            P8Card {
                Layout.fillWidth: true
                P8Text { text: "Monolith cost"; font.weight: Font.DemiBold }
                P8Text { visible: cost.error !== ""; text: cost.error; color: Theme.error; Layout.fillWidth: true; wrapMode: Text.Wrap }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Repeater {
                        model: [
                            ["Monolith CPU", cost.value ? cost.value.processes + " processes · " + cost.value.threads + " threads" : "Reading…", Metrics.costCpu(cost.value?.cpu)],
                            ["Monolith memory (PSS)", "shared pages counted once", Metrics.costMemory(cost.value?.pssBytes)],
                            ["Monolith wakeups", "context switches, all threads", Metrics.costWakeups(cost.value?.wakeups)],
                            ["plasmashell CPU", "where the notch is drawn", Metrics.costCpu(cost.value?.plasmashellCpu)],
                            ["kwin_wayland CPU", "compositing and blur", Metrics.costCpu(cost.value?.kwinCpu)]
                        ]
                        delegate: ColumnLayout {
                            id: costRow
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true
                            spacing: 0
                            Rectangle {
                                visible: costRow.index > 0
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                color: Theme.border
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.topMargin: 4
                                Layout.bottomMargin: 4
                                spacing: 12
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 100
                                    spacing: 1
                                    P8Text { text: costRow.modelData[0]; Layout.fillWidth: true }
                                    P8Text { text: costRow.modelData[1]; color: Theme.text_hint; font.pixelSize: 11; Layout.fillWidth: true }
                                }
                                P8Text { text: costRow.modelData[2]; font.pixelSize: 22; font.features: ({ "tnum": 1 }); horizontalAlignment: Text.AlignRight }
                            }
                        }
                    }
                }
                P8Text {
                    text: cost.value?.windowSecs > 0 ? "Average of the last " + Math.round(cost.value.windowSecs) + " s, % of one core. Sampled only while this page is open." : "Averaging the last 10 s; the first reading takes a moment."
                    color: Theme.text_hint; Layout.fillWidth: true; wrapMode: Text.Wrap
                }
            }
        }
    }
    ProcessesView {
        id: processesView
        objectName: "processesView"
        Layout.fillWidth: true
        Layout.fillHeight: true
        active: root.active && root.processes
        visible: root.processes
    }
}
