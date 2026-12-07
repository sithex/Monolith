pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Qt5Compat.GraphicalEffects as Effects
import com.monolith.island 1.0
import ".." as Views

// Album covers, their shadow and mask, and the lyrics backdrop.
Item {
    id: artBox

    required property Views.MusicView view

    readonly property real side: artBox.view.twoCol ? Math.min(230, artBox.view.playerW) : (artBox.view.stage ? 96 : 108)
    Layout.preferredWidth: side
    Layout.preferredHeight: side
    Layout.alignment: Qt.AlignTop | Qt.AlignLeft

    // .artwork shadow (lyrics page): 0 14px 34px rgb(0 0 0 / .45)
    Rectangle {
        id: artShadowSrc
        anchors.fill: parent
        radius: artFrame.radius
        color: "black"
        visible: artBox.view.twoCol
        layer.enabled: artBox.view.twoCol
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
        radius: artBox.view.twoCol ? 16 : 10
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
        readonly property string want: artBox.view.track && artBox.view.track.artUrl ? artBox.view.track.artUrl : ""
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
            duration: (Theme.reduce_motion ? 120 : 200) / artBox.view.sp
            easing.type: Easing.BezierSpline
            easing.bezierCurve: artBox.view.easeOut
        }
        NumberAnimation {
            id: fadeB
            target: artB
            property: "opacity"
            duration: (Theme.reduce_motion ? 120 : 200) / artBox.view.sp
            easing.type: Easing.BezierSpline
            easing.bezierCurve: artBox.view.easeOut
        }
    }

    // media.css:49–55 + workshop-apps.css:29. The filter operates on a
    // quarter-size cover, not on a copy stretched over the entire panel.
    readonly property Component backdropComponent: Component {
        Item {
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
                        source: artBox.view.track?.artUrl ?? ""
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
}
