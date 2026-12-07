pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import com.monolith.island 1.0
import ".." as Views
import "." as Music

// ---- player column ----------------------------------------------------------------------------------------------
ColumnLayout {
    id: playerCol

    required property Views.MusicView view

    visible: playerCol.view.track !== null
    x: 0
    y: 0
    width: playerCol.view.playerW
    spacing: 14

    readonly property alias backdropComponent: artBox.backdropComponent

    // .track-header: a row (artwork + description), or a column when the lyrics stage sits beside it.
    GridLayout {
        Layout.fillWidth: true
        columns: playerCol.view.twoCol ? 1 : 2
        columnSpacing: 18
        rowSpacing: 12

        Music.MusicArtwork {
            id: artBox
            view: playerCol.view
        }

        // .track-description
        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            spacing: 0

            // .track-source: player name, activity bars, settings shortcuts (margin-left: auto)
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 12
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: playerCol.view.playerName(playerCol.view.track ? playerCol.view.track.player : "")
                        color: Theme.text_hint
                        font.family: Theme.font_family
                        font.pixelSize: 11
                    }
                    // .music-indicator: five 3 px bars, 23 x 18 box. Playing: each bar grows from the 3 px dot
                    // (240 ms ease-out) and oscillates (scaleY .2 -> .85 -> .4 -> 1, alternate, own period + offset).
                    Row {
                        id: indicator
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        height: 18
                        Repeater {
                            model: [
                                { d: 850, o: 0 },
                                { d: 670, o: 420 },
                                { d: 1010, o: 720 },
                                { d: 730, o: 180 },
                                { d: 930, o: 570 }
                            ]
                            delegate: Item {
                                id: bar
                                required property var modelData
                                width: 3
                                height: 18
                                readonly property bool on: playerCol.view.track !== null && playerCol.view.track.playing
                                // alternate cycle position 0..2 (negative CSS delay = start part-way through)
                                property real phase: modelData.o / modelData.d
                                readonly property real t: phase <= 1 ? phase : 2 - phase
                                // keyframes 0% .2, 35% .85, 65% .4, 100% 1 (ease-in-out between them)
                                function ease(u) {
                                    return u * u * (3 - 2 * u);
                                }
                                readonly property real kf: t < 0.35 ? 0.2 + 0.65 * ease(t / 0.35)
                                    : (t < 0.65 ? 0.85 - 0.45 * ease((t - 0.35) / 0.3) : 0.4 + 0.6 * ease((t - 0.65) / 0.35))
                                property real boxH: on ? 16 : 3
                                Behavior on boxH {
                                    enabled: !Theme.reduce_motion
                                    NumberAnimation { duration: 240; easing.type: Easing.OutQuad }
                                }
                                Item {
                                    anchors.centerIn: parent
                                    width: 3
                                    height: bar.boxH
                                    clip: true
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 3
                                        height: 16 * (Theme.reduce_motion ? 0.45 : bar.kf)
                                        radius: 2
                                        color: Theme.accent
                                    }
                                }
                                NumberAnimation on phase {
                                    running: bar.on && !Theme.reduce_motion && playerCol.view.visible
                                    from: bar.modelData.o / bar.modelData.d
                                    to: bar.modelData.o / bar.modelData.d + 2
                                    duration: bar.modelData.d * 2
                                    loops: Animation.Infinite
                                }
                            }
                        }
                    }
                }
                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Repeater {
                        model: [
                            { row: "lyricsEnabled", label: "Lyrics settings" },
                            { row: "equalizerEnabled", label: "Equalizer settings" }
                        ]
                        delegate: Rectangle {
                            id: gear
                            required property var modelData
                            width: 28
                            height: 28
                            radius: 6
                            activeFocusOnTab: true
                            color: gearMouse.containsMouse ? Theme.v_hover : "transparent"
                            scale: gearMouse.pressed && !Theme.reduce_motion ? 0.97 : 1
                            Behavior on scale {
                                enabled: !Theme.reduce_motion
                                NumberAnimation { duration: (gearMouse.pressed ? 120 : 200) / playerCol.view.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: playerCol.view.easeOut }
                            }
                            Views.ButtonFeedback {
                                anchors.fill: parent
                                down: gearMouse.pressed
                                keyboardFocus: gear.activeFocus
                                corner: gear.radius
                            }
                            Accessible.role: Accessible.Button
                            Accessible.name: modelData.label
                            function trigger() {
                                playerCol.view.openSetting(gear.modelData.row);
                                Shell.select_view("settings");
                            }
                            Keys.onSpacePressed: e => { trigger(); e.accepted = true; }
                            Keys.onReturnPressed: e => { trigger(); e.accepted = true; }
                            IslandIcon {
                                anchors.centerIn: parent
                                name: "settings"
                                size: 15
                                hovered: gearMouse.containsMouse
                                tintColor: gearMouse.containsMouse ? Theme.text : Theme.text_secondary
                            }
                            MouseArea {
                                id: gearMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: gear.trigger()
                            }
                            Views.InstantTooltip {
                                target: gear
                                text: gear.modelData.label
                                shown: (gearMouse.containsMouse || gear.activeFocus) && !gearMouse.pressed
                            }
                        }
                    }
                }
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: playerCol.view.stage ? 4 : 7
                Layout.bottomMargin: playerCol.view.stage ? 4 : 7
                text: playerCol.view.track ? (playerCol.view.track.title || "Unknown title") : ""
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: playerCol.view.stage ? 18 : 22
                font.weight: Font.DemiBold
                Layout.preferredHeight: lineCount * lineHeight
                lineHeightMode: Text.FixedHeight
                lineHeight: playerCol.view.stage ? 21.6 : 26.4  // media.css:6,47: CSS line-height 1.2 x font size (Qt's proportional mode scales the font's natural leading instead; a fixed mode still keeps the font's own first-line height, hence the explicit height)
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            }
            Text {
                Layout.fillWidth: true
                Layout.bottomMargin: 5 // p margin-bottom (media.css:7)
                text: playerCol.view.track ? (playerCol.view.track.artist || "Unknown artist") : ""
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: 14
                lineHeightMode: Text.FixedHeight
                lineHeight: 21
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            }
            // <small> sits on a 21 px line box (the 14 px paragraph strut): 4 px of leading above its 15 px box, 2 below.
            Text {
                Layout.fillWidth: true
                Layout.preferredHeight: lineCount * 15 + 6
                topPadding: 4
                text: playerCol.view.track ? playerCol.view.track.album : ""
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 11
                lineHeightMode: Text.FixedHeight
                lineHeight: 15
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            }
        }
    }

    // TrackProgress: <progress> 4 px (white .12 rail, accent fill), then the time row (tabular figures)
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 0
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 8
            visible: playerCol.view.prog.position >= 0 && playerCol.view.prog.length > 0
            Rectangle {
                y: 4
                width: parent.width
                height: 4
                radius: 2
                color: Theme.is_light ? Qt.alpha(Theme.text, 0.12) : Qt.rgba(1, 1, 1, 0.12)
                clip: true
                Rectangle {
                    width: playerCol.view.prog.position >= 0 && playerCol.view.prog.length > 0 ? parent.width * Math.min(1, playerCol.view.prog.position / playerCol.view.prog.length) : 0
                    height: parent.height
                    color: Theme.accent
                }
            }
        }
        Text {
            visible: !(playerCol.view.prog.position >= 0 && playerCol.view.prog.length > 0)
            text: "Position unavailable"
            color: Theme.text_hint
            font.family: Theme.font_family
            font.pixelSize: 14
            Layout.fillWidth: true
        }
        RowLayout {
            Layout.fillWidth: true
            Text {
                text: playerCol.view.prog.position < 0 ? "Unknown" : playerCol.view.fmt(playerCol.view.prog.position)
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 11
                font.features: ({ "tnum": 1 })
                lineHeightMode: Text.FixedHeight
                lineHeight: 16.5
            }
            Item { Layout.fillWidth: true }
            Text {
                text: playerCol.view.prog.length < 0 ? "Unknown" : playerCol.view.fmt(playerCol.view.prog.length)
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 11
                font.features: ({ "tnum": 1 })
                lineHeightMode: Text.FixedHeight
                lineHeight: 16.5
            }
        }
    }

    // .transport: skip 46 (glyph 25), main 58 (ink disc, glyph 28), gap 26 (18 beside the stage), padding 2 0
    Row {
        // media.css transport glyphs: 24-unit SVG paths filled with the button ink.
        component FillGlyph: Item {
            id: fg
            property string path
            property color tint: Theme.text
            property real glyphSize: 25
            property bool flip: false
            width: glyphSize
            height: glyphSize
            Shape {
                width: 24
                height: 24
                scale: fg.glyphSize / 24
                transformOrigin: Item.TopLeft
                preferredRendererType: Shape.CurveRenderer
                transform: Scale {
                    xScale: fg.flip ? -1 : 1
                    origin.x: 12
                }
                ShapePath {
                    fillColor: fg.tint
                    strokeColor: "transparent"
                    PathSvg { path: fg.path }
                }
            }
        }

        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: 2
        Layout.bottomMargin: 2
        spacing: playerCol.view.stage ? 18 : 26
        Repeater {
            model: [
                { cmd: "previous", big: false },
                { cmd: "playPause", big: true },
                { cmd: "next", big: false }
            ]
            delegate: Item {
                id: tbtn
                required property var modelData
                readonly property bool allowed: playerCol.view.track !== null && playerCol.view.track.canControl
                    && (modelData.cmd === "previous" ? playerCol.view.track.canGoPrevious !== false
                        : modelData.cmd === "next" ? playerCol.view.track.canGoNext !== false : true)
                width: modelData.big ? 58 : 48  // workshop-apps.css:101 min-width 48 on .transport button (46 tall)
                height: modelData.big ? 58 : 46
                activeFocusOnTab: allowed
                opacity: allowed ? 1 : 0.4
                scale: tmouse.pressed && allowed && !Theme.reduce_motion ? 0.97 : 1
                Behavior on scale {
                    enabled: !Theme.reduce_motion
                    NumberAnimation { duration: tmouse.pressed ? 120 / playerCol.view.sp : 200 / playerCol.view.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: playerCol.view.easeOut }
                }
                Views.ButtonFeedback {
                    anchors.fill: parent
                    down: tmouse.pressed && tbtn.allowed
                    keyboardFocus: tbtn.activeFocus
                    corner: tbtn.height / 2
                }
                Keys.onSpacePressed: e => { if (tbtn.allowed) { playerCol.view.media({ type: tbtn.modelData.cmd }); e.accepted = true; } }
                Keys.onReturnPressed: e => { if (tbtn.allowed) { playerCol.view.media({ type: tbtn.modelData.cmd }); e.accepted = true; } }
                Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    color: tbtn.modelData.big
                        ? (tmouse.containsMouse && tbtn.allowed ? Qt.tint(Theme.text, Qt.alpha(Theme.accent, 0.12)) : Theme.text)
                        : (tmouse.containsMouse && tbtn.allowed ? Theme.v_hover : "transparent")
                    Behavior on color {
                        enabled: !Theme.reduce_motion
                        ColorAnimation { duration: 150 / playerCol.view.sp }
                    }
                }
                FillGlyph {
                    anchors.centerIn: parent
                    visible: !tbtn.modelData.big
                    glyphSize: 25
                    path: "M2.5 6.6v10.8a.9.9 0 0 0 1.43.73L11 13.05v4.35a.9.9 0 0 0 1.43.73l7.6-5.4a.9.9 0 0 0 0-1.46l-7.6-5.4A.9.9 0 0 0 11 6.6v4.35L3.93 5.87A.9.9 0 0 0 2.5 6.6z"
                    flip: tbtn.modelData.cmd === "previous"
                }
                // Play and pause share the disc and cross-fade in place (opacity + scale .55, 200 ms ease-out).
                FillGlyph {
                    id: playGlyph
                    readonly property bool shown: !(playerCol.view.track && playerCol.view.track.playing)
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: 1
                    visible: tbtn.modelData.big
                    glyphSize: 28
                    tint: Theme.background
                    opacity: shown ? 1 : 0
                    scale: shown || Theme.reduce_motion ? 1 : 0.55
                    path: "M8.5 5.4v13.2a1 1 0 0 0 1.52.86l10.4-6.6a1 1 0 0 0 0-1.72l-10.4-6.6A1 1 0 0 0 8.5 5.4z"
                    Behavior on opacity {
                        NumberAnimation { duration: (Theme.reduce_motion ? 120 : 200) / playerCol.view.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: playerCol.view.easeOut }
                    }
                    Behavior on scale {
                        enabled: !Theme.reduce_motion
                        NumberAnimation { duration: 200 / playerCol.view.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: playerCol.view.easeOut }
                    }
                }
                FillGlyph {
                    id: pauseGlyph
                    readonly property bool shown: playerCol.view.track !== null && playerCol.view.track.playing
                    anchors.centerIn: parent
                    visible: tbtn.modelData.big
                    glyphSize: 28
                    tint: Theme.background
                    opacity: shown ? 1 : 0
                    scale: shown || Theme.reduce_motion ? 1 : 0.55
                    path: "M7.2 5h2.6c.66 0 1.2.54 1.2 1.2v11.6c0 .66-.54 1.2-1.2 1.2H7.2c-.66 0-1.2-.54-1.2-1.2V6.2C6 5.54 6.54 5 7.2 5zm7 0h2.6c.66 0 1.2.54 1.2 1.2v11.6c0 .66-.54 1.2-1.2 1.2h-2.6c-.66 0-1.2-.54-1.2-1.2V6.2c0-.66.54-1.2 1.2-1.2z"
                    Behavior on opacity {
                        NumberAnimation { duration: (Theme.reduce_motion ? 120 : 200) / playerCol.view.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: playerCol.view.easeOut }
                    }
                    Behavior on scale {
                        enabled: !Theme.reduce_motion
                        NumberAnimation { duration: 200 / playerCol.view.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: playerCol.view.easeOut }
                    }
                }
                Accessible.role: Accessible.Button
                Accessible.name: modelData.cmd === "playPause" ? (playerCol.view.track && playerCol.view.track.playing ? "Pause" : "Play") : (modelData.cmd === "next" ? "Next track" : "Previous track")
                MouseArea {
                    id: tmouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: tbtn.allowed
                    cursorShape: Qt.PointingHandCursor
                    onClicked: playerCol.view.media({ type: tbtn.modelData.cmd })
                }
            }
        }
    }

    // .player-volume: label, range (flex), percentage, lyrics toggle
    RowLayout {
        Layout.fillWidth: true
        spacing: 12
        Text {
            text: "Volume"
            color: Theme.text_hint
            font.family: Theme.font_family
            font.pixelSize: 13
        }
        Views.RangeBar {
            id: volRange
            Layout.fillWidth: true
            visible: playerCol.view.volume >= 0
            value: Math.max(0, playerCol.view.volume)
            onCommit: (v, isFinal) => {
                if (playerCol.view.mpris)
                    playerCol.view.media({ type: "volume", percent: Math.round(v) });
                else if (playerCol.view.stream)
                    playerCol.view.viewData.applyOp("mixer_command", { type: "streamVolume", index: playerCol.view.stream.index, percent: Math.round(v) }, "mixer", "stream:" + playerCol.view.stream.index, isFinal);
            }
        }
        Text {
            visible: playerCol.view.volume < 0
            Layout.fillWidth: true
            text: "Unavailable for this player"
            color: Theme.text_hint
            font.family: Theme.font_family
            font.pixelSize: 13
        }
        Text {
            // range.css:44-47 `.player-volume > small`: 9ch (63 px) right-aligned, body size, secondary text
            Layout.preferredWidth: 63
            horizontalAlignment: Text.AlignRight
            text: playerCol.view.volume < 0 ? "" : Math.round(playerCol.view.volume) + "%"
            color: Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 13
            font.features: ({ "tnum": 1 })
        }
        Rectangle {
            id: lyrBtn
            Layout.preferredWidth: 30
            Layout.preferredHeight: 30
            radius: 6
            activeFocusOnTab: true
            color: playerCol.view.showLyrics ? (Theme.is_light ? Qt.alpha(Theme.text, 0.12) : Qt.rgba(1, 1, 1, 0.12)) : (lyrMouse.containsMouse ? Theme.v_hover : "transparent")
            scale: lyrMouse.pressed && !Theme.reduce_motion ? 0.97 : 1
            Behavior on scale {
                enabled: !Theme.reduce_motion
                NumberAnimation { duration: (lyrMouse.pressed ? 120 : 200) / playerCol.view.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: playerCol.view.easeOut }
            }
            Behavior on color {
                enabled: !Theme.reduce_motion
                ColorAnimation { duration: 150 / playerCol.view.sp }
            }
            Views.ButtonFeedback {
                anchors.fill: parent
                down: lyrMouse.pressed
                keyboardFocus: lyrBtn.activeFocus
                corner: lyrBtn.radius
            }
            Keys.onSpacePressed: e => { playerCol.view.showLyrics = !playerCol.view.showLyrics; e.accepted = true; }
            Keys.onReturnPressed: e => { playerCol.view.showLyrics = !playerCol.view.showLyrics; e.accepted = true; }
            Accessible.role: Accessible.Button
            Accessible.name: playerCol.view.showLyrics ? "Hide lyrics" : "Show lyrics"
            Accessible.checked: playerCol.view.showLyrics
            IslandIcon {
                anchors.centerIn: parent
                name: "quote"
                size: 17
                hovered: lyrMouse.containsMouse
                tintColor: playerCol.view.showLyrics || lyrMouse.containsMouse ? Theme.text : Theme.text_secondary
            }
            MouseArea {
                id: lyrMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: playerCol.view.showLyrics = !playerCol.view.showLyrics
            }
            Views.InstantTooltip {
                target: lyrBtn
                text: "Lyrics"
                shown: (lyrMouse.containsMouse || lyrBtn.activeFocus) && !lyrMouse.pressed
            }
        }
    }

    // .np-lyrics-line: one quiet line when the track has no lyrics (replaces the stage)
    RowLayout {
        visible: playerCol.view.noteLine
        Layout.fillWidth: true
        spacing: 12
        Text {
            Layout.fillWidth: true
            text: playerCol.view.lyr.status === "loading" ? "Loading lyrics…" : playerCol.view.lyr.status === "instrumental" ? "Instrumental"
                : playerCol.view.lyr.status === "error" ? "Lyrics lookup failed. Turn lyrics off and on to retry." : "No lyrics found for this track"
            color: Theme.text_hint
            font.family: Theme.font_family
            font.pixelSize: 11
            wrapMode: Text.Wrap
        }
        Music.MusicTextButton {
            view: playerCol.view
            text: "Turn off"
            quiet: true
            onClicked: playerCol.view.setLyricsEnabled(false)
        }
    }
}
