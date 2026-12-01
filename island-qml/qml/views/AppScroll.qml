pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import com.monolith.island 1.0

// Scrolling page body shared by the app sub-views: children stack in a column with the 14px app gap
// (.app-stack, island.css: the pane padding comes from ViewHost). Report the full natural height;
// the island preset caps the viewport, and the Flickable handles the overflow. Children arrive one
// after another (polish.css "Staggered entry"): 30 ms apart (capped at 180 ms) with the 200 ms lift.
Item {
    id: root
    default property alias content: col.data
    property alias spacing: col.spacing
    implicitHeight: col.implicitHeight

    // cubic-bezier(.23, 1, .32, 1) (--ease-out)
    function easeOut(t) {
        if (t <= 0)
            return 0;
        if (t >= 1)
            return 1;
        let lo = 0, hi = 1, u = t;
        for (let i = 0; i < 18; ++i) {
            u = (lo + hi) / 2;
            const x = 3 * (1 - u) * (1 - u) * u * 0.23 + 3 * (1 - u) * u * u * 0.32 + u * u * u;
            if (x < t)
                lo = u;
            else
                hi = u;
        }
        return 3 * (1 - u) * u * u + u * u * u + 3 * (1 - u) * (1 - u) * u;
    }
    property real clock: 0
    NumberAnimation {
        id: enter
        target: root
        property: "clock"
        from: 0
        to: 380
        duration: 380
        onRunningChanged: {
            if (running)
                return;
            const kids = col.children;
            for (let i = 0; i < kids.length; ++i) {
                if (kids[i].transform.length > 0) {
                    kids[i].opacity = 1;
                    kids[i].transform = [];
                }
            }
        }
    }
    Component {
        id: lift
        Translate {}
    }
    Component.onCompleted: {
        if (Theme.reduce_motion)
            return;
        const kids = col.children;
        for (let i = 0; i < kids.length; ++i) {
            const child = kids[i];
            const delay = 30 * Math.min(i, 6);
            const tr = lift.createObject(child) as Translate;
            child.transform = [tr];
            child.opacity = Qt.binding(() => root.easeOut((root.clock - delay) / 200));
            tr.y = Qt.binding(() => 4 * (1 - root.easeOut((root.clock - delay) / 200)));
        }
        enter.start();
    }

    // Also used by pages that own their layout rather than using the app stack.
    component Pane: Flickable {
        id: pane
        property bool showThumb: true
        property color thumbColor: Theme.is_light ? "#66000000" : "#66ffffff"
        property real wheelTarget: 0
        signal wheelScrolled()
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick

        onVisibleChanged: if (!visible) wheelMotion.stop()
        onDraggingChanged: if (dragging) wheelMotion.stop()
        onHeightChanged: wheelMotion.stop()
        onContentHeightChanged: wheelMotion.stop()
        Connections {
            target: Theme
            function onReduce_motionChanged() {
                if (Theme.reduce_motion && wheelMotion.running) wheelMotion.complete();
            }
        }
        // WebKitGTK discrete wheel: floor(web-view height ^ (2/3)) CSS pixels
        // per notch, with an ease-out at about 1 px/ms in the measured range.
        readonly property real notch: Math.floor(Math.pow(Math.max(1, Window.height), 2 / 3))
        NumberAnimation {
            id: wheelMotion
            target: pane
            property: "contentY"
            easing.type: Easing.OutCubic
        }
        WheelHandler {
            target: null
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: function(event) {
                if (!event.pixelDelta.y && (!event.angleDelta.y || Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y))) {
                    event.accepted = false;
                    return;
                }
                const scroll = event.pixelDelta.y || event.angleDelta.y * (pane.notch / 120);
                const start = wheelMotion.running ? pane.wheelTarget : pane.contentY;
                const minY = pane.originY - pane.topMargin;
                const maxY = minY + Math.max(0, pane.contentHeight + pane.topMargin + pane.bottomMargin - pane.height);
                const end = Math.max(minY, Math.min(maxY, start - scroll));
                event.accepted = true; // overscroll-behavior: contain
                pane.wheelScrolled();
                if (end === start)
                    return;
                pane.cancelFlick();
                wheelMotion.stop();
                pane.wheelTarget = end;
                if (Theme.reduce_motion || event.pixelDelta.y) {
                    pane.contentY = end;
                } else {
                    wheelMotion.from = pane.contentY;
                    wheelMotion.to = end;
                    wheelMotion.duration = Math.min(200, Math.max(1, Math.round(Math.abs(end - pane.contentY))));
                    wheelMotion.start();
                }
            }
        }
        ScrollBar.vertical: ScrollBar {
            id: thumb
            parent: pane
            anchors.top: pane.top
            anchors.bottom: pane.bottom
            anchors.right: pane.right
            width: 10
            padding: 0
            minimumSize: Math.min(1, 18 / Math.max(1, height))
            policy: pane.showThumb ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
            hoverEnabled: true
            background: Item {}
            contentItem: Item {
                Rectangle {
                    anchors.right: parent.right
                    anchors.rightMargin: 2
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: thumb.hovered || thumb.pressed ? 6 : 3
                    radius: width / 2
                    color: pane.thumbColor
                    opacity: thumb.hovered || thumb.pressed ? 1 : .75
                }
            }
        }
    }

    Pane {
        anchors.fill: parent
        anchors.leftMargin: -6
        anchors.rightMargin: -6
        contentWidth: width
        contentHeight: col.implicitHeight
        Column {
            id: col
            x: 6
            width: parent.width - 12
            spacing: 14
        }
    }
}
