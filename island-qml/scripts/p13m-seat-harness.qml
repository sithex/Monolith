pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import org.kde.layershell 1.0 as LayerShell
import com.monolith.island 1.0
import "../qml/views"
import "../qml/IconMotion.js" as Motion

// P13-M private-KWin fake-input harness: hosts real MusicView (inside a horizontal Flickable like
// ViewPager) and real SettingsView in a deterministic LayerShell overlay at (0,0) 1280x800.
Window {
    id: win
    width: 1280
    height: 800
    visible: true
    color: "#111114"
    flags: Qt.FramelessWindowHint

    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorLeft
    LayerShell.Window.exclusionZone: -1

    Component.onCompleted: {
        Theme.reduce_motion = false;
        Theme.animation_speed = 100;
        Backend.test_mode = "p11m";
    }

    // Minimal ViewData mock for MusicView with writable volume and commit logging.
    QtObject {
        id: musicViewData
        property bool lyricsEnabled: false
        property var lyrics: ({ status: "off", lines: [], plain: null, activeIndex: null })
        property var mixer: ({ available: false, sinks: [], streams: [], defaultSink: "" })
        property var media: ({
            player: "Spotify",
            title: "Midnight City",
            artist: "M83",
            album: "Hurry Up, We're Dreaming",
            playing: false,
            positionMs: 24500,
            durationMs: 243000,
            artUrl: "",
            canControl: true,
            busName: "org.mpris.MediaPlayer2.spotify",
            status: "paused",
            rate: 1.0,
            sampledAtMs: 0,
            trackId: "/t/1",
            canSeek: true,
            canGoNext: true,
            canGoPrevious: true,
            volumePercent: 20,
            volumeWritable: true,
            pid: null
        })
        function call(cmd, args) {
            if (cmd === "media_control" && args && args.cmd && args.cmd.type === "volume") {
                console.log("P13M_COMMIT " + JSON.stringify({
                    percent: args.cmd.percent,
                    dragging: win.bar ? win.bar.dragging : false
                }));
            }
        }
        function applyOp(_cmd, _op, _scope, _key, _sticky) {}
    }

    Item {
        id: root
        anchors.fill: parent

        Flickable {
            id: musicFlick
            x: 20
            y: 20
            width: 700
            height: 290
            contentWidth: 1400
            contentHeight: height
            flickableDirection: Flickable.HorizontalFlick
            clip: true

            MusicView {
                id: musicView
                width: 700
                viewData: musicViewData
            }
        }

        SettingsView {
            id: settingsView
            x: 20
            y: 330
            width: 700
            height: 440
        }
    }

    property var bar: null
    property var trackItem: null
    property var generalIcon: null
    property var notifIcon: null
    property var generalBtn: null
    property var notifBtn: null
    property bool readyLogged: false

    function findBy(item, pred) {
        if (!item) return null;
        if (pred(item)) return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; ++i) {
            const r = findBy(kids[i], pred);
            if (r) return r;
        }
        return null;
    }

    function findAll(item, pred, out) {
        if (!item) return;
        if (pred(item)) out.push(item);
        const kids = item.children || [];
        for (let i = 0; i < kids.length; ++i)
            findAll(kids[i], pred, out);
    }

    function locate() {
        if (!bar)
            bar = findBy(musicView, it => it.hasOwnProperty("shownRatio") && it.hasOwnProperty("from") && it.hasOwnProperty("to"));
        if (bar && !trackItem)
            trackItem = findBy(bar, it => it.height === 14 && it.radius === 10);
        if (!generalIcon || !notifIcon) {
            const icons = [];
            findAll(settingsView, it => it.hasOwnProperty("section") && it.hasOwnProperty("hoverPose") && it.visible, icons);
            for (const ic of icons) {
                if (ic.section === "general" && ic.size === 20) generalIcon = ic;
                if (ic.section === "notifications" && ic.size === 20) notifIcon = ic;
            }
        }
        if (generalIcon && !generalBtn) {
            let p = generalIcon.parent;
            while (p && !p.hasOwnProperty("selected")) p = p.parent;
            generalBtn = p;
        }
        if (notifIcon && !notifBtn) {
            let p = notifIcon.parent;
            while (p && !p.hasOwnProperty("selected")) p = p.parent;
            notifBtn = p;
        }
        return Boolean(bar && trackItem && generalIcon && notifIcon && generalBtn && notifBtn
            && generalIcon.appearTime >= 1 && notifIcon.appearTime >= 1);
    }

    function boxOf(item) {
        const tl = item.mapToItem(root, 0, 0);
        return { x: Math.round(tl.x), y: Math.round(tl.y), w: Math.round(item.width), h: Math.round(item.height) };
    }

    property bool wasBarHovered: false
    property real hoverT0: 0
    property bool swellDone: false
    property bool genDone: false
    property bool notifDone: false
    property real genT0: 0
    property real notifT0: 0
    property bool prevGenHover: false
    property bool prevNotifHover: false

    Connections {
        target: win.bar
        function onDraftChanged() {
            console.log("P13M_DRAFT " + JSON.stringify({
                draft: win.bar.draft,
                dragging: win.bar.dragging,
                flickDragging: musicFlick.dragging,
                flickX: musicFlick.contentX
            }));
        }
        function onDraggingChanged() {
            console.log("P13M_DRAGGING " + win.bar.dragging);
        }
        function onHoveredChanged() {
            if (win.bar.hovered && !win.wasBarHovered) {
                win.wasBarHovered = true;
                win.hoverT0 = Date.now();
                win.swellDone = false;
                console.log("P13M_BAR_HOVER_START");
            } else if (!win.bar.hovered && win.wasBarHovered) {
                win.wasBarHovered = false;
                console.log("P13M_BAR_HOVER_END");
            }
        }
    }

    FrameAnimation {
        running: true
        onTriggered: {
            if (!win.readyLogged && win.locate()) {
                win.readyLogged = true;
                console.log("P13M_READY " + JSON.stringify({
                    bar: win.boxOf(win.bar),
                    genBtn: win.boxOf(win.generalBtn),
                    notifBtn: win.boxOf(win.notifBtn)
                }));
            }
            if (!win.readyLogged) return;

            if (win.bar.hovered && !win.swellDone) {
                const top = win.trackItem.mapToItem(root, 0, 0).y;
                const bot = win.trackItem.mapToItem(root, 0, win.trackItem.height).y;
                const h = bot - top;
                console.log("P13M_SWELL_FRAME " + JSON.stringify({
                    dt: Date.now() - win.hoverT0,
                    h: h,
                    boxH: win.bar.height
                }));
                if (h >= 19.98) {
                    win.swellDone = true;
                    console.log("P13M_SWELL_DONE " + JSON.stringify({ dt: Date.now() - win.hoverT0, h: h }));
                }
            }

            if (win.generalIcon.hovered && !win.prevGenHover) {
                win.prevGenHover = true;
                win.genT0 = Date.now();
                win.genDone = false;
            } else if (!win.generalIcon.hovered && win.prevGenHover) {
                win.prevGenHover = false;
                console.log("P13M_ICON_REST general " + JSON.stringify(win.generalIcon.hoverPose));
            }
            if (win.generalIcon.hovered && !win.genDone) {
                const t = win.generalIcon.hoverTime;
                const want = Motion.sample(Motion.hover("settings")[1], t, true);
                console.log("P13M_ICON_FRAME " + JSON.stringify({
                    section: "general",
                    dt: Date.now() - win.genT0,
                    t: t,
                    pose: win.generalIcon.hoverPose,
                    want: want
                }));
                if (t >= 1) {
                    win.genDone = true;
                    console.log("P13M_ICON_DONE general");
                }
            }

            if (win.notifIcon.hovered && !win.prevNotifHover) {
                win.prevNotifHover = true;
                win.notifT0 = Date.now();
                win.notifDone = false;
            } else if (!win.notifIcon.hovered && win.prevNotifHover) {
                win.prevNotifHover = false;
                console.log("P13M_ICON_REST notifications " + JSON.stringify(win.notifIcon.hoverPose));
            }
            if (win.notifIcon.hovered && !win.notifDone) {
                const t = win.notifIcon.hoverTime;
                const want = Motion.sample(Motion.hover("bell")[1], t, true);
                console.log("P13M_ICON_FRAME " + JSON.stringify({
                    section: "notifications",
                    dt: Date.now() - win.notifT0,
                    t: t,
                    pose: win.notifIcon.hoverPose,
                    want: want
                }));
                if (t >= 1) {
                    win.notifDone = true;
                    console.log("P13M_ICON_DONE notifications");
                }
            }
        }
    }
}
