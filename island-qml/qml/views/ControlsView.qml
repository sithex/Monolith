pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Controls (ControlsApp.tsx): DND / mic mute / power-profile tiles, Caffeine duration, audio output,
// network + Tailscale (read only), Hermes voice. toggles_command / tiles_command ops.
Item {
    id: root
    required property var viewData
    readonly property var t: viewData.toggles
    readonly property var s: viewData.tiles
    readonly property color amber: Theme.is_light ? "#9a6700" : "#ffb000"
    implicitHeight: body.implicitHeight

    function toggle(opObj) {
        viewData.applyOp("toggles_command", opObj, "toggles", null);
    }
    function tile(opObj) {
        viewData.applyOp("tiles_command", opObj, "tiles", null);
    }
    function onOff(v) {
        return v === null ? "Unknown" : (v ? "On" : "Off");
    }

    // A toggle tile: icon + indicator on the first row, title below, state text at the bottom.
    component Tile: Rectangle {
        id: tileRoot
        property string icon
        property string title
        property bool available: true
        property bool on: false
        property bool pending: false
        property string stateText
        property string detail
        property var steps: null
        property string current
        signal activated
        implicitHeight: 96
        radius: 16
        color: Theme.v_fill
        border.width: 0.5
        border.color: Theme.v_stroke
        opacity: pending ? 0.7 : 1
        MouseArea {
            anchors.fill: parent
            enabled: tileRoot.available
            cursorShape: Qt.PointingHandCursor
            onClicked: tileRoot.activated()
        }
        IslandIcon {
            x: 12
            y: 12
            name: tileRoot.icon
            size: 20
            tintColor: tileRoot.on ? Theme.accent : Theme.text
        }
        Rectangle {
            visible: tileRoot.steps === null
            anchors.right: parent.right
            anchors.rightMargin: 12
            y: 16
            width: 22
            height: 12
            radius: 6
            color: tileRoot.on ? Theme.accent : Theme.v_track
            Rectangle {
                x: tileRoot.on ? parent.width - width - 1 : 1
                y: 1
                width: 10
                height: 10
                radius: 5
                color: "#ffffff"
            }
        }
        Row {
            visible: tileRoot.steps !== null
            anchors.right: parent.right
            anchors.rightMargin: 12
            y: 13
            spacing: 4
            Repeater {
                model: tileRoot.steps || []
                delegate: Rectangle {
                    required property string modelData
                    width: 6
                    height: 15
                    radius: 3
                    color: modelData === tileRoot.current ? Theme.accent : Qt.alpha(Theme.text, 0.28)
                }
            }
        }
        Text {
            x: 12
            y: 42
            width: parent.width - 24
            text: tileRoot.title
            elide: Text.ElideRight
            color: Theme.text
            font.family: Theme.font_family
            font.pixelSize: 12
            font.weight: Font.DemiBold
        }
        Text {
            x: 12
            y: 62
            width: parent.width - 24
            text: tileRoot.available ? (tileRoot.pending ? "Pending · " : "") + tileRoot.stateText : tileRoot.detail
            elide: Text.ElideRight
            color: tileRoot.pending ? root.amber : Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 11
        }
    }

    AppScroll {
        id: body
        anchors.fill: parent
        maxHeight: 440
        ServiceNotice {
            width: parent.width
            visible: !root.t
            icon: "controls"
            reason: "Quick toggles disabled or awaiting snapshot"
        }
        Row {
            visible: root.t !== null
            width: parent.width
            spacing: 10
            readonly property real cell: (width - spacing * 2) / 3
            Tile {
                width: parent.cell
                icon: "moon"
                title: "Do Not Disturb"
                available: root.t ? root.t.available : false
                detail: root.t ? root.t.detail : ""
                on: root.t ? root.t.dnd : false
                stateText: root.t ? root.onOff(root.t.dnd) : ""
                onActivated: root.toggle({ type: "dnd", on: !root.t.dnd })
            }
            Tile {
                width: parent.cell
                icon: "mic"
                title: "Mic mute"
                available: root.t ? root.t.micAvailable && root.t.micMuted !== null : false
                detail: root.t ? root.t.micDetail : ""
                on: root.t ? root.t.micMuted === true : false
                pending: root.t ? root.t.micRequest !== null : false
                stateText: root.t ? root.onOff(root.t.micMuted) : ""
                onActivated: root.toggle({ type: "micMute", muted: !root.t.micMuted })
            }
            Tile {
                width: parent.cell
                icon: "power"
                title: "Power profile"
                available: root.t ? root.t.powerAvailable && root.t.powerChoices.length > 0 : false
                detail: root.t ? root.t.powerDetail : ""
                steps: root.t ? root.t.powerChoices : []
                current: root.t && root.t.powerProfile ? root.t.powerProfile : ""
                pending: root.t ? root.t.powerRequest !== null : false
                stateText: root.t ? (root.t.powerProfile || "Unknown") : ""
                onActivated: root.toggle({ type: "cycleProfile" })
            }
        }
        Column {
            visible: root.t && root.t.powerAvailable && (root.t.degraded || root.t.heldBy.length > 0)
            width: parent.width
            spacing: 2
            Text {
                visible: root.t && root.t.degraded
                text: root.t && root.t.degraded ? root.t.degraded : ""
                color: root.amber
                font.family: Theme.font_family
                font.pixelSize: 11
            }
            Repeater {
                model: root.t ? root.t.heldBy : []
                delegate: Text {
                    required property string modelData
                    text: modelData
                    color: Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 11
                }
            }
        }

        // Caffeine (keep awake)
        AppCard {
            visible: root.s !== null
            width: parent.width
            title: "Caffeine"
            ServiceNotice {
                width: parent.width
                visible: root.s && !root.s.keepAwake.available
                icon: "coffee"
                reason: root.s ? root.s.keepAwake.detail : ""
            }
            Column {
                width: parent.width
                spacing: 10
                visible: root.s && root.s.keepAwake.available
                Text {
                    text: root.s ? root.onOff(root.s.keepAwake.on) + (root.s.keepAwake.remainingMs !== null ? " · " + Math.ceil(root.s.keepAwake.remainingMs / 60000) + " min left" : "") : ""
                    color: Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 12
                }
                Select {
                    width: parent.width
                    placeholder: "Choose duration…"
                    current: null
                    options: [{ value: "1800000", label: "30 minutes" }, { value: "3600000", label: "1 hour" }, { value: "7200000", label: "2 hours" }, { value: "untilOff", label: "Until turned off" }, { value: "off", label: "Turn off" }]
                    onPicked: v => root.tile({ type: "keepAwake", on: v !== "off", durationMs: v === "untilOff" || v === "off" ? null : Number(v) })
                }
            }
        }

        // Audio output
        AppCard {
            visible: root.s !== null
            width: parent.width
            title: "Audio output"
            ServiceNotice {
                width: parent.width
                visible: root.s && !root.s.output.available
                icon: "volume"
                reason: root.s ? root.s.output.detail : ""
            }
            Select {
                visible: root.s && root.s.output.available
                width: parent.width
                placeholder: "Unknown default output"
                current: root.s ? root.s.output.current : null
                options: root.s && root.s.output.available ? root.s.output.choices.map(c => ({ value: c.name, label: c.description + (c.muted ? " · muted" : "") })) : []
                onPicked: v => root.tile({ type: "output", name: v })
            }
        }

        // Network & Tailscale (read only)
        AppCard {
            visible: root.s !== null
            width: parent.width
            title: "Network & Tailscale · read only"
            gap: 6
            ServiceNotice {
                width: parent.width
                visible: root.s && !root.s.network.available
                icon: "network"
                reason: root.s ? root.s.network.detail : ""
            }
            Text {
                visible: root.s && root.s.network.available
                width: parent.width
                wrapMode: Text.Wrap
                text: root.s ? (root.s.network.kind || "Unknown") + " · " + (root.s.network.state || "Unknown") + " · " + (root.s.network.connectivity || "Unknown") + " connectivity" : ""
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: 12
            }
            ServiceNotice {
                width: parent.width
                visible: root.s && !root.s.tailscale.available
                icon: "network"
                reason: root.s ? root.s.tailscale.detail : ""
            }
            Text {
                visible: root.s && root.s.tailscale.available
                width: parent.width
                wrapMode: Text.Wrap
                text: root.s ? "Tailscale · " + (root.s.tailscale.backend || "Unknown") + " · " + (root.s.tailscale.selfName || "Unknown device") + " · " + (root.s.tailscale.onlineCount === null ? "Unknown" : root.s.tailscale.onlineCount) + " online" : ""
                color: Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: 12
            }
            Repeater {
                model: root.s && root.s.tailscale.available ? root.s.tailscale.peers.slice().sort((a, b) => (Number(b.online === true) - Number(a.online === true)) || a.hostName.localeCompare(b.hostName)) : []
                delegate: Row {
                    id: peer
                    required property var modelData
                    spacing: 8
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 8
                        height: 8
                        radius: 4
                        color: peer.modelData.online === true ? "#30d158" : Theme.v_track
                    }
                    Text {
                        text: peer.modelData.hostName + "  " + (peer.modelData.os || "Unknown OS")
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 11
                    }
                    Text {
                        text: peer.modelData.online === true ? "Online" : "Offline"
                        color: Theme.text_hint
                        font.family: Theme.font_family
                        font.pixelSize: 11
                    }
                }
            }
        }

        // Hermes voice
        AppCard {
            visible: root.s !== null
            width: parent.width
            title: "Hermes voice"
            ServiceNotice {
                width: parent.width
                visible: root.s && !root.s.voice.available
                icon: "spark"
                reason: root.s ? root.s.voice.detail : ""
            }
            Select {
                visible: root.s && root.s.voice.available
                width: parent.width
                placeholder: root.s && root.s.voice.active ? root.s.voice.active : "Unknown voice"
                current: root.s ? root.s.voice.active : null
                options: root.s && root.s.voice.available ? root.s.voice.choices.map(n => ({ value: n, label: n })) : []
                onPicked: v => root.tile({ type: "voice", name: v })
            }
        }
        ServiceNotice {
            width: parent.width
            visible: !root.s
            icon: "controls"
            reason: "System tiles disabled or awaiting snapshot"
        }
    }
}
