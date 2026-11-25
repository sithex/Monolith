pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

// Timer app: countdown with presets, pomodoro status, stopwatch with laps (timer_command ops).
Item {
    id: root
    required property var viewData
    readonly property var t: viewData.timer
    property real nowMs: Date.now()
    implicitHeight: col.implicitHeight + 12

    function fmt(ms) {
        const s = Math.max(0, Math.round(ms / 1000));
        const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), sec = s % 60;
        const two = n => (n < 10 ? "0" : "") + n;
        return (h > 0 ? h + ":" + two(m) : m) + ":" + two(sec);
    }
    function fmtMs(ms) {
        const cs = Math.floor(ms / 10) % 100;
        return fmt(ms - (ms % 1000)) + "." + (cs < 10 ? "0" : "") + cs;
    }
    function sinceSample() {
        return t ? Math.max(0, nowMs - t.sampledAtMs) : 0;
    }
    readonly property real remaining: t ? Math.max(0, t.remainingMs - (t.countdownStatus === "running" ? sinceSample() : 0)) : 0
    readonly property real elapsed: t ? t.elapsedMs + (t.stopwatchStatus === "running" ? sinceSample() : 0) : 0
    function send(opObj) {
        viewData.call("timer_command", { op: opObj }, function (ok, r) {
            if (ok && r)
                viewData.timer = r;
        });
    }

    Timer {
        interval: 100
        repeat: true
        running: root.visible && root.t && (root.t.countdownStatus === "running" || root.t.stopwatchStatus === "running")
        onTriggered: root.nowMs = Date.now()
    }
    Column {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 6
        spacing: 14

        Text {
            visible: root.t && !root.t.available
            text: root.t ? root.t.detail : ""
            color: Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 12
        }

        Row {
            spacing: 24
            anchors.horizontalCenter: parent.horizontalCenter

            Column {
                spacing: 6
                Text {
                    text: "COUNTDOWN"
                    color: Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.4
                }
                Text {
                    text: root.fmt(root.remaining)
                    color: root.t && root.t.countdownStatus === "running" ? Theme.accent : Theme.text
                    font.family: Theme.mono_family
                    font.pixelSize: 34
                    font.weight: Font.DemiBold
                }
                Row {
                    spacing: 6
                    Pill {
                        text: root.t && root.t.countdownStatus === "running" ? "Pause" : (root.t && root.t.countdownStatus === "paused" ? "Resume" : "Start")
                        primary: true
                        onClicked: {
                            const st = root.t ? root.t.countdownStatus : "idle";
                            root.send({ type: st === "running" ? "pause" : (st === "paused" ? "resume" : "start"), kind: "countdown" });
                        }
                    }
                    Pill {
                        text: "Reset"
                        onClicked: root.send({ type: "cancel", kind: "countdown" })
                    }
                }
                Row {
                    spacing: 6
                    Repeater {
                        model: [1, 5, 10, 25]
                        delegate: Pill {
                            required property int modelData
                            text: modelData + "m"
                            onClicked: root.send({ type: "setCountdown", durationMs: modelData * 60000 })
                        }
                    }
                }
            }

            Column {
                spacing: 6
                Text {
                    text: "STOPWATCH"
                    color: Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.4
                }
                Text {
                    text: root.fmtMs(root.elapsed)
                    color: root.t && root.t.stopwatchStatus === "running" ? Theme.accent : Theme.text
                    font.family: Theme.mono_family
                    font.pixelSize: 34
                    font.weight: Font.DemiBold
                }
                Row {
                    spacing: 6
                    Pill {
                        text: root.t && root.t.stopwatchStatus === "running" ? "Pause" : (root.t && root.t.stopwatchStatus === "paused" ? "Resume" : "Start")
                        primary: true
                        onClicked: {
                            const st = root.t ? root.t.stopwatchStatus : "idle";
                            root.send({ type: st === "running" ? "pause" : (st === "paused" ? "resume" : "start"), kind: "stopwatch" });
                        }
                    }
                    Pill {
                        text: "Lap"
                        enabledLook: root.t && root.t.stopwatchStatus === "running"
                        onClicked: root.send({ type: "lap" })
                    }
                    Pill {
                        text: "Reset"
                        onClicked: root.send({ type: "cancel", kind: "stopwatch" })
                    }
                }
            }
        }

        Text {
            visible: root.t && root.t.pomodoroStatus !== "idle"
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.t ? ("Pomodoro · " + root.t.phase + " · round " + root.t.round + " · " + root.fmt(root.t.phaseRemainingMs)) : ""
            color: Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 12
        }

        Column {
            visible: root.t && root.t.laps.length > 0
            width: parent.width
            spacing: 2
            Repeater {
                model: root.t ? root.t.laps.slice(-4).reverse() : []
                delegate: Text {
                    required property var modelData
                    text: "Lap " + modelData.number + "   " + root.fmtMs(modelData.elapsedMs)
                    color: Theme.text_secondary
                    font.family: Theme.mono_family
                    font.pixelSize: 12
                }
            }
        }
    }
}
