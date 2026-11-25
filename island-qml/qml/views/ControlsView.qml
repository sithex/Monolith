pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Controls (ControlsApp.tsx, workshop-apps.css:159-174, workshop.css:19): DND / mic mute / power-profile tiles,
// Caffeine duration, audio output, network + Tailscale (read only), Hermes voice. toggles_command /
// tiles_command ops. Geometry comes from the Tauri DOM: tiles 99.1 high, cards 14 padding, 12 gaps, centred
// select-label (label above a content-sized dropdown pill).
Item {
    id: root
    required property var viewData
    readonly property var t: viewData.toggles
    readonly property var s: viewData.tiles
    readonly property color amber: Theme.is_light ? "#9a6700" : "#ffb000"
    readonly property color onAccent: Qt.color(Theme.accent).hslLightness > 0.55 ? "#111111" : "#ffffff"
    property bool tsOpen: false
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
    // formatters.ts relativeTime for a Tailscale peer (epoch ms or ISO date)
    function ago(ts) {
        const at = typeof ts === "string" ? Date.parse(ts) : ts;
        if (typeof at !== "number" || !isFinite(at) || at < 0)
            return "Unknown";
        const sec = Math.max(0, Date.now() - at) / 1000;
        if (sec < 60)
            return "just now";
        if (sec < 3600)
            return Math.floor(sec / 60) + " min ago";
        if (sec < 86400)
            return Math.floor(sec / 3600) + " hr ago";
        return Math.floor(sec / 86400) + " days ago";
    }

    // .card (workshop.css:19 + surface.css): glass slab, 16 radius, 14 padding, h3 title row + 10 gap.
    component CCard: Rectangle {
        id: card
        default property alias content: inner.data
        property string icon
        property string title
        property bool pill: false
        readonly property real hairline: 1 / Math.max(1, Screen.devicePixelRatio)
        implicitHeight: 30 + head.height + 10 + inner.implicitHeight
        radius: 16
        color: Theme.translucent ? (Theme.is_light ? Qt.alpha(Theme.text, 0.06) : Qt.rgba(1, 1, 1, 0.06)) : Theme.v_fill
        border.width: hairline
        border.color: Theme.translucent ? (Theme.is_light ? Qt.alpha(Theme.text, 0.08) : Qt.rgba(1, 1, 1, 0.08)) : Theme.v_stroke
        Item {
            id: head
            x: 15
            y: 15
            width: parent.width - 30
            height: card.pill ? 22.5 : 19.5
            IslandIcon {
                anchors.verticalCenter: parent.verticalCenter
                name: card.icon
                size: 17
                tintColor: Theme.text
            }
            Text {
                x: 25
                anchors.verticalCenter: parent.verticalCenter
                text: card.title
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: 13
                font.weight: Font.DemiBold
                lineHeightMode: Text.FixedHeight
                lineHeight: 19.5
            }
            Rectangle {
                visible: card.pill
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: pillText.implicitWidth + 18
                height: 22.5
                radius: 10
                color: "transparent"
                border.width: 1
                border.color: Theme.border
                Text {
                    id: pillText
                    anchors.centerIn: parent
                    text: "Read only"
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }
            }
        }
        Column {
            id: inner
            x: 15
            y: 15 + head.height + 10
            width: parent.width - 30
            spacing: 0
        }
    }
    // The label above a content-sized dropdown, both centred (.select-label).
    component SelectBlock: Column {
        id: sb
        property string label
        property alias placeholder: sel.placeholder
        property alias current: sel.current
        property alias options: sel.options
        property alias icon: sel.icon
        signal picked(string value)
        width: parent.width
        spacing: 10
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: sb.label
            color: Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 13
            lineHeightMode: Text.FixedHeight
            lineHeight: 19.5
        }
        Item {
            width: parent.width
            height: sel.implicitHeight
            Select {
                id: sel
                fit: true
                x: (parent.width - width) / 2
                width: implicitWidth
                onPicked: v => sb.picked(v)
            }
        }
    }
    // The 11px/16.5 status line under a title (p.muted / p.pending-label / p.warning).
    component Sub: Text {
        font.family: Theme.font_family
        font.pixelSize: 11
        lineHeightMode: Text.FixedHeight
        lineHeight: 16.5
        color: Theme.text_hint
    }

    // A toggle tile: .toggle-card (12 padding, 4 gap) holding the .tile-action button grid and the state line.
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
        implicitHeight: 99.1
        radius: 16
        color: Theme.translucent ? (Theme.is_light ? Qt.alpha(Theme.text, 0.06) : Qt.rgba(1, 1, 1, 0.06)) : Theme.v_fill
        border.width: 1 / Math.max(1, Screen.devicePixelRatio)
        border.color: Theme.translucent ? (Theme.is_light ? Qt.alpha(Theme.text, 0.08) : Qt.rgba(1, 1, 1, 0.08)) : Theme.v_stroke
        Rectangle {
            id: btn
            x: 13
            y: 13
            width: parent.width - 26
            height: 46.6
            radius: 6
            opacity: tileRoot.available ? 1 : 0.4
            scale: bArea.pressed && tileRoot.available ? 0.98 : 1
            color: tileRoot.on && tileRoot.steps === null ? Qt.tint(Theme.surface, Qt.alpha(Theme.accent, 0.14)) : (bArea.containsMouse && tileRoot.available ? Theme.v_hover : Theme.v_fill_hi)
            IslandIcon {
                x: 1
                y: 1
                name: tileRoot.icon
                size: 21
                tintColor: tileRoot.on && tileRoot.steps === null ? Theme.accent : Theme.text
            }
            Text {
                x: 1
                y: 30
                width: parent.width - 2
                text: tileRoot.title
                elide: Text.ElideRight
                color: tileRoot.on && tileRoot.steps === null ? Theme.accent : Theme.text
                font.family: Theme.font_family
                font.pixelSize: 13
                font.weight: Font.DemiBold
                lineHeightMode: Text.FixedHeight
                lineHeight: 15.6
            }
            // .toggle-indicator 27x15
            Rectangle {
                visible: tileRoot.steps === null
                x: parent.width - 28
                y: 4
                width: 27
                height: 15
                radius: 7.5
                color: tileRoot.on ? Theme.accent : Theme.border
                Rectangle {
                    x: tileRoot.on ? 15 : 3
                    y: 3
                    width: 9
                    height: 9
                    radius: 4.5
                    color: tileRoot.on ? root.onAccent : Theme.text
                    Behavior on x {
                        enabled: !Theme.reduce_motion
                        NumberAnimation {
                            duration: 150
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
                        }
                    }
                }
            }
            // .power-steps: one 6x15 pip per profile, the current one lit
            Row {
                visible: tileRoot.steps !== null
                x: parent.width - 1 - width
                y: 4
                spacing: 4
                Repeater {
                    model: tileRoot.steps || []
                    delegate: Rectangle {
                        required property string modelData
                        width: 6
                        height: 15
                        radius: 6
                        color: modelData === tileRoot.current ? Theme.accent : Qt.alpha(Theme.text, 0.28)
                    }
                }
            }
            MouseArea {
                id: bArea
                anchors.fill: parent
                enabled: tileRoot.available
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: tileRoot.activated()
            }
        }
        Text {
            x: 13
            y: 69.6
            width: parent.width - 26
            text: tileRoot.available ? (tileRoot.pending ? "Pending · " : "") + tileRoot.stateText : tileRoot.detail
            elide: Text.ElideRight
            color: tileRoot.pending ? root.amber : Theme.text_hint
            font.family: Theme.font_family
            font.pixelSize: 11
            lineHeightMode: Text.FixedHeight
            lineHeight: 16.5
        }
    }

    AppScroll {
        id: body
        anchors.fill: parent
        maxHeight: 542
        spacing: 12
        ServiceNotice {
            width: parent.width
            visible: !root.t
            icon: "controls"
            reason: "Quick toggles disabled or awaiting snapshot"
        }
        Row {
            visible: root.t !== null
            width: parent.width
            spacing: 12
            readonly property real cell: (width - spacing * 2) / 3
            Tile {
                width: parent.cell
                icon: "moon"
                title: "Do Not Disturb"
                available: root.t ? root.t.available && root.t.dnd !== null : false
                detail: root.t ? root.t.detail : ""
                on: root.t ? root.t.dnd === true : false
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
            Sub {
                visible: root.t && root.t.degraded
                text: root.t && root.t.degraded ? root.t.degraded : ""
                color: root.amber
            }
            Repeater {
                model: root.t ? root.t.heldBy : []
                delegate: Sub {
                    required property string modelData
                    text: modelData
                }
            }
        }

        // Caffeine (keep awake)
        CCard {
            visible: root.s !== null && root.s.keepAwake !== null
            width: parent.width
            icon: "coffee"
            title: "Caffeine"
            ServiceNotice {
                width: parent.width
                visible: root.s && !root.s.keepAwake.available
                icon: "coffee"
                reason: root.s ? root.s.keepAwake.detail : ""
            }
            Column {
                width: parent.width
                visible: root.s && root.s.keepAwake.available
                spacing: 0
                // p.muted at the 14px/21 body size
                Text {
                    width: parent.width
                    text: root.s ? root.onOff(root.s.keepAwake.on) + (root.s.keepAwake.remainingMs !== null ? " · " + Math.ceil(root.s.keepAwake.remainingMs / 60000) + " min left" : "") : ""
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 14
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 21
                }
                SelectBlock {
                    label: "Duration"
                    placeholder: "Choose…"
                    current: null
                    options: [{ value: "1800000", label: "30 minutes" }, { value: "3600000", label: "1 hour" }, { value: "7200000", label: "2 hours" }, { value: "untilOff", label: "Until turned off" }, { value: "off", label: "Turn off" }]
                    onPicked: v => root.tile({ type: "keepAwake", on: v !== "off", durationMs: v === "untilOff" || v === "off" ? null : Number(v) })
                }
            }
        }

        // Audio output
        CCard {
            visible: root.s !== null
            width: parent.width
            icon: "volume"
            title: "Audio output"
            ServiceNotice {
                width: parent.width
                visible: root.s && !root.s.output.available
                icon: "controls"
                reason: root.s ? root.s.output.detail : ""
            }
            SelectBlock {
                visible: root.s && root.s.output.available
                label: "Output device"
                placeholder: "Unknown default output"
                current: root.s ? root.s.output.current : null
                options: root.s && root.s.output.available ? root.s.output.choices.map(c => ({ value: c.name, label: c.description + (c.muted ? " · muted" : "") })) : []
                onPicked: v => root.tile({ type: "output", name: v })
            }
        }

        // Network & Tailscale (read only)
        CCard {
            visible: root.s !== null
            width: parent.width
            icon: "network"
            title: "Network & Tailscale"
            pill: true
            ServiceNotice {
                width: parent.width
                visible: root.s && !root.s.network.available
                icon: "controls"
                reason: root.s ? root.s.network.detail : ""
            }
            Sub {
                width: parent.width
                visible: root.s && root.s.network.available
                wrapMode: Text.Wrap
                text: root.s ? (root.s.network.kind || "Unknown") + " · " + (root.s.network.state || "Unknown") + " · " + (root.s.network.connectivity || "Unknown") + " connectivity" : ""
                color: Theme.text
            }
            ServiceNotice {
                width: parent.width
                visible: root.s && !root.s.tailscale.available
                icon: "controls"
                reason: root.s ? root.s.tailscale.detail : ""
            }
            // <details>: a 28px summary row (8px above) that opens the peer list
            Column {
                visible: root.s && root.s.tailscale.available
                width: parent.width
                Item {
                    width: 1
                    height: 8
                }
                Item {
                    width: parent.width
                    height: 28
                    Sub {
                        anchors.left: parent.left
                        anchors.right: chev.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        wrapMode: Text.Wrap
                        text: root.s ? "Tailscale · " + (root.s.tailscale.backend || "Unknown") + " · " + (root.s.tailscale.selfName || "Unknown device") + " · " + (root.s.tailscale.onlineCount === null ? "Unknown" : root.s.tailscale.onlineCount) + " online" : ""
                    }
                    Text {
                        id: chev
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "›"
                        color: Theme.text_hint
                        font.family: Theme.font_family
                        font.pixelSize: 15
                        rotation: root.tsOpen ? 90 : 0
                        Behavior on rotation {
                            enabled: !Theme.reduce_motion
                            NumberAnimation {
                                duration: 150
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.tsOpen = !root.tsOpen
                    }
                }
                Column {
                    visible: root.tsOpen
                    width: parent.width
                    Item {
                        width: 1
                        height: 10
                    }
                    Repeater {
                        model: root.s && root.s.tailscale.available ? root.s.tailscale.peers.slice().sort((a, b) => (Number(b.online === true) - Number(a.online === true)) || a.hostName.localeCompare(b.hostName)) : []
                        delegate: Item {
                            id: peer
                            required property var modelData
                            width: parent.width
                            height: 50
                            Rectangle {
                                width: parent.width
                                height: 1
                                color: Theme.border
                            }
                            Rectangle {
                                y: 22
                                width: 6
                                height: 6
                                radius: 3
                                color: peer.modelData.online === true ? Theme.text : Theme.text_hint
                            }
                            Column {
                                x: 14
                                y: 9
                                Sub {
                                    text: peer.modelData.hostName
                                }
                                Sub {
                                    text: peer.modelData.os || "Unknown OS"
                                }
                            }
                            Sub {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                text: peer.modelData.online === true ? "Online" : (peer.modelData.online === false ? "Offline · Last seen: " + root.ago(peer.modelData.lastSeen) : "Online status unknown · Last seen: " + root.ago(peer.modelData.lastSeen))
                            }
                        }
                    }
                }
            }
        }

        // Hermes voice
        CCard {
            visible: root.s !== null
            width: parent.width
            icon: "spark"
            title: "Hermes voice"
            ServiceNotice {
                width: parent.width
                visible: root.s && !root.s.voice.available
                icon: "controls"
                reason: root.s ? root.s.voice.detail : ""
            }
            SelectBlock {
                visible: root.s && root.s.voice.available
                label: "Saved voice"
                icon: "mic"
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
