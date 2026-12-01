pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import com.monolith.island 1.0

// Vertical (or horizontal) app pane: WebKitGTK-matched wheel tween plus the overlay scrollbar.
// Used by AppScroll and by pages that own their layout.
Flickable {
    id: pane
    property bool showThumb: true
    property color thumbColor: "#75ffffff"
    property real wheelTarget: 0
    signal wheelScrolled()
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    flickableDirection: Flickable.VerticalFlick

    onVisibleChanged: if (!visible) {
        wheelMotion.stop();
        hideThumb.stop();
        fadeThumb.stop();
        thumb.reveal = 0;
    }
    onContentYChanged: if (visible && verticalThumb) thumb.wake()
    onContentXChanged: if (visible && !verticalThumb) thumb.wake()
    readonly property bool verticalThumb: flickableDirection !== Flickable.HorizontalFlick
    onDraggingChanged: if (dragging) wheelMotion.stop()
    onHeightChanged: wheelMotion.stop()
    onContentHeightChanged: wheelMotion.stop()
    onContentWidthChanged: wheelMotion.stop()
    onWidthChanged: wheelMotion.stop()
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
        property: pane.verticalThumb ? "contentY" : "contentX"
        easing.type: Easing.OutCubic
    }
    WheelHandler {
        target: null
        orientation: pane.verticalThumb ? Qt.Vertical : Qt.Horizontal
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: function(event) {
            const vertical = pane.verticalThumb;
            const pixels = vertical ? event.pixelDelta.y : event.pixelDelta.x;
            const degrees = vertical ? event.angleDelta.y : event.angleDelta.x;
            const cross = vertical ? event.angleDelta.x : event.angleDelta.y;
            if (!pixels && (!degrees || Math.abs(cross) > Math.abs(degrees))) {
                event.accepted = false;
                return;
            }
            const scroll = pixels || degrees * (pane.notch / 120);
            const current = vertical ? pane.contentY : pane.contentX;
            const start = wheelMotion.running ? pane.wheelTarget : current;
            const min = vertical ? pane.originY - pane.topMargin : pane.originX - pane.leftMargin;
            const range = vertical ? pane.contentHeight + pane.topMargin + pane.bottomMargin - pane.height
                : pane.contentWidth + pane.leftMargin + pane.rightMargin - pane.width;
            const end = Math.max(min, Math.min(min + Math.max(0, range), start - scroll));
            event.accepted = true; // overscroll-behavior: contain
            pane.wheelScrolled();
            if (end === start)
                return;
            pane.cancelFlick();
            wheelMotion.stop();
            pane.wheelTarget = end;
            if (Theme.reduce_motion || pixels) {
                if (vertical) pane.contentY = end;
                else pane.contentX = end;
            } else {
                wheelMotion.from = current;
                wheelMotion.to = end;
                wheelMotion.duration = Math.min(200, Math.max(1, Math.round(Math.abs(end - current) * .9)));
                wheelMotion.start();
            }
        }
    }
    ScrollBar.vertical: pane.verticalThumb ? thumb : null
    ScrollBar.horizontal: pane.verticalThumb ? null : thumb
    ScrollBar {
        id: thumb
        objectName: "appScrollThumb"
        parent: pane
        x: pane.verticalThumb ? pane.width - width : 0
        y: pane.verticalThumb ? 0 : pane.height - height
        width: pane.verticalThumb ? 10 : pane.width
        height: pane.verticalThumb ? pane.height : 10
        padding: 0
        minimumSize: Math.min(1, 18 / Math.max(1, pane.verticalThumb ? height : width))
        policy: pane.showThumb ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
        enabled: pane.showThumb && size < 1
        hoverEnabled: true
        property real reveal: 0
        readonly property bool expanded: hovered || pressed
        function wake() {
            if (!enabled) return;
            fadeThumb.stop();
            reveal = 1;
            if (expanded) hideThumb.stop();
            else hideThumb.restart();
        }
        onExpandedChanged: wake()
        background: Rectangle {
            visible: thumb.expanded && thumb.enabled
            color: "#24000000"
        }
        contentItem: Item {
            Rectangle {
                objectName: "appScrollThumbInk"
                x: pane.verticalThumb ? parent.width - width - 2 : 0
                y: pane.verticalThumb ? 0 : parent.height - height - 2
                width: pane.verticalThumb ? (thumb.expanded ? 6 : 3) : parent.width
                height: pane.verticalThumb ? parent.height : (thumb.expanded ? 6 : 3)
                radius: Math.min(width, height) / 2
                color: pane.thumbColor
                border.width: 1
                border.color: "#33000000"
                opacity: thumb.reveal * (thumb.expanded ? 1 : .55)
            }
        }
    }
    Timer {
        id: hideThumb
        interval: 3700
        onTriggered: if (Theme.reduce_motion) thumb.reveal = 0; else fadeThumb.start()
    }
    NumberAnimation {
        id: fadeThumb
        target: thumb
        property: "reveal"
        to: 0
        duration: 350
    }
}
