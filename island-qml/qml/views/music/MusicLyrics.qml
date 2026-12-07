pragma ComponentBehavior: Bound
import QtQuick
import Qt5Compat.GraphicalEffects as Effects
import com.monolith.island 1.0
import ".." as Views
import "." as Music

// ---- lyrics stage (.np-lyrics) ----------------------------------------------------------------------------------
Item {
    id: lyricsStage

    required property Views.MusicView view

    // follow the song unless the user scrolled by hand (3.5 s hold)
    property real userUntil: 0
    readonly property bool synced: lyricsStage.view.lyricsEnabled && lyricsStage.view.lyr.status === "synced"
    readonly property string contentKey: (lyricsStage.view.track ? lyricsStage.view.track.busName + ":" + (lyricsStage.view.track.trackId ?? lyricsStage.view.track.title) : "") + ":" + ready
    readonly property bool ready: lyricsStage.view.lyricsEnabled && (lyricsStage.view.lyr.status === "synced" || !!lyricsStage.view.lyr.plain)
    readonly property real fontPx: Math.max(19, Math.min(28, 3.3 * lyricsStage.view.pane / 100))

    // JSON snapshots can include a new array on every active-index tick.
    // Keep the delegates for identical lyrics, as React's keyed <li>s do.
    property var lineModel: []
    property string lineKey: ""
    function updateLines() {
        const next = synced ? lyricsStage.view.lyr.lines ?? [] : [];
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
        const idx = lyricsStage.view.lyr.activeIndex;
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
        target: lyricsStage.view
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
        layer.enabled: lyricsStage.visible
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

    Views.AppScrollPane {
        id: scroller
        x: 0
        y: 0
        width: parent.width
        height: parent.height - (lyricsStage.view.lyricsEnabled ? credit.height : 0)
        showThumb: false
        onWheelScrolled: lyricsStage.holdFollow()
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
            implicitHeight: lyricsStage.view.lyricsEnabled && lyricsStage.view.lyr.status === "synced" ? lines.implicitHeight
                : (lyricsStage.view.lyricsEnabled && lyricsStage.view.lyr.plain ? plain.implicitHeight : consent.implicitHeight)
            height: implicitHeight
            opacity: 1
            NumberAnimation on opacity {
                id: contentFade
                running: false
                from: 0
                to: 1
                duration: (Theme.reduce_motion ? 120 : 280) / lyricsStage.view.sp
                easing.type: Easing.BezierSpline
                easing.bezierCurve: lyricsStage.view.easeOut
            }

            // opt-in prompt while lyrics are off
            Column {
                id: consent
                visible: !lyricsStage.view.lyricsEnabled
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
                Music.MusicTextButton {
                    view: lyricsStage.view
                    text: "Show lyrics"
                    primary: true
                    Accessible.name: "Enable lyrics from LRCLIB"
                    onClicked: lyricsStage.view.setLyricsEnabled(true)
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
                        readonly property var active: lyricsStage.view.lyr.activeIndex
                        readonly property bool current: active !== null && active !== undefined && index === active
                        readonly property real delta: active === null || active === undefined ? -1 : Math.abs(index - active)
                        readonly property real dist: delta < 0 ? 2 : Math.min(4, delta)
                        readonly property bool gap: String(modelData.text).trim() === ""
                        readonly property bool seekable: lyricsStage.view.track !== null && lyricsStage.view.track.canControl && lyricsStage.view.track.canSeek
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
                                NumberAnimation { duration: 120 / lyricsStage.view.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: lyricsStage.view.easeOut }
                            }
                            readonly property bool hot: lineMouse.containsMouse && li.seekable
                            opacity: li.current ? 1 : (hot ? 0.62 : 0.3)
                            Behavior on opacity {
                                enabled: li.onScreen
                                NumberAnimation {
                                    duration: Theme.reduce_motion ? 120 / lyricsStage.view.sp : 550
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: Theme.reduce_motion ? lyricsStage.view.easeOut : [.25, .1, .25, 1, 1, 1]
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
                                    readonly property url shader: Qt.resolvedUrl("../lyric-gaussian.frag.qsb")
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
                                    ColorAnimation { duration: 200 / lyricsStage.view.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: lyricsStage.view.easeOut }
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
                                        readonly property bool live: li.onScreen && li.gap && li.current && lyricsStage.view.track !== null && lyricsStage.view.track.playing && !Theme.reduce_motion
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
                                    lyricsStage.view.media({ type: "seek", positionMs: li.modelData.timeMs });
                                }
                            }
                        }
                    }
                }
            }

            // .am-plain
            Column {
                id: plain
                visible: lyricsStage.view.lyricsEnabled && lyricsStage.view.lyr.status !== "synced" && !!lyricsStage.view.lyr.plain
                width: parent.width
                Repeater {
                    model: plain.visible ? String(lyricsStage.view.lyr.plain).split("\n") : []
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
                        font.pixelSize: Math.max(17, Math.min(24, 2.8 * lyricsStage.view.pane / 100))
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
        visible: lyricsStage.view.lyricsEnabled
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
        Music.MusicTextButton {
            id: off
            view: lyricsStage.view
            y: 6
            text: "Turn off"
            quiet: true
            onClicked: lyricsStage.view.setLyricsEnabled(false)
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
