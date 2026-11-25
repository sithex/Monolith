pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8Metrics.js" as Metrics

ColumnLayout {
    id: root
    objectName: "processesView"
    required property bool active
    property bool grouped: true
    property string sort: "cpu"
    property string expanded: ""
    property var pending: null
    property bool ready: false
    property var queue: []
    property int signalRequest: 0
    property string currentSignal: ""
    property string notice: ""
    property string failure: ""
    readonly property bool gpu: processList.value?.gpuAvailable ?? false
    readonly property var rows: visible ? Metrics.groups(processList.value?.rows ?? [], search.text, grouped, sort) : []
    spacing: 8

    function disarm() {
        pending = null;
        ready = false;
        guard.stop();
        expire.stop();
    }
    function arm(group, signal) {
        if (!active || signalRequest) return;
        // Authorize this exact snapshot of owned PID/start-time pairs, not future members.
        const targets = group.members.filter(m => m.own).sort((a, b) => b.pid - a.pid);
        if (!targets.length) return;
        pending = {key: group.key, name: group.lead.name, signal, targets};
        ready = false;
        guard.restart();
        expire.restart();
    }
    function end() {
        if (!active || !ready || !pending || signalRequest) return;
        queue = pending.targets.slice();
        currentSignal = pending.signal;
        notice = (currentSignal === "kill" ? "Force-killed: " : "Asked to quit: ") + pending.name
            + (queue.length > 1 ? " (" + queue.length + " processes)" : "");
        failure = "";
        disarm();
        sendNext();
    }
    function sendNext() {
        if (!queue.length) {
            notice = failure || notice;
            noticeTimer.restart();
            processList.read();
            return;
        }
        const target = queue.shift();
        signalRequest = Backend.invoke("process_kill", JSON.stringify({pid: target.pid, startTicks: target.startTicks, signal: currentSignal}));
    }
    onActiveChanged: if (!active) disarm()
    onGroupedChanged: disarm()
    Timer { id: guard; interval: 450; onTriggered: root.ready = true }
    Timer { id: expire; interval: 6000; onTriggered: root.disarm() }
    Timer { id: noticeTimer; interval: 3500; onTriggered: root.notice = "" }
    Connections {
        target: Backend
        function onResult(requestId, ok, payloadJson) {
            if (requestId !== root.signalRequest) return;
            root.signalRequest = 0;
            if (!ok && !root.failure) root.failure = JSON.parse(payloadJson).message || "Unable to signal process";
            root.sendNext();
        }
    }
    P8Poll { id: processList; command: "process_list"; active: root.active; interval: 2000 }

    RowLayout {
        Layout.fillWidth: true
        P8Search { id: search; Layout.fillWidth: true; placeholderText: "Filter by name, command or PID"; onTextEdited: root.disarm() }
        P8Button { text: "Apps"; selected: root.grouped; onClicked: root.grouped = true }
        P8Button { text: "All"; selected: !root.grouped; onClicked: root.grouped = false }
    }
    P8Text {
        Layout.fillWidth: true
        visible: text !== ""
        text: processList.error || root.notice
        color: processList.error || root.failure ? Theme.error : Theme.text
        wrapMode: Text.Wrap
    }
    RowLayout {
        Layout.fillWidth: true
        Repeater {
            model: [["name", "Process"], ["cpu", "CPU"], ["memory", "Memory"], ["gpu", "GPU"]]
            delegate: P8Button {
                required property var modelData
                Layout.fillWidth: modelData[0] === "name"
                Layout.preferredWidth: modelData[0] === "name" ? -1 : 74
                leftPadding: 6
                rightPadding: 6
                visible: modelData[0] !== "gpu" || root.gpu
                text: modelData[1]
                selected: root.sort === modelData[0]
                onClicked: root.sort = modelData[0]
            }
        }
        Item { Layout.preferredWidth: 116 }
    }
    ListView {
        id: list
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 4
        model: root.rows
        ScrollBar.vertical: ScrollBar {}
        delegate: Rectangle {
            id: entry
            required property var modelData
            width: list.width
            height: row.implicitHeight + 12
            radius: 8
            color: Theme.v_fill_soft
            readonly property bool asking: root.pending?.key === modelData.key
            ColumnLayout {
                id: row
                anchors.fill: parent
                anchors.margins: 6
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1
                        P8Text { Layout.fillWidth: true; text: entry.modelData.lead.name; elide: Text.ElideRight; font.weight: Font.DemiBold }
                        P8Text {
                            Layout.fillWidth: true; elide: Text.ElideRight; muted: true; font.pixelSize: 11
                            text: (entry.modelData.members.length > 1 ? entry.modelData.members.length + " processes" : "PID " + entry.modelData.lead.pid) + (entry.modelData.own ? "" : " · system")
                        }
                        TapHandler { onTapped: root.expanded = root.expanded === entry.modelData.key ? "" : entry.modelData.key }
                    }
                    P8Text { Layout.preferredWidth: 58; text: Metrics.percent(entry.modelData.cpu); color: entry.modelData.cpu >= 25 ? Theme.accent : Theme.text }
                    P8Text { Layout.preferredWidth: 60; text: Metrics.bytes(entry.modelData.memory) }
                    P8Text { visible: root.gpu; Layout.preferredWidth: 60; text: Metrics.percent(entry.modelData.gpu ?? (entry.modelData.vram == null ? null : 0)) }
                    RowLayout {
                        Layout.preferredWidth: 116
                        spacing: 3
                        P8Button {
                            visible: entry.asking || entry.modelData.own
                            enabled: !root.signalRequest
                            text: entry.asking ? "Keep" : "End"
                            onClicked: entry.asking ? root.disarm() : root.arm(entry.modelData, "term")
                        }
                        P8Button {
                            visible: entry.asking || entry.modelData.own
                            enabled: !root.signalRequest && (!entry.asking || root.ready)
                            text: entry.asking ? (root.pending?.signal === "kill" ? "Force kill" : "End") : "Kill"
                            danger: true
                            onClicked: entry.asking ? root.end() : root.arm(entry.modelData, "kill")
                        }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: root.expanded === entry.modelData.key
                    P8Text { text: entry.modelData.lead.command; Layout.fillWidth: true; wrapMode: Text.WrapAnywhere }
                    P8Text {
                        muted: true; Layout.fillWidth: true; wrapMode: Text.Wrap
                        text: "PID " + entry.modelData.lead.pid + " · parent " + entry.modelData.lead.ppid + " · " + entry.modelData.members.reduce((total, m) => total + m.threads, 0) + " threads"
                            + (entry.modelData.vram == null ? "" : " · " + Metrics.bytes(entry.modelData.vram) + " VRAM")
                    }
                    Repeater {
                        model: parent.visible && entry.modelData.members.length > 1 ? entry.modelData.members.slice(0, 40) : []
                        delegate: P8Text {
                            required property var modelData
                            text: modelData.pid + " · " + modelData.name + " · " + Metrics.percent(modelData.cpu) + " · " + Metrics.bytes(modelData.memoryBytes)
                            muted: true; Layout.fillWidth: true; elide: Text.ElideRight
                        }
                    }
                }
            }
        }
        P8Text {
            visible: root.rows.length === 0 && processList.error === ""
            text: processList.value ? "No process matches “" + search.text + "”." : "Reading processes…"
            muted: true
        }
    }
    P8Text {
        Layout.fillWidth: true
        muted: true
        wrapMode: Text.Wrap
        text: "CPU is a share of all " + (processList.value?.cpuCount ?? "") + " cores. Memory is private resident memory. Other users’ processes are read-only."
    }
}
