pragma ComponentBehavior: Bound
import QtQuick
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

    property real draftValue: value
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

    Item {
        id: trackWrap
        anchors.left: parent.left
        anchors.right: outputLabel.visible ? outputLabel.left : parent.right
        anchors.rightMargin: outputLabel.visible ? 12 : 0
        anchors.verticalCenter: parent.verticalCenter
        height: 20

        Rectangle {
            id: track
            readonly property real trackH: root.dragging || dragArea.containsMouse ? 20 : 14
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: trackH
            radius: 10
            color: Theme.v_track
            clip: true

            Behavior on height {
                enabled: !Theme.reduce_motion
                NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
            }

            Rectangle {
                id: fillRect
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                radius: Math.min(parent.radius, width / 2)
                width: Math.max(0, parent.width * root.ratioFor(root.draftValue))
                color: Theme.accent

                Behavior on width {
                    enabled: !root.dragging && !Theme.reduce_motion
                    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                }
            }

            Rectangle {
                id: grip
                readonly property real inset: 4
                width: 3
                height: parent.height * 0.5
                radius: 1.5
                anchors.verticalCenter: parent.verticalCenter
                x: Math.max(inset, Math.min(parent.width - inset - width, fillRect.width - inset - width))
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
        font.features: ({ "tnum": 1 })
    }
}
