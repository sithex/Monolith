pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Effects
import Qt5Compat.GraphicalEffects as Effects
import com.monolith.island 1.0

// Now playing: NowPlaying.tsx + media.css + motion-media.css + media-progress.ts.
//   * single column (.now-playing, gap 14): header (artwork 108 + description), progress, transport, volume row;
//   * lyrics stage (data-lyrics): player column (240..290 px) left, lyric stage right, 26 px apart. A pane narrower
//     than 640 px (@container) stacks them: 96 px artwork row, then a 320 px stage.
// The Album scheme seed is sampled from the artwork and handed to Rust (Theme.set_album_seed).
Item {
    id: root
    required property var viewData

    // Settings -> row jump (NowPlaying SettingsLink). The pager navigates; without a listener the Settings page just opens.
    signal openSetting(string rowId)

    readonly property var track: viewData.media
    readonly property bool lyricsEnabled: viewData.lyricsEnabled
    // LyricsChanged, or a neutral model until the first sample arrives.
    readonly property var lyr: viewData.lyrics ?? { status: lyricsEnabled ? "loading" : "off", lines: [], plain: null, activeIndex: null }
    property bool showLyrics: viewData.lyricsEnabled
    property real nowMs: Date.now()
    readonly property real sp: Math.max(0.5, Math.min(2, Theme.animation_speed / 100))

    // lyricsStageVisible(): the stage only exists when it has something to show (or the opt-in prompt).
    readonly property bool stageContent: !lyricsEnabled || lyr.status === "synced" || !!lyr.plain
    readonly property bool stage: track !== null && showLyrics && stageContent
    readonly property bool noteLine: track !== null && showLyrics && lyricsEnabled && !stage
    readonly property real pane: width > 0 ? width : 724
    readonly property bool twoCol: stage && pane > 640
    readonly property real playerW: twoCol ? 290 : pane
    readonly property real stageH: twoCol ? Math.max(360, playerCol.implicitHeight) : 320

    implicitHeight: track === null ? emptyCol.implicitHeight : (twoCol ? stageH : playerCol.implicitHeight + (stage ? 16 + stageH : 0))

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

    // --- shared motion: --ease-out cubic-bezier(.23, 1, .32, 1) ---------------------------------------------------
    readonly property var easeOut: [0.23, 1, 0.32, 1, 1, 1]
    function setLyricsEnabled(on) {
        viewData.call("settings_patch", { patch: { lyricsEnabled: on } });
    }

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

    // The shared button family (controls.css): 13 px (11 px for .lyrics-off), 6 px radius, 4/12 padding, press scale .97.
    component TextButton: Rectangle {
        id: tb
        property string text
        property bool primary: false
        property bool quiet: false
        signal clicked
        implicitWidth: label.implicitWidth + 26
        implicitHeight: quiet ? 23.2 : 26  // .lyrics-off: 11px / 13.2 line + 4px padding + 1px border x2 (controls.css:25, media.css:95)
        radius: 6
        activeFocusOnTab: true
        color: primary
            ? (ma.containsMouse ? Qt.tint(Theme.accent, Qt.rgba(0, 0, 0, 0.12)) : Theme.accent)
            : (quiet ? (ma.containsMouse ? Theme.v_hover : "transparent")
                     : (ma.containsMouse ? Theme.v_hover : Theme.v_fill_hi))
        scale: ma.pressed && !Theme.reduce_motion ? 0.97 : 1
        Behavior on scale {
            enabled: !Theme.reduce_motion
            NumberAnimation { duration: ma.pressed ? 120 / root.sp : 200 / root.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeOut }
        }
        Behavior on color {
            enabled: !Theme.reduce_motion
            ColorAnimation { duration: 150 / root.sp }
        }
        ButtonFeedback {
            anchors.fill: parent
            down: ma.pressed
            keyboardFocus: tb.activeFocus
            corner: tb.radius
        }
        Keys.onSpacePressed: e => { tb.clicked(); e.accepted = true; }
        Keys.onReturnPressed: e => { tb.clicked(); e.accepted = true; }
        Text {
            id: label
            anchors.centerIn: parent
            text: tb.text
            color: tb.primary ? Theme.background : (tb.quiet && !ma.containsMouse ? Theme.text_secondary : Theme.text)
            font.family: Theme.font_family
            font.pixelSize: tb.quiet ? 11 : 13
            font.weight: tb.primary ? Font.DemiBold : Font.Normal
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: tb.clicked()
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
        const hit = m.streams.filter(s => {
            if (names.indexOf(s.appName.toLowerCase()) >= 0)
                return true;
            if (s.binary) {
                const base = String(s.binary).split("/").pop().toLowerCase();
                if (names.indexOf(base) >= 0)
                    return true;
            }
            return false;
        });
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

    // TrackProgress: the playhead samples a local clock every 250 ms while playing.
    Timer {
        interval: 250
        repeat: true
        running: root.visible && root.track !== null && root.track.playing
        onTriggered: root.nowMs = Date.now()
    }

    // Visibility hint so the backend only polls players while the page is open.
    Component.onCompleted: viewData.call("media_set_visible", { visible: true })
    Component.onDestruction: viewData.call("media_set_visible", { visible: false })

    // Artwork -> album seed. A 24x24 downsample is binned by hue; the most vivid dominant bin wins.
    Canvas {
        id: sampler
        // A hidden Canvas does not process requestPaint. Keep it out of the visual
        // composition with opacity instead, and use Canvas's URL-based image cache.
        opacity: 0
        width: 24
        height: 24
        readonly property string artwork: root.visible && root.track ? root.track.artUrl || "" : ""
        property string cachedArtwork: ""
        function updateArtwork() {
            if (!available || artwork === cachedArtwork)
                return;
            if (cachedArtwork)
                unloadImage(cachedArtwork);
            cachedArtwork = artwork;
            Theme.set_album_seed("");
            if (cachedArtwork) {
                loadImage(cachedArtwork);
                if (isImageLoaded(cachedArtwork))
                    requestPaint();
            }
        }
        onArtworkChanged: updateArtwork()
        onAvailableChanged: updateArtwork()
        onImageLoaded: if (cachedArtwork && isImageLoaded(cachedArtwork)) requestPaint()
        onPaint: {
            if (!root.visible || !cachedArtwork || !isImageLoaded(cachedArtwork))
                return;
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, 24, 24);
            // tokens/album.ts pickAlbumColour: bin by HSL hue (12 x 30 deg), weight s^2 * (1 - |l - .5| * 1.6).
            ctx.drawImage(cachedArtwork, 0, 0, 24, 24);
            const d = ctx.getImageData(0, 0, 24, 24).data;
            const bins = [];
            for (let b = 0; b < 12; ++b)
                bins.push({ w: 0, r: 0, g: 0, b: 0 });
            let total = 0, pixels = 0;
            for (let i = 0; i + 3 < d.length; i += 4) {
                if (d[i + 3] < 128)
                    continue;
                pixels++;
                const r = d[i], g = d[i + 1], bl = d[i + 2];
                const rn = r / 255, gn = g / 255, bn = bl / 255;
                const mx = Math.max(rn, gn, bn), mn = Math.min(rn, gn, bn);
                const l = (mx + mn) / 2, dd = mx - mn;
                if (dd === 0)
                    continue;
                const s = dd / (1 - Math.abs(2 * l - 1));
                if (s < 0.18 || l < 0.08 || l > 0.94)
                    continue;
                const h = mx === rn ? ((gn - bn) / dd + 6) % 6 : mx === gn ? (bn - rn) / dd + 2 : (rn - gn) / dd + 4;
                const wgt = s * s * (1 - Math.abs(l - 0.5) * 1.6);
                if (wgt <= 0)
                    continue;
                const bin = bins[Math.floor(h * 2) % 12];
                bin.w += wgt;
                bin.r += r * wgt;
                bin.g += g * wgt;
                bin.b += bl * wgt;
                total += wgt;
            }
            if (!pixels || total < pixels * 0.004) {
                Theme.set_album_seed("");
                return;
            }
            let best = bins[0];
            for (const b of bins)
                if (b.w > best.w)
                    best = b;
            const hex = v => ("0" + Math.max(0, Math.min(255, Math.round(v / best.w))).toString(16)).slice(-2);
            Theme.set_album_seed("#" + hex(best.r) + hex(best.g) + hex(best.b));
        }
    }

    // Empty(): .app-empty, padding 36 18, accent icon 32 px + 8, hint text.
    Column {
        id: emptyCol
        visible: root.track === null
        width: root.width
        topPadding: 36
        bottomPadding: 36
        spacing: 8
        IslandIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            name: "music"
            size: 32
            tintColor: Theme.accent
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "No player · Your music appears here"
            color: Theme.text_hint
            font.family: Theme.font_family
            font.pixelSize: 14
        }
    }

    // media.css:49–55 + workshop-apps.css:29. The filter operates on a
    // quarter-size cover, not on a copy stretched over the entire panel.
    Loader {
        active: root.visible && root.stage && !!root.track?.artUrl
        x: -6
        y: -6
        z: -1
        width: root.width + 12
        height: root.height + 12
        sourceComponent: Item {
            id: backdrop
            objectName: "musicBackdrop"

            Item {
                id: backdropContent
                anchors.fill: parent
                visible: false
                clip: true
                layer.enabled: true
                Item {
                    id: glow
                    x: -0.7 * width
                    y: 10 - 0.7 * height
                    width: backdrop.width / 4
                    height: Math.min(45, backdrop.height / 4)
                    scale: 5.4
                    transformOrigin: Item.TopLeft
                    Image {
                        id: backdropArt
                        visible: false
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop
                        sourceSize: Qt.size(Math.ceil(width), Math.ceil(height))
                        source: root.track?.artUrl ?? ""
                    }
                    Effects.GaussianBlur {
                        id: blurredArt
                        anchors.fill: parent
                        visible: false
                        source: backdropArt
                        deviation: 14
                        radius: 42
                        samples: 85
                        transparentBorder: true
                    }
                    // Keep the transparent padding around the low-resolution
                    // Gaussian, including where it bleeds past the source rect.
                    MultiEffect {
                        x: -blurredArt.radius
                        y: x
                        width: glow.width + 2 * blurredArt.radius
                        height: glow.height + 2 * blurredArt.radius
                        source: paddedArt
                        saturation: 0.6
                    }
                    ShaderEffectSource {
                        id: paddedArt
                        visible: false
                        sourceItem: blurredArt
                        sourceRect: Qt.rect(-blurredArt.radius, -blurredArt.radius,
                                            glow.width + 2 * blurredArt.radius, glow.height + 2 * blurredArt.radius)
                        textureSize: Qt.size(Math.ceil(sourceRect.width), Math.ceil(sourceRect.height))
                        smooth: true
                    }
                }
            }
            Canvas {
                id: backdropMask
                visible: false
                anchors.fill: parent
                layer.enabled: true
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    ctx.clearRect(0, 0, width, height);
                    if (width <= 0 || height <= 0)
                        return;
                    ctx.beginPath();
                    ctx.roundedRect(0, 0, width, height, 22, 22);
                    ctx.clip();
                    ctx.translate(.30 * width, .35 * height);
                    // CSS farthest-corner ellipse.
                    ctx.scale(.70 * width * Math.SQRT2, .65 * height * Math.SQRT2);
                    const gradient = ctx.createRadialGradient(0, 0, 0, 0, 0, 1);
                    gradient.addColorStop(.25, "black");
                    gradient.addColorStop(.78, "transparent");
                    ctx.fillStyle = gradient;
                    ctx.fillRect(-2, -2, 4, 4);
                }
            }
            Effects.OpacityMask {
                anchors.fill: parent
                source: backdropContent
                maskSource: backdropMask
                opacity: .34
            }
        }
    }

    // ---- player column ----------------------------------------------------------------------------------------------
    ColumnLayout {
        id: playerCol
        visible: root.track !== null
        x: 0
        y: 0
        width: root.playerW
        spacing: 14

        // .track-header: a row (artwork + description), or a column when the lyrics stage sits beside it.
        GridLayout {
            Layout.fillWidth: true
            columns: root.twoCol ? 1 : 2
            columnSpacing: 18
            rowSpacing: 12

            Item {
                id: artBox
                readonly property real side: root.twoCol ? Math.min(230, root.playerW) : (root.stage ? 96 : 108)
                Layout.preferredWidth: side
                Layout.preferredHeight: side
                Layout.alignment: Qt.AlignTop | Qt.AlignLeft

                // .artwork shadow (lyrics page): 0 14px 34px rgb(0 0 0 / .45)
                Rectangle {
                    id: artShadowSrc
                    anchors.fill: parent
                    radius: artFrame.radius
                    color: "black"
                    visible: root.twoCol
                    layer.enabled: root.twoCol
                    layer.effect: MultiEffect {
                        shadowEnabled: true
                        shadowColor: Qt.rgba(0, 0, 0, 0.45)
                        shadowBlur: 1.0
                        blurMax: 34
                        shadowVerticalOffset: 14
                    }
                }
                Rectangle {
                    id: artMask
                    visible: false
                    width: artFrame.width
                    height: artFrame.height
                    radius: artFrame.radius
                    layer.enabled: true
                }
                Rectangle {
                    id: artFrame
                    anchors.fill: parent
                    radius: root.twoCol ? 16 : 10
                    color: Theme.v_fill
                    clip: true
                    // A rounded Rectangle's clip is rectangular in Qt Quick: mask the covers to the real
                    // silhouette (media.css:3-4,44-45: --radius-lg / --radius-3xl on .artwork and its image).
                    layer.enabled: true
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: artMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 0.2
                    }
                    IslandIcon {
                        anchors.centerIn: parent
                        name: "music"
                        size: 28
                        tintColor: Theme.text_secondary
                    }
                    // ArtworkCrossfade: both covers share the box while one fades in and the other out (200 ms ease-out).
                    Image {
                        id: artA
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        opacity: 0
                    }
                    Image {
                        id: artB
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        opacity: 0
                    }
                    property bool frontIsA: true
                    readonly property string want: root.track && root.track.artUrl ? root.track.artUrl : ""
                    function fade(img, to) {
                        const a = img === artA ? fadeA : fadeB;
                        a.stop();
                        a.to = to;
                        if (Theme.reduce_motion) {
                            img.opacity = to;
                            return;
                        }
                        a.from = img.opacity;
                        a.start();
                    }
                    function swap() {
                        const incoming = frontIsA ? artB : artA;
                        const outgoing = frontIsA ? artA : artB;
                        fade(outgoing, 0);
                        if (incoming.source.toString() !== "")
                            fade(incoming, 1);
                        frontIsA = !frontIsA;
                    }
                    onWantChanged: {
                        const incoming = frontIsA ? artB : artA;
                        incoming.source = want;
                        if (want === "") {
                            swap();
                            return;
                        }
                        if (incoming.status === Image.Ready)
                            swap();
                        else
                            pending = true;
                    }
                    property bool pending: false
                    Connections {
                        target: artA
                        function onStatusChanged() {
                            if (artFrame.pending && !artFrame.frontIsA && artA.status === Image.Ready) {
                                artFrame.pending = false;
                                artFrame.swap();
                            }
                        }
                    }
                    Connections {
                        target: artB
                        function onStatusChanged() {
                            if (artFrame.pending && artFrame.frontIsA && artB.status === Image.Ready) {
                                artFrame.pending = false;
                                artFrame.swap();
                            }
                        }
                    }
                    Component.onCompleted: {
                        if (want !== "") {
                            artA.source = want;
                            artA.opacity = 1;
                        }
                    }
                    NumberAnimation {
                        id: fadeA
                        target: artA
                        property: "opacity"
                        duration: (Theme.reduce_motion ? 120 : 200) / root.sp
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: root.easeOut
                    }
                    NumberAnimation {
                        id: fadeB
                        target: artB
                        property: "opacity"
                        duration: (Theme.reduce_motion ? 120 : 200) / root.sp
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: root.easeOut
                    }
                }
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
                            text: root.playerName(root.track ? root.track.player : "")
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
                                    readonly property bool on: root.track !== null && root.track.playing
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
                                        running: bar.on && !Theme.reduce_motion && root.visible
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
                                    NumberAnimation { duration: (gearMouse.pressed ? 120 : 200) / root.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeOut }
                                }
                                ButtonFeedback {
                                    anchors.fill: parent
                                    down: gearMouse.pressed
                                    keyboardFocus: gear.activeFocus
                                    corner: gear.radius
                                }
                                Accessible.role: Accessible.Button
                                Accessible.name: modelData.label
                                function trigger() {
                                    root.openSetting(gear.modelData.row);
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
                                InstantTooltip {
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
                    Layout.topMargin: root.stage ? 4 : 7
                    Layout.bottomMargin: root.stage ? 4 : 7
                    text: root.track ? (root.track.title || "Unknown title") : ""
                    color: Theme.text
                    font.family: Theme.font_family
                    font.pixelSize: root.stage ? 18 : 22
                    font.weight: Font.DemiBold
                    Layout.preferredHeight: lineCount * lineHeight
                    lineHeightMode: Text.FixedHeight
                    lineHeight: root.stage ? 21.6 : 26.4  // media.css:6,47: CSS line-height 1.2 x font size (Qt's proportional mode scales the font's natural leading instead; a fixed mode still keeps the font's own first-line height, hence the explicit height)
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                }
                Text {
                    Layout.fillWidth: true
                    Layout.bottomMargin: 5 // p margin-bottom (media.css:7)
                    text: root.track ? (root.track.artist || "Unknown artist") : ""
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
                    text: root.track ? root.track.album : ""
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
                visible: root.prog.position >= 0 && root.prog.length > 0
                Rectangle {
                    y: 4
                    width: parent.width
                    height: 4
                    radius: 2
                    color: Theme.is_light ? Qt.alpha(Theme.text, 0.12) : Qt.rgba(1, 1, 1, 0.12)
                    clip: true
                    Rectangle {
                        width: root.prog.position >= 0 && root.prog.length > 0 ? parent.width * Math.min(1, root.prog.position / root.prog.length) : 0
                        height: parent.height
                        color: Theme.accent
                    }
                }
            }
            Text {
                visible: !(root.prog.position >= 0 && root.prog.length > 0)
                text: "Position unavailable"
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 14
                Layout.fillWidth: true
            }
            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: root.prog.position < 0 ? "Unknown" : root.fmt(root.prog.position)
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 11
                    font.features: ({ "tnum": 1 })
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 16.5
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: root.prog.length < 0 ? "Unknown" : root.fmt(root.prog.length)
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
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 2
            Layout.bottomMargin: 2
            spacing: root.stage ? 18 : 26
            Repeater {
                model: [
                    { cmd: "previous", big: false },
                    { cmd: "playPause", big: true },
                    { cmd: "next", big: false }
                ]
                delegate: Item {
                    id: tbtn
                    required property var modelData
                    readonly property bool allowed: root.track !== null && root.track.canControl
                        && (modelData.cmd === "previous" ? root.track.canGoPrevious !== false
                            : modelData.cmd === "next" ? root.track.canGoNext !== false : true)
                    width: modelData.big ? 58 : 48  // workshop-apps.css:101 min-width 48 on .transport button (46 tall)
                    height: modelData.big ? 58 : 46
                    activeFocusOnTab: allowed
                    opacity: allowed ? 1 : 0.4
                    scale: tmouse.pressed && allowed && !Theme.reduce_motion ? 0.97 : 1
                    Behavior on scale {
                        enabled: !Theme.reduce_motion
                        NumberAnimation { duration: tmouse.pressed ? 120 / root.sp : 200 / root.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeOut }
                    }
                    ButtonFeedback {
                        anchors.fill: parent
                        down: tmouse.pressed && tbtn.allowed
                        keyboardFocus: tbtn.activeFocus
                        corner: tbtn.height / 2
                    }
                    Keys.onSpacePressed: e => { if (tbtn.allowed) { root.media({ type: tbtn.modelData.cmd }); e.accepted = true; } }
                    Keys.onReturnPressed: e => { if (tbtn.allowed) { root.media({ type: tbtn.modelData.cmd }); e.accepted = true; } }
                    Rectangle {
                        anchors.fill: parent
                        radius: height / 2
                        color: tbtn.modelData.big
                            ? (tmouse.containsMouse && tbtn.allowed ? Qt.tint(Theme.text, Qt.alpha(Theme.accent, 0.12)) : Theme.text)
                            : (tmouse.containsMouse && tbtn.allowed ? Theme.v_hover : "transparent")
                        Behavior on color {
                            enabled: !Theme.reduce_motion
                            ColorAnimation { duration: 150 / root.sp }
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
                        readonly property bool shown: !(root.track && root.track.playing)
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: 1
                        visible: tbtn.modelData.big
                        glyphSize: 28
                        tint: Theme.background
                        opacity: shown ? 1 : 0
                        scale: shown || Theme.reduce_motion ? 1 : 0.55
                        path: "M8.5 5.4v13.2a1 1 0 0 0 1.52.86l10.4-6.6a1 1 0 0 0 0-1.72l-10.4-6.6A1 1 0 0 0 8.5 5.4z"
                        Behavior on opacity {
                            NumberAnimation { duration: (Theme.reduce_motion ? 120 : 200) / root.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeOut }
                        }
                        Behavior on scale {
                            enabled: !Theme.reduce_motion
                            NumberAnimation { duration: 200 / root.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeOut }
                        }
                    }
                    FillGlyph {
                        id: pauseGlyph
                        readonly property bool shown: root.track !== null && root.track.playing
                        anchors.centerIn: parent
                        visible: tbtn.modelData.big
                        glyphSize: 28
                        tint: Theme.background
                        opacity: shown ? 1 : 0
                        scale: shown || Theme.reduce_motion ? 1 : 0.55
                        path: "M7.2 5h2.6c.66 0 1.2.54 1.2 1.2v11.6c0 .66-.54 1.2-1.2 1.2H7.2c-.66 0-1.2-.54-1.2-1.2V6.2C6 5.54 6.54 5 7.2 5zm7 0h2.6c.66 0 1.2.54 1.2 1.2v11.6c0 .66-.54 1.2-1.2 1.2h-2.6c-.66 0-1.2-.54-1.2-1.2V6.2c0-.66.54-1.2 1.2-1.2z"
                        Behavior on opacity {
                            NumberAnimation { duration: (Theme.reduce_motion ? 120 : 200) / root.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeOut }
                        }
                        Behavior on scale {
                            enabled: !Theme.reduce_motion
                            NumberAnimation { duration: 200 / root.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeOut }
                        }
                    }
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.cmd === "playPause" ? (root.track && root.track.playing ? "Pause" : "Play") : (modelData.cmd === "next" ? "Next track" : "Previous track")
                    MouseArea {
                        id: tmouse
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: tbtn.allowed
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.media({ type: tbtn.modelData.cmd })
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
            RangeBar {
                id: volRange
                Layout.fillWidth: true
                visible: root.volume >= 0
                value: Math.max(0, root.volume)
                onCommit: (v, isFinal) => {
                    if (root.mpris)
                        root.media({ type: "volume", percent: Math.round(v) });
                    else if (root.stream)
                        root.viewData.applyOp("mixer_command", { type: "streamVolume", index: root.stream.index, percent: Math.round(v) }, "mixer", "stream:" + root.stream.index, isFinal);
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
                // range.css:44-47 `.player-volume > small`: 9ch (63 px) right-aligned, body size, secondary text
                Layout.preferredWidth: 63
                horizontalAlignment: Text.AlignRight
                text: root.volume < 0 ? "" : Math.round(root.volume) + "%"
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
                color: root.showLyrics ? (Theme.is_light ? Qt.alpha(Theme.text, 0.12) : Qt.rgba(1, 1, 1, 0.12)) : (lyrMouse.containsMouse ? Theme.v_hover : "transparent")
                scale: lyrMouse.pressed && !Theme.reduce_motion ? 0.97 : 1
                Behavior on scale {
                    enabled: !Theme.reduce_motion
                    NumberAnimation { duration: (lyrMouse.pressed ? 120 : 200) / root.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeOut }
                }
                Behavior on color {
                    enabled: !Theme.reduce_motion
                    ColorAnimation { duration: 150 / root.sp }
                }
                ButtonFeedback {
                    anchors.fill: parent
                    down: lyrMouse.pressed
                    keyboardFocus: lyrBtn.activeFocus
                    corner: lyrBtn.radius
                }
                Keys.onSpacePressed: e => { root.showLyrics = !root.showLyrics; e.accepted = true; }
                Keys.onReturnPressed: e => { root.showLyrics = !root.showLyrics; e.accepted = true; }
                Accessible.role: Accessible.Button
                Accessible.name: root.showLyrics ? "Hide lyrics" : "Show lyrics"
                Accessible.checked: root.showLyrics
                IslandIcon {
                    anchors.centerIn: parent
                    name: "quote"
                    size: 17
                    hovered: lyrMouse.containsMouse
                    tintColor: root.showLyrics || lyrMouse.containsMouse ? Theme.text : Theme.text_secondary
                }
                MouseArea {
                    id: lyrMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.showLyrics = !root.showLyrics
                }
                InstantTooltip {
                    target: lyrBtn
                    text: "Lyrics"
                    shown: (lyrMouse.containsMouse || lyrBtn.activeFocus) && !lyrMouse.pressed
                }
            }
        }

        // .np-lyrics-line: one quiet line when the track has no lyrics (replaces the stage)
        RowLayout {
            visible: root.noteLine
            Layout.fillWidth: true
            spacing: 12
            Text {
                Layout.fillWidth: true
                text: root.lyr.status === "loading" ? "Loading lyrics…" : root.lyr.status === "instrumental" ? "Instrumental"
                    : root.lyr.status === "error" ? "Lyrics lookup failed. Turn lyrics off and on to retry." : "No lyrics found for this track"
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 11
                wrapMode: Text.Wrap
            }
            TextButton {
                text: "Turn off"
                quiet: true
                onClicked: root.setLyricsEnabled(false)
            }
        }
    }

    // ---- lyrics stage (.np-lyrics) ----------------------------------------------------------------------------------
    Item {
        id: lyricsStage
        visible: root.stage
        x: root.twoCol ? root.playerW + 26 : 0
        y: root.twoCol ? 0 : playerCol.implicitHeight + 16
        width: root.twoCol ? root.pane - root.playerW - 26 : root.pane
        height: root.stageH

        // follow the song unless the user scrolled by hand (3.5 s hold)
        property real userUntil: 0
        readonly property bool synced: root.lyricsEnabled && root.lyr.status === "synced"
        readonly property string contentKey: (root.track ? root.track.busName + ":" + (root.track.trackId ?? root.track.title) : "") + ":" + ready
        readonly property bool ready: root.lyricsEnabled && (root.lyr.status === "synced" || !!root.lyr.plain)
        readonly property real fontPx: Math.max(19, Math.min(28, 3.3 * root.pane / 100))

        // JSON snapshots can include a new array on every active-index tick.
        // Keep the delegates for identical lyrics, as React's keyed <li>s do.
        property var lineModel: []
        property string lineKey: ""
        function updateLines() {
            const next = synced ? root.lyr.lines ?? [] : [];
            const key = JSON.stringify(next);
            if (key !== lineKey) {
                lineKey = key;
                lineModel = next;
            }
        }
        onSyncedChanged: updateLines()
        Component.onCompleted: updateLines()

        // Coalesce follow with Column's deferred layout. Don't run the timer
        // or the follow animation for a retained, invisible page.
        property real scrollTarget: 0
        function queueFollow() {
            if (visible && synced)
                followTimer.restart();
        }
        onVisibleChanged: {
            if (visible) {
                queueFollow();
            } else {
                followTimer.stop();
                scrollAnim.stop();
                contentFade.stop();
                content.opacity = 1;
            }
        }
        function holdFollow() {
            scrollAnim.stop();
            userUntil = Date.now() + 3500;
        }
        Timer {
            id: followTimer
            interval: 0
            onTriggered: lyricsStage.scrollToActive()
        }
        function scrollToActive() {
            const idx = root.lyr.activeIndex;
            if (!visible || !synced || idx == null || Date.now() < userUntil)
                return;
            lines.forceLayout();
            const li = linesRepeater.itemAt(idx);
            if (!li)
                return;
            const maxY = Math.max(0, scroller.contentHeight - scroller.height);
            const target = Math.round(Math.max(0, Math.min(maxY, scroller.topPad + li.y - scroller.height * .3)));
            if (scrollAnim.running && target === scrollTarget && !Theme.reduce_motion)
                return;
            const retarget = scrollAnim.running;
            scrollAnim.stop();
            scrollTarget = target;
            const distance = Math.abs(target - scroller.contentY);
            if (Theme.reduce_motion || distance < 1) {
                scroller.contentY = target;
                return;
            }
            // NowPlaying.tsx:124 invokes WebKitGTK scrollTo(smooth), not a
            // Motion spring. ScrollAnimationSmooth.cpp (2.54.3): 1000 px/s
            // capped at 200 ms, CSS ease-in-out (ease-out on retarget).
            scrollAnim.duration = Math.min(200, Math.round(distance));
            scrollAnim.easing.bezierCurve = retarget ? [0, 0, .58, 1, 1, 1] : [.42, 0, .58, 1, 1, 1];
            scrollAnim.from = scroller.contentY;
            scrollAnim.to = target;
            scrollAnim.start();
        }
        Connections {
            target: root
            function onLyrChanged() {
                lyricsStage.updateLines();
                lyricsStage.queueFollow();
            }
        }
        Connections {
            target: Theme
            function onReduce_motionChanged() { lyricsStage.queueFollow(); }
        }
        onHeightChanged: queueFollow()
        onWidthChanged: queueFollow()

        onContentKeyChanged: {
            contentFade.stop();
            if (visible && ready)
                contentFade.restart();
            else
                content.opacity = 1;
        }

        Item {
            id: scrollMask
            visible: false
            width: lyricsStage.width
            height: scroller.height
            layer.enabled: true
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 0.14; color: "black" }
                    GradientStop { position: 0.78; color: "black" }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }
        }

        Flickable {
            id: scroller
            x: 0
            y: 0
            width: parent.width
            height: parent.height - (root.lyricsEnabled ? credit.height : 0)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick
            // .np-lyrics-scroll padding: 26% 6px 55% 0 (percentages of the box width)
            readonly property real topPad: 0.26 * width
            readonly property real botPad: 0.55 * width
            contentWidth: width
            contentHeight: topPad + content.implicitHeight + botPad
            layer.enabled: lyricsStage.visible
            layer.effect: Effects.OpacityMask { maskSource: scrollMask }
            onMovementStarted: lyricsStage.holdFollow()
            onContentHeightChanged: lyricsStage.queueFollow()
            PointHandler {
                onActiveChanged: if (active) lyricsStage.holdFollow()
            }
            WheelHandler {
                blocking: false
                onWheel: lyricsStage.holdFollow()
            }
            NumberAnimation {
                id: scrollAnim
                target: scroller
                property: "contentY"
                easing.type: Easing.BezierSpline
            }

            Item {
                id: content
                x: 0
                y: scroller.topPad
                width: scroller.width - 6
                implicitHeight: root.lyricsEnabled && root.lyr.status === "synced" ? lines.implicitHeight
                    : (root.lyricsEnabled && root.lyr.plain ? plain.implicitHeight : consent.implicitHeight)
                height: implicitHeight
                opacity: 1
                NumberAnimation on opacity {
                    id: contentFade
                    running: false
                    from: 0
                    to: 1
                    duration: (Theme.reduce_motion ? 120 : 280) / root.sp
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: root.easeOut
                }

                // opt-in prompt while lyrics are off
                Column {
                    id: consent
                    visible: !root.lyricsEnabled
                    width: parent.width
                    leftPadding: 12
                    rightPadding: 12
                    spacing: 14
                    Text {
                        width: Math.min(340, parent.width - 24)
                        text: "Lyrics come from LRCLIB. Title, artist, album and duration are shared."
                        color: Theme.text
                        opacity: 0.8
                        font.family: Theme.font_family
                        font.pixelSize: 18
                        font.weight: Font.DemiBold
                        lineHeightMode: Text.ProportionalHeight
                        lineHeight: 1.35
                        wrapMode: Text.Wrap
                    }
                    TextButton {
                        text: "Show lyrics"
                        primary: true
                        Accessible.name: "Enable lyrics from LRCLIB"
                        onClicked: root.setLyricsEnabled(true)
                    }
                }

                // .am-lyrics: big bold lines, the current one bright, the rest dimmed and softly blurred by distance
                Column {
                    id: lines
                    visible: lyricsStage.synced
                    width: parent.width
                    spacing: 0
                    Repeater {
                        id: linesRepeater
                        model: lyricsStage.lineModel
                        delegate: Item {
                            id: li
                            required property var modelData
                            required property int index
                            readonly property var active: root.lyr.activeIndex
                            readonly property bool current: active !== null && active !== undefined && index === active
                            readonly property real delta: active === null || active === undefined ? -1 : Math.abs(index - active)
                            readonly property real dist: delta < 0 ? 2 : Math.min(4, delta)
                            readonly property bool gap: String(modelData.text).trim() === ""
                            readonly property bool seekable: root.track !== null && root.track.canControl && root.track.canSeek
                            width: lines.width
                            height: btn.height
                            readonly property bool onScreen: lyricsStage.visible && scroller.topPad + y + height + 8 >= scroller.contentY
                                && scroller.topPad + y - 8 < scroller.contentY + scroller.height
                            scale: current || Theme.reduce_motion ? 1 : 0.965
                            transformOrigin: Item.Left
                            Behavior on scale {
                                enabled: li.onScreen && !Theme.reduce_motion
                                NumberAnimation { duration: 700; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.2, 0.9, 0.25, 1, 1, 1] }
                            }
                            // CSS filter blur() specifies Gaussian sigma in CSS px.
                            // Only visible text rows need a texture/filter; only near
                            // rows interpolate their filter (media.css:71–76).
                            property real blurPx: Theme.reduce_motion || current || btn.hot ? 0 : dist * 0.5
                            Behavior on blurPx {
                                enabled: li.onScreen && li.delta >= 0 && li.delta <= 4 && !Theme.reduce_motion
                                NumberAnimation { duration: 550; easing.type: Easing.BezierSpline; easing.bezierCurve: [.25, .1, .25, 1, 1, 1] }
                            }
                            Item {
                                id: btn
                                width: parent.width
                                height: Math.max(1, lineText.lineCount) * lineText.lineHeight + 14
                                scale: lineMouse.pressed && li.seekable && !Theme.reduce_motion ? 0.97 : 1
                                transformOrigin: Item.Left
                                Behavior on scale {
                                    enabled: li.onScreen && !Theme.reduce_motion
                                    NumberAnimation { duration: 120 / root.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeOut }
                                }
                                readonly property bool hot: lineMouse.containsMouse && li.seekable
                                opacity: li.current ? 1 : (hot ? 0.62 : 0.3)
                                Behavior on opacity {
                                    enabled: li.onScreen
                                    NumberAnimation {
                                        duration: Theme.reduce_motion ? 120 / root.sp : 550
                                        easing.type: Easing.BezierSpline
                                        easing.bezierCurve: Theme.reduce_motion ? root.easeOut : [.25, .1, .25, 1, 1, 1]
                                    }
                                }
                                // CSS blur() is sigma, not a fraction of an effect's
                                // maximum radius. Compile once; interpolate only uniforms.
                                // Allow a six-pixel kernel on each side of the button,
                                // including around its hover fill; never filter the stage.
                                Item {
                                    id: paddedInk
                                    objectName: "lyricInk"
                                    x: -6; y: -6
                                    width: Math.ceil(btn.width) + 12
                                    height: Math.ceil(btn.height) + 12
                                    layer.enabled: li.onScreen && !Theme.reduce_motion && li.blurPx > 0.15
                                    layer.smooth: true
                                    layer.effect: ShaderEffect {
                                        id: horizontalBlur
                                        property var source
                                        readonly property url shader: Qt.resolvedUrl("lyric-gaussian.frag.qsb")
                                        readonly property vector2d stepPx: Qt.vector2d(1 / width, 0)
                                        readonly property var kernel: {
                                            const w = [1];
                                            const inv = -0.5 / Math.max(.01, li.blurPx * li.blurPx);
                                            let sum = 1;
                                            for (let n = 1; n <= 6; ++n) {
                                                w[n] = Math.exp(n * n * inv);
                                                sum += 2 * w[n];
                                            }
                                            return w.map(weight => weight / sum);
                                        }
                                        readonly property vector4d weights: Qt.vector4d(kernel[0], kernel[1] + kernel[2],
                                            kernel[3] + kernel[4], kernel[5] + kernel[6])
                                        readonly property vector3d offsets: Qt.vector3d(1 + kernel[2] / Math.max(weights.y, 1e-30),
                                            3 + kernel[4] / Math.max(weights.z, 1e-30), 5 + kernel[6] / Math.max(weights.w, 1e-30))
                                        fragmentShader: shader
                                        layer.enabled: true
                                        layer.smooth: true
                                        layer.effect: ShaderEffect {
                                            property var source
                                            readonly property vector2d stepPx: Qt.vector2d(0, 1 / height)
                                            readonly property vector4d weights: horizontalBlur.weights
                                            readonly property vector3d offsets: horizontalBlur.offsets
                                            fragmentShader: horizontalBlur.shader
                                        }
                                    }
                                }
                                Rectangle {
                                    parent: paddedInk
                                    x: 6; y: 6
                                    width: btn.width
                                    height: btn.height
                                    radius: 12
                                    color: btn.hot ? Qt.rgba(1, 1, 1, 0.07) : "transparent"
                                    Behavior on color {
                                        enabled: li.onScreen && !Theme.reduce_motion
                                        ColorAnimation { duration: 200 / root.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeOut }
                                    }
                                }
                                Text {
                                    id: lineText
                                    parent: paddedInk
                                    visible: !li.gap
                                    x: 18
                                    y: 13
                                    width: btn.width - 24
                                    text: li.modelData.text
                                    color: Theme.text
                                    font.family: Theme.font_family
                                    font.pixelSize: lyricsStage.fontPx
                                    font.weight: 750
                                    font.letterSpacing: -0.012 * lyricsStage.fontPx
                                    lineHeightMode: Text.FixedHeight
                                    lineHeight: lyricsStage.fontPx * 1.24
                                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                }
                                // .am-dots: an instrumental break breathes as three dots while it is the current line
                                Row {
                                    id: dots
                                    parent: paddedInk
                                    visible: li.gap
                                    x: 18
                                    y: 13 + 0.3 * lyricsStage.fontPx
                                    spacing: 8
                                    Repeater {
                                        model: 3
                                        delegate: Rectangle {
                                            id: dot
                                            required property int index
                                            width: 0.34 * lyricsStage.fontPx
                                            height: width
                                            radius: width / 2
                                            color: Theme.text
                                            readonly property bool live: li.onScreen && li.gap && li.current && root.track !== null && root.track.playing && !Theme.reduce_motion
                                            property real k: 0
                                            property bool breathing: false
                                            opacity: live && breathing ? 0.35 + 0.65 * k : 0.55
                                            scale: live && breathing ? 0.82 + 0.3 * k : 1
                                            onLiveChanged: {
                                                breathing = false;
                                                k = 0;
                                            }
                                            SequentialAnimation {
                                                running: dot.live
                                                PauseAnimation { duration: dot.index * 250 }
                                                PropertyAction { target: dot; property: "breathing"; value: true }
                                                SequentialAnimation {
                                                    loops: Animation.Infinite
                                                    NumberAnimation { target: dot; property: "k"; from: 0; to: 1; duration: 750; easing.type: Easing.BezierSpline; easing.bezierCurve: [.42, 0, .58, 1, 1, 1] }
                                                    NumberAnimation { target: dot; property: "k"; from: 1; to: 0; duration: 750; easing.type: Easing.BezierSpline; easing.bezierCurve: [.42, 0, .58, 1, 1, 1] }
                                                }
                                            }
                                        }
                                    }
                                }
                                MouseArea {
                                    id: lineMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: li.seekable
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        lyricsStage.userUntil = 0;
                                        root.media({ type: "seek", positionMs: li.modelData.timeMs });
                                    }
                                }
                            }
                        }
                    }
                }

                // .am-plain
                Column {
                    id: plain
                    visible: root.lyricsEnabled && root.lyr.status !== "synced" && !!root.lyr.plain
                    width: parent.width
                    Repeater {
                        model: plain.visible ? String(root.lyr.plain).split("\n") : []
                        delegate: Text {
                            required property string modelData
                            x: 12
                            width: plain.width - 24
                            topPadding: 4
                            bottomPadding: 4
                            text: modelData === "" ? "\u00a0" : modelData
                            color: Theme.text
                            opacity: 0.82
                            font.family: Theme.font_family
                            font.pixelSize: Math.max(17, Math.min(24, 2.8 * root.pane / 100))
                            font.weight: Font.Bold
                            lineHeightMode: Text.ProportionalHeight
                            lineHeight: 1.3
                            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        }
                    }
                }
            }
        }

        // .lyrics-credit
        Row {
            id: credit
            visible: root.lyricsEnabled
            x: 0
            y: parent.height - height
            width: parent.width
            height: visible ? 6 + 23.2 : 0
            leftPadding: 12
            rightPadding: 12
            topPadding: 6
            spacing: 10
            Text {
                anchors.verticalCenter: undefined
                y: 6 + (23.2 - implicitHeight) / 2
                text: "Lyrics from LRCLIB"
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 11
            }
            Item {
                width: Math.max(0, credit.width - 24 - 10 * 2 - creditNote.implicitWidth - off.implicitWidth)
                height: 1
            }
            TextButton {
                id: off
                y: 6
                text: "Turn off"
                quiet: true
                onClicked: root.setLyricsEnabled(false)
            }
            Text {
                id: creditNote
                visible: false
                text: "Lyrics from LRCLIB"
                font.family: Theme.font_family
                font.pixelSize: 11
            }
        }
    }
}
