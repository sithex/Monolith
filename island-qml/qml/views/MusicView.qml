pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0
import "music" as Music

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

    Loader {
        active: root.visible && root.stage && !!root.track?.artUrl
        x: -6
        y: -6
        z: -1
        width: root.width + 12
        height: root.height + 12
        sourceComponent: playerCol.backdropComponent
    }

    Music.MusicPlayer {
        id: playerCol
        view: root
    }

    Music.MusicLyrics {
        view: root
        visible: root.stage
        x: root.twoCol ? root.playerW + 26 : 0
        y: root.twoCol ? 0 : playerCol.implicitHeight + 16
        width: root.twoCol ? root.pane - root.playerW - 26 : root.pane
        height: root.stageH
    }
}
