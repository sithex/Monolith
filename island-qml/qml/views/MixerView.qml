pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import com.monolith.island 1.0

// Volume mixer (VolumeMixer.tsx, surface.css "Mixer: vertical faders"): output select, master fader, one fader
// per playing app. mixer_command ops: sinkVolume/sinkMute (by sink name), streamVolume/streamMute (by stream
// index), defaultSink.
Item {
    id: root
    required property var viewData
    readonly property var m: viewData.mixer
    readonly property var master: {
        if (!m || !m.available)
            return null;
        for (const s of m.sinks) {
            if (s.name === m.defaultSink)
                return s;
        }
        return null;
    }
    // data-fit-width: the strip's minimum child extent, not its stretched column widths.
    readonly property real stripChrome: 2 * card.padding + 2 * strip.spacing + 1 // divider
    readonly property real naturalStripWidth: m?.available ? stripChrome
        + (master ? 72 : unavailableMaster.implicitWidth)
        + (strip.n > 0 ? strip.n * 96 + (strip.n - 1) * strip.spacing : emptyStrip.implicitWidth) : 0
    implicitHeight: body.implicitHeight

    function send(opObj, key, sticky) {
        viewData.applyOp("mixer_command", opObj, "mixer", key || null, !!sticky);
    }

    AppScroll {
        id: body
        anchors.fill: parent
        AppCard {
            id: card
            width: parent.width
            title: "Volume mixer"
            ServiceNotice {
                width: parent.width
                visible: !root.m || !root.m.available
                icon: "volume"
                reason: root.m ? (root.m.detail || "Service unavailable") : "Waiting for the audio service…"
            }
            // .mixer: column, gap 12
            Column {
                id: mixer
                visible: root.m && root.m.available
                width: parent.width
                spacing: 12
                // .select-label: stacked and centred, gap 10
                Column {
                    width: parent.width
                    spacing: 10
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "Output"
                        color: Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 13
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 19.5
                    }
                    Select {
                        id: outSelect
                        fit: true
                        anchors.horizontalCenter: parent.horizontalCenter
                        placeholder: "Unknown output"
                        current: root.m ? root.m.defaultSink : null
                        options: root.m && root.m.available ? root.m.sinks.map(s => ({ value: s.name, label: s.description })) : []
                        onPicked: v => root.send({ type: "defaultSink", name: v })
                    }
                }
                // .mixer-strip: gap 10, 4px bottom padding; columns share the leftover width (min 96)
                Flickable {
                    width: parent.width
                    height: 272
                    contentWidth: Math.max(width, strip.implicitWidth)
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    flickableDirection: Flickable.HorizontalFlick
                    Row {
                        id: strip
                        spacing: 10
                        readonly property int n: root.m && root.m.available ? root.m.streams.length : 0
                        readonly property real colW: n > 0 ? Math.max(96, (mixer.width - 93 - (n - 1) * 10) / n) : 0
                        Strip {
                            visible: root.master !== null
                            sink: root.master
                            label: "Output"
                            isMaster: true
                            width: 72
                        }
                        Text {
                            id: unavailableMaster
                            visible: root.master === null && root.m && root.m.available
                            text: "Master volume unavailable"
                            color: Theme.text_hint
                            font.family: Theme.font_family
                            font.pixelSize: 13
                        }
                        Rectangle {
                            y: 8
                            width: 1
                            height: 252
                            color: Theme.is_light ? Qt.alpha(Theme.text, 0.12) : Qt.rgba(1, 1, 1, 0.12)
                        }
                        // Keyed by stream index: a mixer event replaces the array, but strips that remain keep
                        // their delegate (and any fader being dragged); only added/removed apps are created/destroyed.
                        KeyedModel {
                            id: streamKeys
                        }
                        Connections {
                            target: root
                            function onMChanged() {
                                streamKeys.sync(root.m && root.m.available ? root.m.streams.map(s => s.index) : []);
                            }
                        }
                        Component.onCompleted: streamKeys.sync(root.m && root.m.available ? root.m.streams.map(s => s.index) : [])
                        Repeater {
                            model: streamKeys
                            delegate: Strip {
                                id: streamStrip
                                required property int key
                                readonly property var live: {
                                    const list = root.m && root.m.available ? root.m.streams : [];
                                    for (let i = 0; i < list.length; ++i) {
                                        if (list[i].index === key)
                                            return list[i];
                                    }
                                    return null;
                                }
                                stream: live
                                label: live ? live.appName : ""
                                width: strip.colW
                            }
                        }
                        Text {
                            id: emptyStrip
                            visible: root.m && root.m.available && root.m.streams.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            leftPadding: 12
                            text: "No apps playing"
                            color: Theme.text_hint
                            font.family: Theme.font_family
                            font.pixelSize: 13
                        }
                    }
                }
            }
        }
    }

    // .fader-col: name (min 32), fader 160, percent 20, mute 32, gap 8. Exactly one of sink / stream is set.
    component Strip: Column {
        id: c
        property var sink: null
        property var stream: null
        property string label
        property bool isMaster: false
        readonly property var ch: sink || stream
        readonly property real vol: ch && ch.volumePercent !== null && ch.volumePercent !== undefined ? ch.volumePercent : -1
        spacing: 8
        height: 268
        Item {
            width: parent.width
            height: 32
            Row {
                anchors.centerIn: parent
                spacing: 6
                Image {
                    id: appIcon
                    anchors.verticalCenter: parent.verticalCenter
                    width: 15
                    height: 15
                    visible: !c.isMaster && !!c.stream && !!c.stream.iconPng && status === Image.Ready
                    source: !c.isMaster && c.stream && c.stream.iconPng ? c.stream.iconPng : ""
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                }
                IslandIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !appIcon.visible
                    name: c.isMaster ? "volume" : "music"
                    size: 15
                    tintColor: Theme.text_secondary
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, c.width - 21)
                    text: c.label
                    elide: Text.ElideRight
                    color: Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 16.5
                }
            }
        }
        Fader {
            id: fader
            anchors.horizontalCenter: parent.horizontalCenter
            visible: c.vol >= 0
            value: Math.min(100, Math.max(0, c.vol))
            muted: c.ch ? c.ch.muted : false
            onCommit: (v, isFinal) => root.send(c.sink ? { type: "sinkVolume", name: c.sink.name, percent: v } : { type: "streamVolume", index: c.stream.index, percent: v }, c.sink ? "sink:" + c.sink.name : "stream:" + c.stream.index, isFinal)
        }
        Text {
            visible: c.vol < 0
            width: parent.width
            height: 160
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: "Unknown"
            color: Theme.text_hint
            font.family: Theme.font_family
            font.pixelSize: 13
        }
        Text {
            width: parent.width
            height: 20
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: c.vol < 0 ? "—" : Math.round(fader.draft) + "%"
            color: Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 13
            font.weight: Font.DemiBold
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 32
            height: 32
            radius: 6
            id: muteBox
            readonly property bool muted: c.ch ? c.ch.muted : false
            activeFocusOnTab: true
            color: muteArea.containsMouse ? Theme.v_hover : "transparent"
            scale: muteArea.pressed && !Theme.reduce_motion ? 0.97 : 1
            Behavior on scale {
                enabled: !Theme.reduce_motion
                NumberAnimation { duration: (muteArea.pressed ? 120 : 200) / Math.max(0.5, Math.min(2, Theme.animation_speed / 100)); easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
            }
            Behavior on color {
                enabled: !Theme.reduce_motion
                ColorAnimation { duration: 150 / Math.max(0.5, Math.min(2, Theme.animation_speed / 100)) }
            }
            ButtonFeedback {
                anchors.fill: parent
                down: muteArea.pressed
                keyboardFocus: muteBox.activeFocus
                corner: muteBox.radius
            }
            function toggleMute() {
                if (c.sink)
                    root.send({ type: "sinkMute", name: c.sink.name, muted: !c.sink.muted });
                else if (c.stream)
                    root.send({ type: "streamMute", index: c.stream.index, muted: !c.stream.muted });
            }
            Keys.onSpacePressed: e => { toggleMute(); e.accepted = true; }
            Keys.onReturnPressed: e => { toggleMute(); e.accepted = true; }
            Accessible.role: Accessible.Button
            Accessible.name: "Mute " + c.label
            Accessible.checked: muteBox.muted
            Shape {
                id: muteGlyph
                anchors.centerIn: parent
                width: 24
                height: 24
                scale: 15 / 24
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: muteBox.muted ? Theme.error : (muteArea.containsMouse ? Theme.text : Theme.text_secondary)
                    strokeWidth: 1.8
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    PathSvg {
                        path: muteBox.muted ? "M4 9h4l5-5v16l-5-5H4zM17 9l5 6m0-6-5 6" : "M4 9h4l5-5v16l-5-5H4zM17 8a6 6 0 0 1 0 8"
                    }
                }
            }
            MouseArea {
                id: muteArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: muteBox.toggleMute()
            }
        }
    }
}
