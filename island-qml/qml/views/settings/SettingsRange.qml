pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import com.monolith.island 1.0

// Capsule range slider with local draft while dragging (DraftRange semantics from AppPrimitives.tsx)
Item {
    id: root

    property real value: 0
    property real minimumValue: 0
    property real maximumValue: 100
    property real stepSize: 1
    property bool live: true
    property int throttleMs: 90
    property bool controlEnabled: true
    property string unit: ""
    property bool showOutput: true

    signal drafted(var draftVal) // number or null
    signal committed(real val, bool isFinal)

    implicitHeight: 20
    implicitWidth: showOutput ? 295 : 220
    opacity: controlEnabled ? 1.0 : 0.4

    readonly property real motionSpeed: Math.max(0.5, Math.min(2, Theme.animation_speed / 100))
    property real draftValue: value
    property real shownRatio: ratioFor(draftValue)
    Behavior on shownRatio {
        enabled: !root.dragging && !Theme.reduce_motion
        NumberAnimation {
            duration: Math.round(180 / root.motionSpeed)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
        }
    }
    property bool dragging: false
    property real lastFlushMs: 0
    property bool hasPending: false
    property real pendingVal: 0
    property bool hasSentLive: false
    property real sentLiveVal: 0

    onValueChanged: {
        if (!dragging) {
            draftValue = value;
        }
    }

    function snapValue(raw) {
        const clamped = Math.max(minimumValue, Math.min(maximumValue, raw));
        if (stepSize <= 0) return clamped;
        const steps = Math.round((clamped - minimumValue) / stepSize);
        const snapped = minimumValue + steps * stepSize;
        // Avoid float drift like 0.30000000000000004
        const decimals = stepSize < 1 ? 2 : 0;
        return Number(Math.max(minimumValue, Math.min(maximumValue, snapped)).toFixed(decimals));
    }

    function ratioFor(v) {
        if (maximumValue <= minimumValue) return 0;
        return Math.max(0, Math.min(1, (v - minimumValue) / (maximumValue - minimumValue)));
    }

    function flush(isFinal) {
        throttleTimer.stop();
        if (!hasPending) return;
        const v = pendingVal;
        hasPending = false;
        lastFlushMs = Date.now();
        if (!isFinal) {
            hasSentLive = true;
            sentLiveVal = v;
        }
        committed(v, isFinal);
    }

    function applyDragX(mx) {
        const w = Math.max(1, trackWrap.width);
        const frac = Math.max(0, Math.min(1, mx / w));
        const next = snapValue(minimumValue + frac * (maximumValue - minimumValue));
        draftValue = next;
        pendingVal = next;
        hasPending = true;
        drafted(next);
        if (!live) return;
        const wait = throttleMs - (Date.now() - lastFlushMs);
        if (wait <= 0) {
            flush(false);
        } else if (!throttleTimer.running) {
            throttleTimer.interval = Math.max(10, wait);
            throttleTimer.start();
        }
    }

    function finishDrag() {
        if (!dragging) return;
        dragging = false;
        if (!hasPending && hasSentLive) {
            pendingVal = sentLiveVal;
            hasPending = true;
        }
        hasSentLive = false;
        flush(true);
        drafted(null);
    }

    function formatOut(v) {
        const numText = stepSize < 1 ? Number(v).toFixed(1) : String(Math.round(v));
        return numText + unit;
    }

    Timer {
        id: throttleTimer
        repeat: false
        onTriggered: root.flush(false)
    }

    // The part of a w-wide fill that lies inside a W x h stadium of radius r (h = 2r), as SVG path data.
    function fillSvg(w, W, h, r): string {
        if (w <= 0 || W < 2 * r)
            return "";
        w = Math.min(w, W);
        if (w < r) {
            const dy = Math.sqrt(r * r - (r - w) * (r - w));
            return "M " + w + " " + (r - dy) + " A " + r + " " + r + " 0 0 0 " + w + " " + (r + dy) + " Z";
        }
        if (w <= W - r)
            return "M " + r + " 0 L " + w + " 0 L " + w + " " + h + " L " + r + " " + h + " A " + r + " " + r + " 0 0 1 " + r + " 0 Z";
        const dx = w - (W - r);
        const dy = Math.sqrt(Math.max(0, r * r - dx * dx));
        return "M " + r + " 0 L " + (W - r) + " 0 A " + r + " " + r + " 0 0 1 " + w + " " + (r - dy)
            + " L " + w + " " + (r + dy) + " A " + r + " " + r + " 0 0 1 " + (W - r) + " " + h
            + " L " + r + " " + h + " A " + r + " " + r + " 0 0 1 " + r + " 0 Z";
    }

    Item {
        id: trackWrap
        anchors.left: parent.left
        anchors.right: outputLabel.visible ? outputLabel.left : parent.right
        anchors.rightMargin: outputLabel.visible ? 12 : 0
        anchors.verticalCenter: parent.verticalCenter
        height: 20

        Rectangle {
            id: track
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: 14
            radius: 10
            color: Theme.v_track
            // A rounded Rectangle's clip is rectangular in Qt Quick, so the fill is drawn pre-cut to the
            // stadium (fillSvg) and hover/drag swell uses Scale without moving the hitbox (range.css:76-82).
            transform: Scale {
                origin.x: track.width / 2
                origin.y: track.height / 2
                yScale: Theme.reduce_motion ? 1 : (root.dragging || dragArea.containsMouse ? 1.428571 : 1)
                Behavior on yScale {
                    enabled: !Theme.reduce_motion
                    NumberAnimation {
                        duration: Math.round(120 / root.motionSpeed)
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
                    }
                }
            }

            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeWidth: -1
                    fillColor: Theme.accent
                    PathSvg { path: root.fillSvg(root.shownRatio * track.width, track.width, track.height, Math.min(track.radius, track.height / 2)) }
                }
            }

            Rectangle {
                id: grip
                x: 3 + root.shownRatio * (track.width - 6) - 1.5
                width: 3
                height: track.height / 2
                radius: 1
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.is_light ? "#ffffff" : Theme.background
            }
        }

        MouseArea {
            id: dragArea
            anchors.fill: parent
            enabled: root.controlEnabled
            hoverEnabled: true
            preventStealing: true
            cursorShape: root.controlEnabled ? Qt.SizeHorCursor : Qt.ArrowCursor
            onPressed: function(mouse) {
                root.dragging = true;
                root.applyDragX(mouse.x);
            }
            onPositionChanged: function(mouse) {
                if (root.dragging) {
                    root.applyDragX(mouse.x);
                }
            }
            onReleased: root.finishDrag()
            onCanceled: root.finishDrag()
        }
    }

    Text {
        id: outputLabel
        visible: root.showOutput
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: 63
        horizontalAlignment: Text.AlignRight
        text: root.formatOut(root.draftValue)
        color: Theme.text_secondary
        font.family: Theme.font_family
        font.pixelSize: 13
        lineHeightMode: Text.FixedHeight
        lineHeight: 19.5
        font.features: ({ "tnum": 1 })
    }
}
