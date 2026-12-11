pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Autoclicker (AutoclickerApp.tsx): hero status + Start/Stop, hotkey card, press card, Basic/Advanced
// tabs. autoclicker_command ops: configure {config}, arm {armed}, start, stop, resetStats.
Item {
    id: root
    function sideEntranceSections() {
        return controls.children.map(child => [child]);
    }
    required property var viewData
    readonly property var m: viewData.autoclicker
    readonly property var c: m ? m.config : null
    // The remembered tab (Tauri keeps it in localStorage): held on ViewData for the session.
    readonly property string tab: viewData.autoclickerTab
    property string unit: "cps"
    property bool unitSet: false
    readonly property color amber: Theme.is_light ? "#9a6700" : "#ffb000"
    implicitHeight: body.implicitHeight

    function send(opObj) {
        viewData.applyOp("autoclicker_command", opObj, "autoclicker", null);
    }
    function set(patch) {
        send({ type: "configure", config: Object.assign({}, c, patch) });
    }
    onCChanged: if (c && !unitSet) {
        unit = c.intervalMs >= 1000 ? "ms" : "cps";
        unitSet = true;
    }
    function cpsOf(ms) {
        return 1000 / ms;
    }
    function fmtCps(cps) {
        const trim = s => s.indexOf(".") >= 0 ? s.replace(/\.?0+$/, "") : s;
        return cps >= 100 ? cps.toFixed(0) : cps >= 10 ? trim(cps.toFixed(1)) : trim(cps.toFixed(2));
    }
    function plural(n, word) {
        return n.toLocaleString(Qt.locale("en_US"), "f", 0) + " " + word + (n === 1 ? "" : "s");
    }
    function fmtDuration(ms) {
        const s = Math.max(0, ms) / 1000;
        if (s < 60)
            return (s < 10 ? s.toFixed(1) : Math.floor(s)) + " s";
        const mins = Math.floor(s / 60);
        const two = n => (n < 10 ? "0" : "") + n;
        if (mins < 60)
            return mins + "m " + two(Math.floor(s % 60)) + "s";
        return Math.floor(mins / 60) + "h " + two(mins % 60) + "m";
    }
    function summary() {
        const names = { left: "Left", middle: "Middle", right: "Right" };
        const what = c.target === "key" ? (c.key || "No key") : names[c.button] + " " + (c.kind === "hold" ? "button" : "click");
        if (c.kind === "hold")
            return "Holds " + (c.target === "key" ? what : what.toLowerCase());
        return (c.target === "key" ? "Presses " + what : what) + (c.kind === "double" ? " ×2" : "") + " · " + fmtCps(cpsOf(c.intervalMs)) + "/s";
    }
    function hotkeyNote() {
        const k = c.hotkey;
        switch (m.hotkeyState) {
        case "bound":
            return c.mode === "hold" ? "Hold " + k + " to click" : (c.mode === "burst" ? "Press " + k + " for " + plural(c.burstCount, "click") : "Press " + k + " to start or stop");
        case "off":
            return "Off. Turn it on to start clicking from any app.";
        case "pending":
            return "Registering the hotkey with KDE…";
        default:
            return m.hotkeyDetail || "Hotkey unavailable";
        }
    }
    function warn(st) {
        return st === "conflict" || st === "invalid" || st === "unavailable";
    }

    // One settings row: title (+ hint) on the left, control on the right.
    component ARow: Item {
        id: arow
        property string title
        property string hint
        default property alias control: slot.data
        // .ac-row: min-height 44, padding 6px 0, gap 12; a .5px rule between rows (not above the first).
        width: parent ? parent.width : 0
        implicitHeight: visible ? Math.max(44, labels.implicitHeight + 12, slot.height + 12) : 0
        readonly property bool first: {
            if (!parent)
                return true;
            for (let i = 0; i < parent.children.length; i++) {
                const ch = parent.children[i];
                if (ch.visible && ch.implicitHeight > 0)
                    return ch === arow;
            }
            return true;
        }
        Rectangle {
            visible: !arow.first
            width: parent.width
            height: 1
            color: Theme.is_light ? Qt.alpha(Theme.text, 0.067) : Qt.rgba(1, 1, 1, 0.067)
        }
        Column {
            id: labels
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - slot.width - 12
            spacing: 2
            Text {
                text: arow.title
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: 14
                font.weight: Font.DemiBold
                lineHeightMode: Text.FixedHeight
                lineHeight: 21
            }
            Text {
                visible: arow.hint !== ""
                width: parent.width
                text: arow.hint
                wrapMode: Text.Wrap
                elide: Text.ElideRight
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 11
                lineHeightMode: Text.FixedHeight
                lineHeight: 16.5
            }
        }
        Row {
            id: slot
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
        }
    }

    AppScroll {
        id: body
        anchors.fill: parent
        ServiceNotice {
            width: parent.width
            visible: !root.m
            icon: "cursor"
            reason: "Autoclicker is waiting for its first snapshot"
        }
        Column {
            id: controls
            visible: root.m !== null
            width: parent.width
            spacing: 14

            Segmented {
                options: [["basic", "Basic"], ["advanced", "Advanced"]]
                value: root.tab
                onPicked: v => root.viewData.autoclickerTab = v
            }
            ServiceNotice {
                width: parent.width
                visible: root.m && !root.m.available
                icon: "cursor"
                reason: root.m ? root.m.detail : ""
            }

            // Hero
            Rectangle {
                width: parent.width
                height: 71
                radius: 16
                color: Theme.translucent ? (Theme.is_light ? Qt.alpha(Theme.text, 0.06) : Qt.rgba(1, 1, 1, 0.06)) : Theme.v_fill
                border.width: 1 / Math.max(1, Screen.devicePixelRatio)
                border.color: root.m && root.m.running ? Theme.accent : (Theme.translucent ? (Theme.is_light ? Qt.alpha(Theme.text, 0.08) : Qt.rgba(1, 1, 1, 0.08)) : Theme.v_stroke)
                Rectangle {
                    id: dot
                    x: 17
                    anchors.verticalCenter: parent.verticalCenter
                    width: 10
                    height: 10
                    radius: 5
                    color: root.m && root.m.running ? Theme.accent : Theme.v_track
                }
                Column {
                    x: 39
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 39 - go.width - 28
                    spacing: 2
                    Text {
                        text: !root.m || !root.m.running ? "Idle" : (root.m.starting ? "Starting… move the pointer into place" : (root.c.kind === "hold" ? "Holding" : "Clicking"))
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 22.5
                    }
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: {
                            if (!root.m)
                                return "";
                            if (root.m.running || root.m.clicks > 0) {
                                const avg = root.m.sessionMs >= 500 && root.c.kind !== "hold" ? " · " + root.fmtCps(root.m.clicks / (root.m.sessionMs / 1000)) + "/s avg" : "";
                                return root.plural(root.m.clicks, "click") + " · " + root.fmtDuration(root.m.sessionMs) + avg;
                            }
                            return root.summary();
                        }
                        color: Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 11
                    }
                }
                AppButton {
                    id: go
                    anchors.right: parent.right
                    anchors.rightMargin: 17
                    anchors.verticalCenter: parent.verticalCenter
                    implicitHeight: 32
                    text: root.m && root.m.running ? "Stop" : (root.c && root.c.startDelayS ? "Start in " + root.c.startDelayS + "s" : "Start")
                    variant: root.m && root.m.running ? "danger" : "primary"
                    enabledLook: root.m ? root.m.available : false
                    onClicked: root.send({ type: root.m.running ? "stop" : "start" })
                }
            }
            Text {
                visible: root.m && root.m.available && root.m.detail !== ""
                width: parent.width
                wrapMode: Text.Wrap
                text: root.m ? root.m.detail : ""
                color: root.amber
                font.family: Theme.font_family
                font.pixelSize: 11
            }
            Text {
                visible: root.m && root.m.running && root.warn(root.m.stopHotkeyState)
                width: parent.width
                wrapMode: Text.Wrap
                text: root.m ? "Stop key: " + root.m.stopHotkeyDetail : ""
                color: root.amber
                font.family: Theme.font_family
                font.pixelSize: 11
            }

            // Hotkey card
            AppCard {
                width: parent.width
                gap: 0
                padY: 4
                ARow {
                    title: "Hotkey active"
                    hint: root.m && root.c ? root.hotkeyNote() : ""
                    ToggleSwitch {
                        checked: root.m ? root.m.armed : false
                        onToggled: on => root.send({ type: "arm", armed: on })
                    }
                }
                Text {
                    visible: root.m && root.m.armed && root.warn(root.m.hotkeyState)
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: root.m ? root.m.hotkeyDetail : ""
                    color: root.amber
                    font.family: Theme.font_family
                    font.pixelSize: 11
                }
                ARow {
                    title: "Hotkey"
                    hint: root.m && root.m.armed ? "Turn the hotkey off to record a new one" : ""
                    HotkeyField {
                        value: root.c ? root.c.hotkey : ""
                        onSaved: chord => root.set({ hotkey: chord })
                    }
                }
                ARow {
                    title: "Stop key"
                    hint: "Always stops clicking. Only active while clicking."
                    HotkeyField {
                        value: root.c ? root.c.stopHotkey : ""
                        onSaved: chord => root.set({ stopHotkey: chord })
                    }
                }
                ARow {
                    title: "Activation"
                    Segmented {
                        options: [["toggle", "Toggle"], ["hold", "Hold"], ["burst", "Burst"]]
                        value: root.c ? root.c.mode : "toggle"
                        onPicked: v => root.set({ mode: v })
                    }
                }
                ARow {
                    visible: root.c && root.c.mode === "burst"
                    title: "Clicks per press"
                    NumField {
                        value: root.c ? root.c.burstCount : 1
                        min: 1
                        max: 1000
                        suffix: "clicks"
                        onCommit: v => root.set({ burstCount: Math.round(v) })
                    }
                }
            }

            // Press card
            AppCard {
                width: parent.width
                gap: 0
                padY: 4
                ARow {
                    title: "Press"
                    Segmented {
                        options: [["mouse", "Mouse"], ["key", "Key"]]
                        value: root.c ? root.c.target : "mouse"
                        onPicked: v => root.set({ target: v })
                    }
                }
                ARow {
                    visible: root.c && root.c.target === "mouse"
                    title: "Button"
                    Segmented {
                        options: [["left", "Left"], ["middle", "Middle"], ["right", "Right"]]
                        value: root.c ? root.c.button : "left"
                        onPicked: v => root.set({ button: v })
                    }
                }
                ARow {
                    visible: root.c && root.c.target === "key"
                    title: "Key"
                    hint: "Can't be one of the hotkeys"
                    HotkeyField {
                        value: root.c ? root.c.key : ""
                        onSaved: chord => root.set({ key: chord })
                    }
                }
                ARow {
                    title: "Type"
                    hint: root.c && root.c.kind === "hold" ? "Pressed once and kept down until it stops" : ""
                    Segmented {
                        options: [["single", "Single"], ["double", "Double"], ["hold", "Hold down"]]
                        value: root.c ? root.c.kind : "single"
                        onPicked: v => root.set({ kind: v })
                    }
                }
                ARow {
                    visible: root.c && root.c.kind !== "hold"
                    title: "Speed"
                    hint: root.c ? (root.unit === "cps" ? "Every " + root.c.intervalMs + " ms" : root.fmtCps(root.cpsOf(root.c.intervalMs)) + " per second") : ""
                    NumField {
                        value: root.c ? (root.unit === "cps" ? Number(root.fmtCps(root.cpsOf(root.c.intervalMs))) : root.c.intervalMs) : 0
                        min: root.unit === "cps" ? 0.001 : 1
                        max: root.unit === "cps" ? 1000 : 3600000
                        suffix: root.unit === "cps" ? "/s" : "ms"
                        onCommit: v => root.set({ intervalMs: Math.max(1, Math.min(3600000, Math.round(root.unit === "cps" ? 1000 / v : v))) })
                    }
                    Segmented {
                        options: [["cps", "CPS"], ["ms", "ms"]]
                        value: root.unit
                        onPicked: v => root.unit = v
                    }
                }
            }

            // Advanced cards (Basic keeps every option above)
            Column {
                visible: root.tab === "advanced" && root.c !== null
                width: parent.width
                spacing: 14
                AppCard {
                    width: parent.width
                    gap: 0
                    padY: 4
                    ARow {
                        visible: root.c && root.c.kind !== "hold"
                        title: "Randomize"
                        hint: root.c ? (root.c.jitterPercent ? "Each gap varies ±" + root.c.jitterPercent + "%" : "Exact timing") : ""
                        RangeBar {
                            width: 150
                            to: 50
                            live: false
                            value: root.c ? root.c.jitterPercent : 0
                            onCommit: (v, final) => {
                                if (final)
                                    root.set({ jitterPercent: v });
                            }
                        }
                    }
                    ARow {
                        visible: root.c && root.c.kind !== "hold"
                        title: "Press length"
                        hint: root.c ? (root.c.pressMs ? "How long each press is held" : "Instant (some games need longer)") : ""
                        NumField {
                            value: root.c ? root.c.pressMs : 0
                            min: 0
                            max: 1000
                            suffix: "ms"
                            onCommit: v => root.set({ pressMs: Math.round(v) })
                        }
                    }
                }
                AppCard {
                    width: parent.width
                    gap: 0
                    padY: 4
                    ARow {
                        title: "Stop after clicks"
                        hint: "0 = never"
                        NumField {
                            value: root.c ? root.c.clickLimit : 0
                            min: 0
                            max: 10000000
                            suffix: "clicks"
                            onCommit: v => root.set({ clickLimit: Math.round(v) })
                        }
                    }
                    ARow {
                        title: "Stop after time"
                        hint: "0 = never"
                        NumField {
                            value: root.c ? root.c.timeLimitS : 0
                            min: 0
                            max: 86400
                            suffix: "s"
                            onCommit: v => root.set({ timeLimitS: Math.round(v) })
                        }
                    }
                    ARow {
                        title: "Start delay"
                        hint: "For the Start button, so you can move the pointer"
                        NumField {
                            value: root.c ? root.c.startDelayS : 0
                            min: 0
                            max: 10
                            suffix: "s"
                            onCommit: v => root.set({ startDelayS: Math.round(v) })
                        }
                    }
                }
                AppCard {
                    width: parent.width
                    ARow {
                        title: "All time"
                        hint: root.m ? root.plural(root.m.lifetimeClicks, "click") + " · " + root.fmtDuration(root.m.lifetimeMs) + " clicking" : ""
                        AppButton {
                            text: "Reset"
                            variant: "quiet"
                            enabledLook: root.m ? root.m.lifetimeClicks > 0 : false
                            onClicked: root.send({ type: "resetStats" })
                        }
                    }
                }
            }
            Text {
                width: parent.width
                text: "Clicks land wherever your pointer is, in any app."
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 11
            }
        }
    }
}
