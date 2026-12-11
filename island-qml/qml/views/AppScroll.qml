pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0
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

    function sideEntranceSections() {
        return col.children.map(child => [child]);
    }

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
        if (Theme.reduce_motion || (Shell.view_navigated && Theme.page_transition !== "none"))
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

    AppScrollPane {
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
