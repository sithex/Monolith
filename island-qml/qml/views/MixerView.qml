pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Volume mixer (VolumeMixer.tsx): output select, master fader, one fader per playing app.
// mixer_command ops: sinkVolume/sinkMute (by sink name), streamVolume/streamMute (by stream index), defaultSink.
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
    implicitHeight: body.implicitHeight

    function send(opObj, key) {
        viewData.applyOp("mixer_command", opObj, "mixer", key || null);
    }

    AppScroll {
        id: body
        anchors.fill: parent
        maxHeight: 420
        AppCard {
            width: parent.width
            title: "Volume mixer"
            ServiceNotice {
                width: parent.width
                visible: !root.m || !root.m.available
                icon: "volume"
                reason: root.m ? (root.m.detail || "Service unavailable") : "Waiting for the audio service…"
            }
            Row {
                visible: root.m && root.m.available
                width: parent.width
                spacing: 10
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Output"
                    color: Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 12
                }
                Select {
                    width: parent.width - 60
                    placeholder: "Unknown output"
                    current: root.m ? root.m.defaultSink : null
                    options: root.m && root.m.available ? root.m.sinks.map(s => ({ value: s.name, label: s.description })) : []
                    onPicked: v => root.send({ type: "defaultSink", name: v })
                }
            }
            Flickable {
                visible: root.m && root.m.available
                width: parent.width
                height: 218
                contentWidth: strip.implicitWidth
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.HorizontalFlick
                Row {
                    id: strip
                    spacing: 6
                    Strip {
                        visible: root.master !== null
                        sink: root.master
                        label: "Output"
                    }
                    Text {
                        visible: root.master === null && root.m && root.m.available
                        text: "Master volume unavailable"
                        color: Theme.text_hint
                        font.family: Theme.font_family
                        font.pixelSize: 12
                    }
                    Rectangle {
                        width: 1
                        height: 200
                        color: Theme.v_stroke
                    }
                    Repeater {
                        model: root.m && root.m.available ? root.m.streams : []
                        delegate: Strip {
                            required property var modelData
                            stream: modelData
                            label: modelData.appName
                        }
                    }
                    Text {
                        visible: root.m && root.m.available && root.m.streams.length === 0
                        anchors.verticalCenter: parent.verticalCenter
                        leftPadding: 12
                        text: "No apps playing"
                        color: Theme.text_hint
                        font.family: Theme.font_family
                        font.pixelSize: 12
                    }
                }
            }
        }
    }

    // One mixer column: name, fader, percent, mute. Exactly one of sink / stream is set.
    component Strip: Column {
            id: c
            property var sink: null
            property var stream: null
            property string label
            readonly property var ch: sink || stream
            readonly property real vol: ch && ch.volumePercent !== null ? ch.volumePercent : -1
            width: 84
            spacing: 6
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: c.label
                elide: Text.ElideRight
                color: Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: 11
            }
            Fader {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: c.vol >= 0
                height: 144
                value: Math.min(100, Math.max(0, c.vol))
                muted: c.ch ? c.ch.muted : false
                onCommit: v => root.send(c.sink ? { type: "sinkVolume", name: c.sink.name, percent: v } : { type: "streamVolume", index: c.stream.index, percent: v }, c.sink ? "sink:" + c.sink.name : "stream:" + c.stream.index)
            }
            Text {
                visible: c.vol < 0
                width: parent.width
                height: 144
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: "Unknown"
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 12
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: c.vol < 0 ? "—" : Math.round(c.vol) + "%"
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: 12
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 30
                height: 22
                radius: 6
                color: muteArea.containsMouse ? Theme.v_hover : "transparent"
                IslandIcon {
                    anchors.centerIn: parent
                    name: c.ch && c.ch.muted ? "volumeOff" : "volume"
                    size: 16
                    tintColor: Theme.text_secondary
                }
                MouseArea {
                    id: muteArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.send(c.sink ? { type: "sinkMute", name: c.sink.name, muted: !c.sink.muted } : { type: "streamMute", index: c.stream.index, muted: !c.stream.muted })
                }
            }
    }
}
