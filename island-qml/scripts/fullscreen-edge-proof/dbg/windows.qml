import QtQuick
import org.kde.kwin

// Debug only: print each activated window's identity and layer so the gate log shows what KWin saw.
Item {
    Connections {
        target: Workspace
        function onWindowActivated(w) {
            console.warn("FSDBG activated", w ? ["class=" + w.resourceClass, "name=" + w.resourceName, "caption=" + w.caption, "fullScreen=" + w.fullScreen, "dock=" + w.dock, "layer=" + w.layer, "popup=" + w.popupWindow, "osd=" + w.onScreenDisplay, "notif=" + w.notification].join(" | ") : "null");
        }
        function onWindowAdded(w) {
            console.warn("FSDBG added", "class=" + w.resourceClass, "caption=" + w.caption, "layer=" + w.layer, "geom=" + w.frameGeometry.x + "," + w.frameGeometry.y + " " + w.frameGeometry.width + "x" + w.frameGeometry.height);
        }
    }
    function stack() {
        const l = Workspace.stackingOrder.map(w => w.resourceClass + ":" + w.layer + ":" + w.frameGeometry.width + "x" + w.frameGeometry.height);
        console.warn("FSDBG stack bottom->top", l.join(" , "));
    }
    Timer { interval: 1000; running: true; repeat: true; onTriggered: parent.stack ? 0 : 0 }
}
