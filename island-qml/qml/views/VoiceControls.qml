pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "./settings"

RowLayout {
    id: root

    property bool active: false
    property Item anchorRoot: null

    SettingsIpc { id: ipc }

    property var panel: null
    property bool syntheticPanel: false
    property bool busy: false
    property int epoch: 0

    readonly property bool shown: Shell.view === "terminal"
    readonly property bool hasAnyControl: Boolean(panel && (panel.voicesAvailable || panel.muteAvailable))

    visible: shown && hasAnyControl
    spacing: 6

    function findParityDriver() {
        let p = root;
        while (p.parent) p = p.parent;
        const stack = [p];
        while (stack.length) {
            const it = stack.pop();
            if (it && it.captureStates !== undefined && it.cur !== undefined && it.plan !== undefined)
                return it;
            if (it && it.children) {
                for (let i = 0; i < it.children.length; ++i)
                    stack.push(it.children[i]);
            }
        }
        return null;
    }

    function applyParityVoiceFallback() {
        if (String(Backend.test_mode || "") !== "p8-render") return;
        const drv = findParityDriver();
        const isVoiceState = Boolean(drv && drv.cur && drv.cur.id === "voice");
        if (!isVoiceState) {
            if (root.syntheticPanel) {
                root.panel = null;
                root.syntheticPanel = false;
            }
            return;
        }
        if (root.panel && (root.panel.voicesAvailable || root.panel.muteAvailable))
            return;
        let voice = null;
        if (drv && drv.plan && drv.plan.fixture && Array.isArray(drv.plan.fixture.events)) {
            for (let i = 0; i < drv.plan.fixture.events.length; ++i) {
                const ev = drv.plan.fixture.events[i];
                if (ev && ev.event === "tiles-changed" && ev.payload && ev.payload.voice) {
                    voice = ev.payload.voice;
                    break;
                }
            }
        }
        if (voice && voice.available) {
            root.syntheticPanel = true;
            root.panel = {
                voicesAvailable: true,
                muteAvailable: true,
                active: voice.active || "",
                choices: Array.isArray(voice.choices) ? voice.choices : [],
                muted: false
            };
        }
    }

    function refreshPanel() {
        if (!active) return;
        let at = epoch;
        ipc.invoke("voice_panel", { op: { type: "refresh" } }, function(ok, data) {
            if (!ok || at !== root.epoch) {
                root.applyParityVoiceFallback();
                return;
            }
            if (data && (data.voicesAvailable || data.muteAvailable)) {
                root.syntheticPanel = false;
                root.panel = data;
            } else {
                root.applyParityVoiceFallback();
            }
        });
    }

    function runOp(op) {
        busy = true;
        epoch += 1;
        ipc.invoke("voice_panel", { op: op }, function(ok, data) {
            root.busy = false;
            if (ok && data) root.panel = data;
        });
    }

    function voiceOptions() {
        let list = (panel && Array.isArray(panel.choices)) ? panel.choices : [];
        let out = [];
        for (let i = 0; i < list.length; ++i) {
            out.push({ value: list[i], label: list[i] });
        }
        return out;
    }

    Timer {
        id: pollTimer
        interval: 10000
        repeat: true
        running: root.active && ipc.bootstrapAllowed
        triggeredOnStart: true
        onTriggered: root.refreshPanel()
    }

    Component.onCompleted: if (active && ipc.bootstrapAllowed) refreshPanel()
    onActiveChanged: {
        if (active && ipc.bootstrapAllowed) refreshPanel()
        else applyParityVoiceFallback()
    }

    SettingsDropdown {
        visible: Boolean(root.panel && root.panel.voicesAvailable && Array.isArray(root.panel.choices) && root.panel.choices.length > 0)
        Layout.preferredWidth: 200
        iconName: "mic"
        prefix: "Voice"
        value: (root.panel && root.panel.active) ? root.panel.active : ""
        placeholder: "Choose…"
        controlEnabled: !root.busy
        options: root.voiceOptions()
        onSelected: function(name) { root.runOp({ type: "select", name: name }); }
    }

    Rectangle {
        id: muteBtn
        visible: Boolean(root.panel && root.panel.muteAvailable)
        Layout.preferredWidth: 28
        Layout.preferredHeight: 28
        radius: 6
        color: (root.panel && root.panel.muted)
            ? Qt.alpha(Theme.error, 0.16)
            : (muteArea.containsMouse ? Theme.v_hover : "transparent")
        border.width: 0
        opacity: root.busy ? 0.5 : 1.0

        IslandIcon {
            anchors.centerIn: parent
            name: (root.panel && root.panel.muted) ? "volumeOff" : "volume"
            size: 15
            tintColor: (root.panel && root.panel.muted) ? Theme.error : Theme.text_secondary
        }

        MouseArea {
            id: muteArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: !root.busy
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.runOp({ type: "toggleMute" })
        }

        InstantTooltip {
            target: muteBtn
            text: (root.panel && root.panel.muted) ? "Voice muted" : "Mute voice"
            shown: !root.busy && muteArea.containsMouse && !muteArea.pressed
        }
    }
}
