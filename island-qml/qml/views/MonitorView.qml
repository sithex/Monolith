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
    readonly property bool hasSample: system.value !== null && cost.value !== null
    readonly property bool samplingRates: system.samples < 2 && system.error === ""
    readonly property bool hasRates: !samplingRates
    property bool processes: false
    spacing: 10
    RowLayout {
        Layout.alignment: Qt.AlignHCenter
        P8Button { text: "Overview"; selected: !root.processes; onClicked: root.processes = false }
        P8Button { text: "Processes"; selected: root.processes; onClicked: root.processes = true }
    }

    P8Poll { id: system; command: "system_stats"; active: root.active && !root.processes }
    P8Poll { id: cost; command: "monolith_cost"; active: system.active }

    ScrollView {
        id: overview
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: !root.processes
        clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ColumnLayout {
            width: overview.availableWidth
            spacing: 10
            P8Text {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                muted: true
                text: system.value ? [system.value.hostname, system.value.platform, system.value.cpuCount == null ? "CPU count unavailable" : system.value.cpuCount + " CPUs"].filter(Boolean).join(" · ") : "Reading hardware…"
            }
            P8Text { visible: system.error !== ""; text: system.error; color: Theme.error; Layout.fillWidth: true; wrapMode: Text.Wrap }
            RowLayout {
                Layout.fillWidth: true
                spacing: 10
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
                P8Text { text: "Network · receive / send"; font.weight: Font.DemiBold }
                P8Text {
                    text: system.value?.network ? "↓ " + Metrics.bytes(system.value.network.rxBytesPerSecond) + "/s · ↑ " + Metrics.bytes(system.value.network.txBytesPerSecond) + "/s" : root.samplingRates ? "Sampling…" : "Unavailable"
                }
                P8Text { text: "All non-loopback interfaces, including virtual adapters."; muted: true; Layout.fillWidth: true; wrapMode: Text.Wrap }
            }
            P8Card {
                Layout.fillWidth: true
                P8Text { text: "Monolith cost"; font.weight: Font.DemiBold }
                P8Text { visible: cost.error !== ""; text: cost.error; color: Theme.error; Layout.fillWidth: true; wrapMode: Text.Wrap }
                Repeater {
                    model: [
                        ["Island tree CPU", Metrics.percent(cost.value?.cpu)],
                        ["Proportional memory (PSS)", Metrics.bytes(cost.value?.pssBytes)],
                        ["Wakeups / second", cost.value?.wakeups?.toFixed(1) ?? "–"],
                        ["Processes / threads", cost.value ? cost.value.processes + " / " + cost.value.threads : "–"],
                        ["Plasma CPU", Metrics.percent(cost.value?.plasmashellCpu)],
                        ["KWin CPU", Metrics.percent(cost.value?.kwinCpu)]
                    ]
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        P8Text { text: parent.modelData[0]; Layout.fillWidth: true }
                        P8Text { text: parent.modelData[1]; font.weight: Font.DemiBold }
                    }
                }
                P8Text {
                    text: cost.value?.windowSecs > 0 ? "CPU is a share of one core · " + cost.value.windowSecs.toFixed(1) + " s sample" : "Waiting for a second sample…"
                    muted: true; Layout.fillWidth: true; wrapMode: Text.Wrap
                }
            }
        }
    }
    ProcessesView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        active: root.active && root.processes
        visible: root.processes
    }
}
