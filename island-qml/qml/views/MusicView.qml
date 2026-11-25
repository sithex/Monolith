pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

// Now playing (NowPlaying.tsx + media-progress.ts): artwork, title/artist/album, progress, transport,
// optional lyrics column. The Album scheme seed is sampled from the artwork and handed to Rust
// (Theme.set_album_seed) which derives the palette.
Item {
    id: root
    required property var viewData

    readonly property var track: viewData.media
    readonly property var lyrics: viewData.lyrics
    readonly property bool showLyricsStage: viewData.lyricsEnabled && lyrics && lyrics.lines && lyrics.lines.length > 0
    property real nowMs: Date.now()

    implicitHeight: track ? 190 : 150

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
        visible: root.track !== null
        anchors.fill: parent
        anchors.margins: 6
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
                    radius: root.showLyricsStage ? 22 : 16
                    color: Theme.v_fill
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
                ColumnLayout {
                    visible: !root.showLyricsStage
                    Layout.fillWidth: true
                    spacing: 4
                    Text {
                        text: root.track ? root.track.player : ""
                        color: Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 11
                    }
                    Text {
                        Layout.fillWidth: true
                        text: root.track ? root.track.title : ""
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 18
                        font.weight: Font.DemiBold
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        text: root.track ? root.track.artist : ""
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 13
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        text: root.track ? root.track.album : ""
                        color: Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 12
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

            // Progress
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 4
                    radius: 2
                    color: Theme.v_track
                    Rectangle {
                        width: root.prog.position >= 0 && root.prog.length > 0 ? parent.width * Math.min(1, root.prog.position / root.prog.length) : 0
                        height: parent.height
                        radius: 2
                        color: Theme.accent
                    }
                    MouseArea {
                        anchors.fill: parent
                        anchors.topMargin: -6
                        anchors.bottomMargin: -6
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
                        color: Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 11
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: root.prog.length > 0 ? root.fmt(root.prog.length) : ""
                        color: Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 11
                    }
                }
            }

            // Transport
            Row {
                Layout.alignment: Qt.AlignHCenter
                spacing: root.showLyricsStage ? 18 : 26
                Repeater {
                    model: [
                        { cmd: "previous", glyph: "⏮", big: false },
                        { cmd: "playPause", glyph: "", big: true },
                        { cmd: "next", glyph: "⏭", big: false }
                    ]
                    delegate: Item {
                        id: tbtn
                        required property var modelData
                        width: modelData.big ? 44 : 32
                        height: 44
                        opacity: root.track && root.track.canControl ? 1 : 0.4
                        Rectangle {
                            anchors.centerIn: parent
                            width: tbtn.modelData.big ? 44 : 32
                            height: width
                            radius: width / 2
                            color: tbtn.modelData.big ? Theme.v_fill_hi : (tmouse.containsMouse ? Theme.v_hover : "transparent")
                            Text {
                                anchors.centerIn: parent
                                visible: !tbtn.modelData.big
                                text: tbtn.modelData.glyph
                                color: Theme.text
                                font.pixelSize: 18
                            }
                            // Play / pause drawn as shapes so they follow the tint.
                            Row {
                                visible: tbtn.modelData.big && root.track && root.track.playing
                                anchors.centerIn: parent
                                spacing: 4
                                Repeater {
                                    model: 2
                                    Rectangle { width: 5; height: 16; radius: 1.5; color: Theme.text }
                                }
                            }
                            Canvas {
                                visible: tbtn.modelData.big && !(root.track && root.track.playing)
                                anchors.centerIn: parent
                                width: 18
                                height: 18
                                onPaint: {
                                    const c = getContext("2d");
                                    c.reset();
                                    c.fillStyle = Theme.text;
                                    c.beginPath();
                                    c.moveTo(3, 1);
                                    c.lineTo(17, 9);
                                    c.lineTo(3, 17);
                                    c.closePath();
                                    c.fill();
                                }
                            }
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
