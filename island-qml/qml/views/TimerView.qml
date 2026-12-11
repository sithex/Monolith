pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import com.monolith.island 1.0

// Timer app (TimerApp.tsx, surface.css "Timer: ruler wheel"): tabs + start row, min/sec units, ruler wheel,
// rolling countdown digits, footer. Tone is --v-orange (#ff9f0a) on both skins.
Item {
    id: root
    function sideEntranceSections() {
        return stack.children.filter(child => child !== inner).map(child => [child]).concat(inner.children.map(child => [child]));
    }
    required property var viewData
    readonly property var t: viewData.timer
    // Follows the colour scheme (Nick, Dec 1); Tauri used a fixed #ff9f0a.
    readonly property color tone: Theme.accent
    property real nowMs: Date.now()
    property string tab: "timer"
    property string unit: "min"
    property int minutes: 25
    property int seconds: 0
    implicitHeight: stack.implicitHeight

    readonly property string status: !t ? "idle" : (tab === "timer" ? t.countdownStatus : (tab === "pomodoro" ? t.pomodoroStatus : t.stopwatchStatus))
    readonly property bool running: status === "running"
    readonly property bool available: t ? t.available : false
    readonly property real totalMs: (minutes * 60 + seconds) * 1000
    function sinceSample() {
        return t ? Math.max(0, nowMs - t.sampledAtMs) : 0;
    }
    readonly property real ms: {
        if (!t)
            return 0;
        const live = running ? sinceSample() : 0;
        if (tab === "timer")
            return status === "idle" ? totalMs : Math.max(0, t.remainingMs - live);
        if (tab === "pomodoro")
            return Math.max(0, t.phaseRemainingMs - live);
        return t.elapsedMs + live;
    }
    function duration(v) {
        const s = Math.max(0, Math.ceil(v / 1000));
        const h = Math.floor(s / 3600);
        const two = n => (n < 10 ? "0" : "") + n;
        return (h ? h + ":" : "") + two(Math.floor(s / 60) % (h ? 60 : 100000)) + ":" + two(s % 60);
    }
    function kind() {
        return tab === "timer" ? "countdown" : tab;
    }
    function send(opObj) {
        viewData.call("timer_command", { op: opObj }, function (ok, r) {
            if (ok && r)
                viewData.timer = r;
        });
    }
    function start() {
        if (tab === "timer" && status === "idle") {
            if (totalMs < 1000)
                return;
            send({ type: "setCountdown", durationMs: totalMs });
        }
        send({ type: running ? "pause" : (status === "paused" ? "resume" : "start"), kind: kind() });
    }
    function easeOut(x) {
        return 1 - Math.pow(1 - x, 4);
    }

    Timer {
        interval: 100
        repeat: true
        running: root.visible && root.t && (root.t.countdownStatus === "running" || root.t.stopwatchStatus === "running" || root.t.pomodoroStatus === "running")
        onTriggered: root.nowMs = Date.now()
    }

    // One odometer cell: the changed character rolls in from -70 % and the old one out to +70 % (0.28 s).
    component RollCell: Item {
        id: cell
        property string ch
        property real fs: 58
        property string shown: ch
        property string previous: ""
        property real prog: 1
        width: ch === ":" ? 13 * fs / 57.86 : 32 * fs / 57.86
        height: fs * 1.5
        onChChanged: {
            if (Theme.reduce_motion) {
                shown = ch;
                return;
            }
            previous = shown;
            shown = ch;
            roll.restart();
        }
        NumberAnimation {
            id: roll
            target: cell
            property: "prog"
            from: 0
            to: 1
            duration: 280
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
        }
        Text {
            width: parent.width
            height: parent.height
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            y: -0.7 * cell.height * (1 - cell.prog)
            opacity: cell.prog
            text: cell.shown
            color: root.tone
            font.family: Theme.font_family
            font.pixelSize: cell.fs
            font.weight: Font.ExtraLight
            font.letterSpacing: -1
        }
        Text {
            visible: cell.prog < 1 && cell.previous !== ""
            width: parent.width
            height: parent.height
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            y: 0.7 * cell.height * cell.prog
            opacity: 1 - cell.prog
            text: cell.previous
            color: root.tone
            font.family: Theme.font_family
            font.pixelSize: cell.fs
            font.weight: Font.ExtraLight
            font.letterSpacing: -1
        }
    }

    // Ruler: one 14px tick per step, settles on a whole step (spring 0.28 s / bounce .12 approximated by OutBack).
    component Ruler: Item {
        id: ruler
        property int value: 0
        property int minValue: 0
        property int maxValue: 180
        property bool locked: false
        signal picked(int v)
        readonly property int tick: 14
        property real offset: -(value - minValue) * tick
        readonly property int live: Math.max(minValue, Math.min(maxValue, Math.round(-offset / tick) + minValue))
        property real dragStart: 0
        property real pressX: 0
        property bool dragging: false
        height: 82
        clip: true
        // surface.css:162 masks both ends of the entire wheel.
        layer.enabled: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: fadeMask
        }
        Rectangle {
            id: fadeMask
            visible: false
            width: ruler.width
            height: ruler.height
            layer.enabled: true
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 0.12; color: "white" }
                GradientStop { position: 0.88; color: "white" }
                GradientStop { position: 1; color: "transparent" }
            }
        }
        opacity: locked ? 0.45 : 1
        function settle(target) {
            const v = Math.max(minValue, Math.min(maxValue, target));
            settleAnim.stop();
            if (Theme.reduce_motion) {
                offset = -(v - minValue) * tick;
            } else {
                settleAnim.to = -(v - minValue) * tick;
                settleAnim.restart();
            }
            if (v !== value)
                picked(v);
        }
        onValueChanged: if (!dragging && !settleAnim.running) offset = -(value - minValue) * tick
        NumberAnimation {
            id: settleAnim
            target: ruler
            property: "offset"
            duration: Math.round(28000 / Math.max(50, Math.min(200, Theme.animation_speed)))
            easing.type: Easing.OutBack
            easing.overshoot: 0.5
        }
        Item {
            x: ruler.width / 2 + ruler.offset
            width: 0
            height: ruler.height
            Repeater {
                model: ruler.maxValue - ruler.minValue + 1
                delegate: Item {
                    id: tk
                    required property int index
                    readonly property int minute: index + ruler.minValue
                    readonly property bool major: minute % 5 === 0 || minute === ruler.minValue
                    x: index * ruler.tick
                    width: 0
                    height: ruler.height
                    visible: Math.abs(x + ruler.offset) < ruler.width / 2 + 20
                    Rectangle {
                        x: -2
                        y: tk.major ? 0.26 * ruler.height : 0.34 * ruler.height
                        width: 4
                        height: tk.major ? 0.46 * ruler.height : 0.32 * ruler.height
                        radius: 2
                        color: root.tone
                        opacity: tk.minute <= ruler.live ? 1 : 0.35
                    }
                    Text {
                        visible: tk.major
                        x: -width / 2
                        y: 0.02 * ruler.height
                        text: tk.minute
                        color: root.tone
                        font.family: Theme.mono_family
                        font.pixelSize: 14
                        font.weight: Font.Medium
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 14
                    }
                }
            }
        }
        Shape {
            x: ruler.width / 2 - 6
            y: ruler.height - 2 - 10
            width: 12
            height: 10
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: root.tone
                strokeColor: "transparent"
                startX: 6
                startY: 0
                PathLine { x: 12; y: 10 }
                PathLine { x: 0; y: 10 }
                PathLine { x: 6; y: 0 }
            }
        }
        MouseArea {
            anchors.fill: parent
            enabled: !ruler.locked
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            onPressed: m => {
                settleAnim.stop();
                ruler.dragStart = ruler.offset;
                ruler.pressX = m.x;
                ruler.dragging = true;
            }
            onPositionChanged: m => {
                if (!pressed)
                    return;
                const raw = ruler.dragStart + (m.x - ruler.pressX);
                const lo = -(ruler.maxValue - ruler.minValue) * ruler.tick;
                ruler.offset = raw > 0 ? raw * 0.3 : (raw < lo ? lo + (raw - lo) * 0.3 : raw);
            }
            onReleased: m => {
                ruler.dragging = false;
                if (Math.abs(m.x - ruler.pressX) < 3)
                    ruler.settle(ruler.live + Math.round((m.x - ruler.width / 2) / ruler.tick));
                else
                    ruler.settle(ruler.live);
            }
            onWheel: w => {
                const d = Math.abs(w.angleDelta.x) > Math.abs(w.angleDelta.y) ? w.angleDelta.x : w.angleDelta.y;
                const steps = Math.trunc(d / 24);
                if (steps !== 0)
                    ruler.settle(ruler.live + (d > 0 ? 1 : -1) * Math.max(1, Math.abs(steps) / 5));
            }
        }
    }

    Column {
        id: stack
        width: parent.width
        spacing: 12

        // .timer-top
        Item {
            width: parent.width
            height: 28
            Row {
                spacing: 14
                anchors.verticalCenter: parent.verticalCenter
                Repeater {
                    model: ["timer", "pomodoro", "stopwatch"]
                    delegate: Item {
                        id: tabItem
                        required property string modelData
                        readonly property bool sel: root.tab === modelData
                        width: tabText.implicitWidth
                        height: 24
                        Text {
                            id: tabText
                            text: tabItem.modelData === "timer" ? "Timer" : (tabItem.modelData === "pomodoro" ? "Pomodoro" : "Stopwatch")
                            color: tabItem.sel ? Theme.text : Theme.text_hint
                            font.family: Theme.font_family
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            lineHeightMode: Text.FixedHeight
                            lineHeight: 15.6
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: -1
                        }
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: 2
                            color: tabItem.sel ? root.tone : "transparent"
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.tab = tabItem.modelData
                        }
                    }
                }
            }
            Pill {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                fixedHeight: 28
                primary: true
                text: root.running ? "Pause" : (root.status === "paused" ? "Resume" : "Start")
                enabledLook: root.available && !(root.tab === "timer" && root.status === "idle" && root.totalMs < 1000)
                onClicked: root.start()
            }
        }

        Text {
            visible: root.t && !root.t.available
            width: parent.width
            text: root.t ? root.t.detail : ""
            color: Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 13
            wrapMode: Text.Wrap
        }

        // .app-stack: units, wheel, phase label, countdown, footer, laps
        Column {
            id: inner
            width: parent.width
            spacing: 14

            Row {
                visible: root.tab === "timer"
                spacing: 8
                anchors.horizontalCenter: parent.horizontalCenter
                Repeater {
                    model: ["min", "sec"]
                    delegate: Rectangle {
                        id: unitBtn
                        required property string modelData
                        readonly property bool on: root.unit === modelData
                        height: 26
                        width: unitRow.implicitWidth + 24
                        radius: 16
                        opacity: root.status !== "idle" ? 0.4 : 1
                        color: on ? Qt.alpha(root.tone, 0.18) : Theme.v_fill
                        Row {
                            id: unitRow
                            anchors.centerIn: parent
                            spacing: 3
                            Text {
                                text: (unitBtn.modelData === "min" ? root.minutes : root.seconds).toString().padStart(2, "0")
                                color: unitBtn.on ? root.tone : Theme.text_secondary
                                font.family: Theme.mono_family
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                text: unitBtn.modelData
                                color: unitBtn.on ? root.tone : Theme.text_secondary
                                font.family: Theme.font_family
                                font.pixelSize: 11
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            enabled: root.status === "idle"
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.unit = unitBtn.modelData
                        }
                    }
                }
            }

            Ruler {
                visible: root.tab === "timer"
                width: parent.width
                value: root.unit === "min" ? root.minutes : root.seconds
                minValue: root.unit === "min" ? 1 : 0
                maxValue: root.unit === "min" ? 180 : 59
                locked: root.status !== "idle"
                onPicked: v => {
                    if (root.unit === "min")
                        root.minutes = v;
                    else
                        root.seconds = v;
                }
            }

            Text {
                visible: root.tab === "pomodoro"
                width: parent.width
                topPadding: 26
                horizontalAlignment: Text.AlignHCenter
                text: root.t ? ((root.t.phase === "focus" ? "Focus" : (root.t.phase === "shortBreak" ? "Short break" : "Long break")) + " · Round " + (root.t.round + 1)) : ""
                color: root.tone
                font.family: Theme.font_family
                font.pixelSize: 14
                lineHeightMode: Text.FixedHeight
                lineHeight: 21
            }

            // .countdown: clamp(40px, 11cqi, 62px), weight 200, -1px tracking, 2px padding
            Item {
                id: countdown
                width: parent.width
                readonly property real fs: Math.max(40, Math.min(62, 0.11 * width))
                height: fs * 1.5 + 4
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 2
                    Repeater {
                        model: root.duration(root.ms).split("")
                        delegate: RollCell {
                            required property string modelData
                            // Cells are keyed from the right so the ones keep their slot.
                            ch: modelData
                            fs: countdown.fs
                        }
                    }
                }
            }

            // .timer-footer
            Item {
                width: parent.width
                height: 25.6
                Text {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.status === "idle" ? (root.tab === "timer" ? "Pick min or sec, then drag or scroll the ruler." : "Make a little room for focus.") : root.status
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 11
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 16.5
                }
                Row {
                    anchors.right: parent.right
                    spacing: 10
                    Pill {
                        visible: root.tab === "stopwatch"
                        text: "Lap"
                        enabledLook: root.running && root.available
                        onClicked: root.send({ type: "lap" })
                    }
                    Pill {
                        text: "Reset"
                        enabledLook: root.available
                        onClicked: root.send({ type: "cancel", kind: root.kind() })
                    }
                }
            }

            Pill {
                visible: root.t && root.t.completedKind !== undefined && root.t.completedKind !== null
                text: "Dismiss completed timer"
                onClicked: root.send({ type: "cancel", kind: root.t.completedKind })
            }

            Column {
                visible: root.tab === "stopwatch" && root.t && root.t.laps.length > 0
                width: parent.width
                Repeater {
                    model: root.t ? root.t.laps : []
                    delegate: Item {
                        id: lapRow
                        required property var modelData
                        width: parent.width
                        height: 29
                        Text {
                            x: 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: lapRow.modelData.number + "."
                            color: Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 14
                        }
                        Text {
                            x: 24 + 4
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Lap " + lapRow.modelData.number
                            color: Theme.text
                            font.family: Theme.font_family
                            font.pixelSize: 14
                        }
                        Text {
                            anchors.right: parent.right
                            anchors.rightMargin: 4
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.duration(lapRow.modelData.elapsedMs)
                            color: Theme.text
                            font.family: Theme.font_family
                            font.pixelSize: 14
                        }
                    }
                }
            }
        }
    }
}
