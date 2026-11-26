pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import com.monolith.island 1.0

// Now playing (NowPlaying.tsx + media-progress.ts): artwork, title/artist/album, progress, transport,
// optional lyrics column. The Album scheme seed is sampled from the artwork and handed to Rust
// (Theme.set_album_seed) which derives the palette.
Item {
    id: root
    required property var viewData

    readonly property var track: viewData.media
    readonly property var lyrics: viewData.lyrics
    readonly property bool showLyricsStage: showLyrics && viewData.lyricsEnabled && lyrics && lyrics.lines && lyrics.lines.length > 0
    property real nowMs: Date.now()

    implicitHeight: track ? (showLyricsStage ? 190 : player.implicitHeight) : 150

    // player-name.ts friendlyPlayerName (the known-name table is a short list of the common players)
    function playerName(raw) {
        const id = raw.trim().replace(/\.instance\d+$/i, "");
        if (id === "")
            return "Player";
        const known = { spotify: "Spotify", firefox: "Firefox", vlc: "VLC", chromium: "Chromium", mpv: "mpv", strawberry: "Strawberry", elisa: "Elisa", amberol: "Amberol", rhythmbox: "Rhythmbox", youtubemusic: "YouTube Music" };
        const last = id.split(".").pop().toLowerCase();
        if (known[id.toLowerCase()] !== undefined)
            return known[id.toLowerCase()];
        if (known[last] !== undefined)
            return known[last];
        const words = (id.indexOf(".") >= 0 ? id.split(".").pop() : id).split(/[-_.\s]+/).filter(w => w !== "");
        if (words.length === 0)
            return "Player";
        return words.map(w => w.charAt(0).toUpperCase() + w.slice(1)).join(" ");
    }
    property bool showLyrics: viewData.lyricsEnabled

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

    // media-progress.ts: project the sample, never the previous rendered value.
    function progress(t, now) {
        if (!t)
            return { position: -1, length: -1 };
        const length = (t.durationMs !== null && t.durationMs > 0) ? t.durationMs : -1;
        if (t.positionMs === null || t.positionMs === undefined)
            return { position: -1, length: length };
        let pos = Math.max(0, t.positionMs);
        if (t.status === "stopped") {
            pos = 0;
        } else if (t.playing && t.status === "playing" && isFinite(t.sampledAtMs)) {
            const rate = (isFinite(t.rate) && t.rate > 0) ? t.rate : 1;
            pos += Math.max(0, now - t.sampledAtMs) * rate;
        }
        return { position: length < 0 ? pos : Math.min(length, pos), length: length };
    }
    readonly property var prog: progress(track, nowMs)
    // NowPlaying.tsx: the MPRIS volume when writable, else the one mixer stream that matches the player.
    readonly property var stream: {
        const m = viewData.mixer;
        if (!track || !m || !m.available)
            return null;
        const byPid = track.pid === null || track.pid === undefined ? [] : m.streams.filter(s => s.pid === track.pid);
        if (byPid.length === 1)
            return byPid[0];
        const names = [track.player.toLowerCase(), track.player.split(".")[0].toLowerCase()];
        const hit = m.streams.filter(s => names.indexOf(s.appName.toLowerCase()) >= 0);
        return hit.length === 1 ? hit[0] : null;
    }
    readonly property bool mpris: Boolean(track && track.volumeWritable && track.volumePercent !== null && track.volumePercent !== undefined)
    readonly property real volume: mpris ? track.volumePercent : (stream && stream.volumePercent !== null ? Math.min(100, Math.max(0, stream.volumePercent)) : -1)

    function fmt(ms) {
        const s = Math.max(0, Math.floor(ms / 1000));
        return Math.floor(s / 60) + ":" + (s % 60 < 10 ? "0" : "") + (s % 60);
    }
    function media(cmd) {
        viewData.call("media_control", { cmd: cmd });
    }

    Timer {
        interval: 500
        repeat: true
        running: root.visible && root.track !== null && root.track.playing
        onTriggered: root.nowMs = Date.now()
    }

    // Visibility hint so the backend only polls players while the page is open.
    Component.onCompleted: viewData.call("media_set_visible", { visible: true })
    Component.onDestruction: viewData.call("media_set_visible", { visible: false })

    // Artwork -> album seed. A 24x24 downsample is binned by hue; the most vivid dominant bin wins.
    Image {
        id: probe
        visible: false
        source: root.track && root.track.artUrl ? root.track.artUrl : ""
        sourceSize: Qt.size(24, 24)
        asynchronous: true
        onStatusChanged: if (status === Image.Ready) sampler.requestPaint()
    }
    Canvas {
        id: sampler
        visible: false
        width: 24
        height: 24
        onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, 24, 24);
            if (probe.status !== Image.Ready) {
                Theme.set_album_seed("");
                return;
            }
            ctx.drawImage(probe, 0, 0, 24, 24);
            const d = ctx.getImageData(0, 0, 24, 24).data;
            const bins = [];
            for (let b = 0; b < 12; ++b)
                bins.push({ w: 0, r: 0, g: 0, b: 0 });
            for (let i = 0; i < d.length; i += 4) {
                const r = d[i], g = d[i + 1], bl = d[i + 2], a = d[i + 3];
                if (a < 128)
                    continue;
                const mx = Math.max(r, g, bl), mn = Math.min(r, g, bl);
                const sat = mx === 0 ? 0 : (mx - mn) / mx;
                if (sat < 0.25 || mx < 40)
                    continue;
                let h;
                const dd = mx - mn;
                if (mx === r)
                    h = ((g - bl) / dd + 6) % 6;
                else if (mx === g)
                    h = (bl - r) / dd + 2;
                else
                    h = (r - g) / dd + 4;
                const bin = bins[Math.min(11, Math.floor(h * 2))];
                const wgt = sat * mx;
                bin.w += wgt;
                bin.r += r * wgt;
                bin.g += g * wgt;
                bin.b += bl * wgt;
            }
            let best = null;
            for (const b of bins)
                if (b.w > 0 && (!best || b.w > best.w))
                    best = b;
            if (!best) {
                Theme.set_album_seed("");
                return;
            }
            const hex = v => ("0" + Math.round(v / best.w).toString(16)).slice(-2);
            Theme.set_album_seed("#" + hex(best.r) + hex(best.g) + hex(best.b));
        }
    }

    // Empty state
    Column {
        visible: root.track === null
        anchors.centerIn: parent
        spacing: 8
        IslandIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            name: "music"
            size: 28
            tintColor: Theme.text_secondary
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Nothing playing"
            color: Theme.text
            font.family: Theme.font_family
            font.pixelSize: 15
            font.weight: Font.DemiBold
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Start a player and it shows up here."
            color: Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 12
        }
    }

    RowLayout {
        id: player
        visible: root.track !== null
        anchors.fill: parent
        spacing: 22

        ColumnLayout {
            Layout.preferredWidth: root.showLyricsStage ? 260 : -1
            Layout.fillWidth: !root.showLyricsStage
            Layout.alignment: Qt.AlignTop
            spacing: 14

            RowLayout {
                spacing: 18
                Rectangle {
                    id: artwork
                    Layout.preferredWidth: root.showLyricsStage ? 150 : 108
                    Layout.preferredHeight: Layout.preferredWidth
                    radius: root.showLyricsStage ? 22 : 10
                    color: Theme.is_light ? Qt.alpha(Theme.text, 0.067) : Qt.rgba(1, 1, 1, 0.067)
                    clip: true
                    IslandIcon {
                        anchors.centerIn: parent
                        name: "music"
                        size: 28
                        tintColor: Theme.text_secondary
                        visible: art.status !== Image.Ready
                    }
                    Image {
                        id: art
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        source: root.track && root.track.artUrl ? root.track.artUrl : ""
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity {
                            enabled: !Theme.reduce_motion
                            NumberAnimation { duration: 220 }
                        }
                    }
                }
                // .track-description: source row (28), h2 22/600 with 7px margins, artist 14, album 11
                ColumnLayout {
                    visible: !root.showLyricsStage
                    Layout.fillWidth: true
                    spacing: 0
                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        Row {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 12
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.playerName(root.track ? root.track.player : "")
                                color: Theme.text_hint
                                font.family: Theme.font_family
                                font.pixelSize: 11
                                lineHeightMode: Text.FixedHeight
                                lineHeight: 16.5
                            }
                            // .music-indicator: five 3px bars, bounce while playing (850 ms alternate), rest at 3px
                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                height: 18
                                Repeater {
                                    model: [850, 670, 1010, 730, 930]
                                    delegate: Item {
                                        id: bar
                                        required property int modelData
                                        required property int index
                                        width: 3
                                        height: 18
                                        readonly property bool on: root.track !== null && root.track.playing
                                        property real h: 3
                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: 3
                                            height: bar.h
                                            radius: 2
                                            color: Theme.accent
                                        }
                                        SequentialAnimation on h {
                                            running: bar.on && !Theme.reduce_motion && root.visible
                                            loops: Animation.Infinite
                                            NumberAnimation { to: 16; duration: bar.modelData; easing.type: Easing.InOutSine }
                                            NumberAnimation { to: 3; duration: bar.modelData; easing.type: Easing.InOutSine }
                                        }
                                        onOnChanged: if (!on) h = 3
                                    }
                                }
                            }
                        }
                        Row {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            Repeater {
                                model: 2
                                delegate: Rectangle {
                                    width: 28
                                    height: 28
                                    radius: 6
                                    color: gearMouse.containsMouse ? Theme.v_hover : "transparent"
                                    IslandIcon {
                                        anchors.centerIn: parent
                                        name: "settings"
                                        size: 16
                                        tintColor: gearMouse.containsMouse ? Theme.text : Theme.text_secondary
                                    }
                                    MouseArea {
                                        id: gearMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.viewData.call("island_dispatch", { intent: { type: "selectView", view: "settings" } })
                                    }
                                }
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.topMargin: 7
                        Layout.bottomMargin: 7
                        text: root.track ? root.track.title : ""
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 22
                        font.weight: Font.DemiBold
                        font.letterSpacing: -0.4
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 26.4
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.bottomMargin: 5
                        text: root.track ? root.track.artist : ""
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 14
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 21
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        text: root.track ? root.track.album : ""
                        color: Theme.text_hint
                        font.family: Theme.font_family
                        font.pixelSize: 11
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 16.5
                        elide: Text.ElideRight
                    }
                }
            }

            ColumnLayout {
                visible: root.showLyricsStage
                Layout.fillWidth: true
                spacing: 2
                Text {
                    Layout.fillWidth: true
                    text: root.track ? root.track.title : ""
                    color: Theme.text
                    font.family: Theme.font_family
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    text: root.track ? root.track.artist : ""
                    color: Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
            }

            // .track-progress: 4px bar (4px top pad) + time row 16.5
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 8
                    Rectangle {
                        y: 4
                        width: parent.width
                        height: 4
                        radius: 2
                        color: Theme.border
                        clip: true
                        Rectangle {
                            width: root.prog.position >= 0 && root.prog.length > 0 ? parent.width * Math.min(1, root.prog.position / root.prog.length) : 0
                            height: parent.height
                            color: Theme.accent
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        anchors.topMargin: -4
                        anchors.bottomMargin: -4
                        enabled: root.track !== null && root.track.canControl && root.prog.length > 0
                        cursorShape: Qt.PointingHandCursor
                        onClicked: function (mouse) {
                            root.media({ type: "seek", positionMs: Math.round(mouse.x / width * root.prog.length) });
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    visible: root.prog.position >= 0
                    Text {
                        text: root.fmt(root.prog.position)
                        color: Theme.text_hint
                        font.family: Theme.font_family
                        font.pixelSize: 11
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 16.5
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: root.prog.length > 0 ? root.fmt(root.prog.length) : ""
                        color: Theme.text_hint
                        font.family: Theme.font_family
                        font.pixelSize: 11
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 16.5
                    }
                }
            }

            // .transport: skip 46, main 58 (accent disc, background-ink glyph 28), gap 26 (18 with lyrics), pad 2
            Row {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 2
                Layout.bottomMargin: 2
                spacing: root.showLyricsStage ? 18 : 26
                Repeater {
                    model: [
                        { cmd: "previous", big: false },
                        { cmd: "playPause", big: true },
                        { cmd: "next", big: false }
                    ]
                    delegate: Item {
                        id: tbtn
                        required property var modelData
                        width: modelData.big ? 58 : 46
                        height: modelData.big ? 58 : 46
                        opacity: root.track && root.track.canControl ? 1 : 0.4
                        scale: tmouse.pressed ? 0.94 : 1
                        Behavior on scale {
                            enabled: !Theme.reduce_motion
                            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: width / 2
                            color: tbtn.modelData.big ? (tmouse.containsMouse ? Qt.tint(Theme.text, Qt.alpha(Theme.accent, 0.12)) : Theme.text) : (tmouse.containsMouse ? Theme.v_hover : "transparent")
                        }
                        FillGlyph {
                            anchors.centerIn: parent
                            visible: !tbtn.modelData.big
                            glyphSize: 25
                            path: "M2.5 6.6v10.8a.9.9 0 0 0 1.43.73L11 13.05v4.35a.9.9 0 0 0 1.43.73l7.6-5.4a.9.9 0 0 0 0-1.46l-7.6-5.4A.9.9 0 0 0 11 6.6v4.35L3.93 5.87A.9.9 0 0 0 2.5 6.6z"
                            flip: tbtn.modelData.cmd === "previous"
                        }
                        FillGlyph {
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: root.track && root.track.playing ? 0 : 1
                            visible: tbtn.modelData.big
                            glyphSize: 28
                            tint: Theme.background
                            path: root.track && root.track.playing ? "M7.2 5h2.6c.66 0 1.2.54 1.2 1.2v11.6c0 .66-.54 1.2-1.2 1.2H7.2c-.66 0-1.2-.54-1.2-1.2V6.2C6 5.54 6.54 5 7.2 5zm7 0h2.6c.66 0 1.2.54 1.2 1.2v11.6c0 .66-.54 1.2-1.2 1.2h-2.6c-.66 0-1.2-.54-1.2-1.2V6.2c0-.66.54-1.2 1.2-1.2z" : "M8.5 5.4v13.2a1 1 0 0 0 1.52.86l10.4-6.6a1 1 0 0 0 0-1.72l-10.4-6.6A1 1 0 0 0 8.5 5.4z"
                        }
                        MouseArea {
                            id: tmouse
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: root.track && root.track.canControl
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.media({ type: tbtn.modelData.cmd })
                        }
                    }
                }
            }

            // .player-volume: label, range (flex), % (min 34... 63 in the probe), lyrics toggle 30
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Text {
                    text: "Volume"
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 13
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 19.5
                }
                RangeBar {
                    id: volRange
                    Layout.fillWidth: true
                    visible: root.volume >= 0
                    value: Math.max(0, root.volume)
                    onCommit: (v, final) => {
                        if (root.mpris)
                            root.media({ type: "volume", percent: Math.round(v) });
                        else if (root.stream)
                            root.viewData.applyOp("mixer_command", { type: "streamVolume", index: root.stream.index, percent: Math.round(v) }, "mixer", "stream:" + root.stream.index);
                    }
                }
                Text {
                    visible: root.volume < 0
                    Layout.fillWidth: true
                    text: "Unavailable for this player"
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 13
                }
                Text {
                    Layout.preferredWidth: 63
                    horizontalAlignment: Text.AlignRight
                    text: root.volume < 0 ? "" : Math.round(root.volume) + "%"
                    color: Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 13
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 19.5
                }
                Rectangle {
                    Layout.preferredWidth: 30
                    Layout.preferredHeight: 30
                    radius: 6
                    color: root.showLyrics ? Qt.rgba(1, 1, 1, 0.12) : (lyrMouse.containsMouse ? Theme.v_hover : "transparent")
                    IslandIcon {
                        anchors.centerIn: parent
                        name: "quote"
                        size: 17
                        tintColor: root.showLyrics ? Theme.text : Theme.text_secondary
                    }
                    MouseArea {
                        id: lyrMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.showLyrics = !root.showLyrics
                    }
                }
            }
        }

        // Lyrics column (synced lines, active line emphasised)
        ListView {
            id: lyricList
            visible: root.showLyricsStage
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: root.showLyricsStage ? root.lyrics.lines : []
            currentIndex: root.lyrics && root.lyrics.activeIndex !== null ? root.lyrics.activeIndex : -1
            highlightRangeMode: ListView.ApplyRange
            preferredHighlightBegin: height * 0.3
            preferredHighlightEnd: height * 0.5
            onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Center)
            delegate: Text {
                required property var modelData
                required property int index
                width: lyricList.width
                text: modelData.text || "♪"
                wrapMode: Text.Wrap
                color: Theme.text
                opacity: index === lyricList.currentIndex ? 1.0 : 0.4
                font.family: Theme.font_family
                font.pixelSize: index === lyricList.currentIndex ? 20 : 16
                font.weight: Font.DemiBold
                Behavior on opacity {
                    enabled: !Theme.reduce_motion
                    NumberAnimation { duration: 200 }
                }
            }
        }
    }
}
