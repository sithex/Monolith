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
    // A process to bring into view as soon as the list has it.
    property string wanted: ""
    spacing: 8

    function showProcess(key, name) {
        disarm();
        grouped = true;
        search.text = name;
        expanded = key;
        wanted = key;
        revealWanted();
    }
    function revealWanted() {
        const at = wanted ? rows.findIndex(r => r.key === wanted) : -1;
        if (at < 0)
            return;
        wanted = "";
        Qt.callLater(() => list.positionViewAtIndex(at, ListView.Contain));
    }
    onRowsChanged: revealWanted()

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
            if (!ok && !root.failure) {
                let msg = "Unable to signal process";
                try { msg = JSON.parse(payloadJson).message || msg; } catch (e) {}
                root.failure = msg;
            }
            root.sendNext();
        }
    }
    P8Poll { id: processList; command: "process_list"; active: root.active; interval: 2000 }

    RowLayout {
        Layout.fillWidth: true
        spacing: 10
        P8Search { id: search; Layout.fillWidth: true; placeholderText: "Filter by name, command or PID"; onTextEdited: root.disarm() }
        Rectangle {
            implicitWidth: grpRow.implicitWidth + 4
            implicitHeight: 30
            radius: 10
            color: Theme.v_fill
            RowLayout {
                id: grpRow
                anchors.fill: parent
                anchors.margins: 2
                spacing: 2
                Repeater {
                    model: [{ label: "Apps", grp: true }, { label: "All", grp: false }]
                    Rectangle {
                        id: grpBtn
                        required property var modelData
                        readonly property bool sel: root.grouped === modelData.grp
                        Layout.preferredWidth: grpTxt.implicitWidth + 20
                        Layout.fillHeight: true
                        radius: 8
                        color: sel ? Theme.v_fill_hi : (grpMa.containsMouse ? Theme.v_hover : "transparent")
                        P8Text {
                            id: grpTxt
                            anchors.centerIn: parent
                            text: grpBtn.modelData.label
                            color: grpBtn.sel ? Theme.text : Theme.text_secondary
                        }
                        MouseArea {
                            id: grpMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.grouped = grpBtn.modelData.grp
                        }
                    }
                }
            }
        }
    }
    P8Text {
        Layout.fillWidth: true
        visible: text !== ""
        text: processList.error || root.notice
        color: processList.error || root.failure ? Theme.error : Theme.text_hint
        font.pixelSize: 11
        wrapMode: Text.Wrap
    }
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 0
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 8
            Layout.rightMargin: 8
            Layout.bottomMargin: 6
            spacing: 8
            Repeater {
                model: [["name", "Process", 100], ["cpu", "CPU", 64], ["memory", "Memory", 84], ["gpu", "GPU", 64]]
                delegate: P8Text {
                    id: hdrCol
                    required property var modelData
                    readonly property bool isName: modelData[0] === "name"
                    visible: modelData[0] !== "gpu" || root.gpu
                    Layout.fillWidth: isName
                    Layout.preferredWidth: modelData[2]
                    Layout.minimumWidth: isName ? 60 : modelData[2]
                    Layout.maximumWidth: isName ? 9999 : modelData[2]
                    horizontalAlignment: isName ? Text.AlignLeft : Text.AlignRight
                    text: modelData[1]
                    font.pixelSize: 11
                    color: root.sort === modelData[0] ? Theme.accent : Theme.text_secondary
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.sort = hdrCol.modelData[0]
                    }
                }
            }
            Item { Layout.preferredWidth: 118; Layout.minimumWidth: 118; Layout.maximumWidth: 118 }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 0.5
            color: Theme.v_stroke
        }
    }
    ListView {
        id: list
        Layout.fillWidth: true
        Layout.fillHeight: true
        // Measure the collapsed rows without creating offscreen delegates. A visible
        // expanded row adds its own measured detail height, not the viewport height.
        Layout.preferredHeight: root.rows.length > 0 ? root.rows.length * rowHeight + detailHeight : emptyMsg.implicitHeight + 12
        readonly property real rowHeight: 46 // processes.css:13–18 (two text lines + 5px per edge)
        property real detailHeight: 0
        clip: true
        spacing: 0
        model: root.rows
        ScrollBar.vertical: ScrollBar {}
        delegate: Rectangle {
            id: entry
            required property var modelData
            readonly property bool isOpen: root.expanded === modelData.key
            readonly property bool asking: root.pending?.key === modelData.key
            width: list.width
            height: list.rowHeight + detailHeight
            readonly property real detailHeight: isOpen ? detail.implicitHeight + row.spacing : 0
            onDetailHeightChanged: if (isOpen) list.detailHeight = detailHeight
            onIsOpenChanged: if (isOpen || !root.expanded) list.detailHeight = detailHeight
            Component.onCompleted: if (isOpen) list.detailHeight = detailHeight
            radius: 10
            color: (entry.isOpen || rowHover.hovered) ? Theme.v_fill : "transparent"
            HoverHandler { id: rowHover }
            ColumnLayout {
                id: row
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.topMargin: 5
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 100
                        Layout.minimumWidth: 60
                        spacing: 1
                        P8Text { Layout.fillWidth: true; text: entry.modelData.lead.name; elide: Text.ElideRight; font.weight: Font.DemiBold }
                        P8Text {
                            Layout.fillWidth: true; elide: Text.ElideRight; muted: true; font.pixelSize: 11
                            text: (entry.modelData.members.length > 1 ? entry.modelData.members.length + " processes" : "PID " + entry.modelData.lead.pid) + (entry.modelData.own ? "" : " · system")
                        }
                        TapHandler { onTapped: root.expanded = root.expanded === entry.modelData.key ? "" : entry.modelData.key }
                    }
                    P8Text {
                        Layout.preferredWidth: 64
                        Layout.minimumWidth: 64
                        Layout.maximumWidth: 64
                        horizontalAlignment: Text.AlignRight
                        text: Metrics.percent(entry.modelData.cpu)
                        font.weight: entry.modelData.cpu >= 25 ? Font.DemiBold : Font.Normal
                        font.features: ({ "tnum": 1 })
                        color: entry.modelData.cpu >= 25 ? Theme.accent : Theme.text
                    }
                    P8Text {
                        Layout.preferredWidth: 84
                        Layout.minimumWidth: 84
                        Layout.maximumWidth: 84
                        horizontalAlignment: Text.AlignRight
                        font.features: ({ "tnum": 1 })
                        text: Metrics.bytes(entry.modelData.memory)
                    }
                    P8Text {
                        visible: root.gpu
                        Layout.preferredWidth: 64
                        Layout.minimumWidth: 64
                        Layout.maximumWidth: 64
                        horizontalAlignment: Text.AlignRight
                        font.features: ({ "tnum": 1 })
                        text: Metrics.percent(entry.modelData.gpu ?? (entry.modelData.vram == null ? null : 0))
                    }
                    RowLayout {
                        Layout.preferredWidth: 118
                        Layout.minimumWidth: 118
                        Layout.maximumWidth: 118
                        spacing: 4
                        Item { Layout.fillWidth: true }
                        P8Button {
                            visible: entry.asking || entry.modelData.own
                            enabled: !root.signalRequest
                            text: entry.asking ? "Keep" : "End"
                            selected: !entry.asking
                            onClicked: entry.asking ? root.disarm() : root.arm(entry.modelData, "term")
                        }
                        P8Button {
                            visible: entry.asking || entry.modelData.own
                            enabled: !root.signalRequest && (!entry.asking || root.ready)
                            text: entry.asking ? (root.pending?.signal === "kill" ? "Force kill" : "End") : "Kill"
                            softDanger: !entry.asking
                            danger: entry.asking
                            onClicked: entry.asking ? root.end() : root.arm(entry.modelData, "kill")
                        }
                    }
                }
                ColumnLayout {
                    id: detail
                    Layout.fillWidth: true
                    visible: entry.isOpen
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
            id: emptyMsg
            visible: root.rows.length === 0 && processList.error === ""
            text: processList.value ? "No process matches “" + search.text + "”." : "Reading processes…"
            muted: true
        }
    }
    P8Text {
        Layout.fillWidth: true
        color: Theme.text_hint
        wrapMode: Text.Wrap
        text: "CPU is a share of all " + (processList.value?.cpuCount ?? "") + " cores. Memory is private resident memory. Other users’ processes are read-only."
    }
    Item { Layout.fillHeight: true }
}
