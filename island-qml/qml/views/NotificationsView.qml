pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

// Notifications history (NotificationsView.tsx): grouped by app, newest first, identical repeats folded
// into a counted row (notification-groups.ts), per-row dismiss and Clear all.
Item {
    id: root
    required property var viewData

    readonly property var groups: groupNotifications(root.viewData.notifications)
    property real nowMs: Date.now()

    implicitHeight: Math.max(120, Math.min(420, list.contentHeight + 52))

    // notification-groups.ts
    function groupNotifications(items) {
        const sorted = (items || []).slice().sort((a, b) => b.receivedAt - a.receivedAt);
        const order = [];
        const map = {};
        for (const item of sorted) {
            let g = map[item.appName];
            if (!g) {
                g = { name: item.appName, count: 0, rows: [], folded: {} };
                map[item.appName] = g;
                order.push(g);
            }
            g.count += 1;
            const foldable = item.actions.length === 0 && item.urgency !== "critical" && item.progress === null;
            const sig = foldable ? JSON.stringify([item.title, item.body, item.urgency]) : null;
            const twin = sig === null ? undefined : g.folded[sig];
            if (twin) {
                twin.ids.push(item.id);
                twin.count += 1;
                continue;
            }
            const row = { key: item.id, ids: [item.id], count: 1, item: item };
            g.rows.push(row);
            if (sig !== null)
                g.folded[sig] = row;
        }
        return order.map(g => ({ name: g.name, count: g.count, rows: g.rows }));
    }

    // Flatten to header + row entries for one ListView
    readonly property var flat: {
        const out = [];
        for (const g of groups) {
            out.push({ kind: "header", name: g.name, count: g.count });
            for (const r of g.rows)
                out.push({ kind: "row", row: r });
        }
        return out;
    }

    function age(ts) {
        const s = Math.max(0, Math.floor((nowMs - ts) / 1000));
        if (s < 60)
            return "now";
        if (s < 3600)
            return Math.floor(s / 60) + "m";
        if (s < 86400)
            return Math.floor(s / 3600) + "h";
        return Math.floor(s / 86400) + "d";
    }

    function dismiss(row) {
        for (const id of row.ids)
            root.viewData.call("notifications_dismiss", { id: id });
    }

    Timer {
        interval: 30000
        repeat: true
        running: root.visible
        onTriggered: root.nowMs = Date.now()
    }
    Component.onCompleted: root.viewData.call("notifications_list", {}, function (ok, items) {
        if (ok && Array.isArray(items))
            root.viewData.notifications = items;
    })

    RowLayout {
        id: head
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: 28
        Text {
            text: root.viewData.notifications.length === 0 ? "" : (root.viewData.notifications.length + (root.viewData.notifications.length === 1 ? " notification" : " notifications"))
            color: Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 12
        }
        Item { Layout.fillWidth: true }
        Rectangle {
            visible: root.viewData.notifications.length > 0
            Layout.preferredWidth: clearText.implicitWidth + 24
            Layout.preferredHeight: 24
            radius: 12
            color: clearMouse.containsMouse ? Theme.v_hover : Theme.v_fill_soft
            border.width: 1
            border.color: Theme.v_stroke
            Text {
                id: clearText
                anchors.centerIn: parent
                text: "Clear all"
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: 12
            }
            MouseArea {
                id: clearMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.viewData.call("notifications_clear", {})
            }
        }
    }

    Text {
        visible: root.viewData.notifications.length === 0
        anchors.centerIn: parent
        text: "You're all caught up"
        color: Theme.text_secondary
        font.family: Theme.font_family
        font.pixelSize: 13
    }

    ListView {
        id: list
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: head.bottom
        anchors.bottom: parent.bottom
        anchors.topMargin: 6
        clip: true
        spacing: 6
        model: root.flat
        delegate: Loader {
            id: entry
            required property var modelData
            width: list.width
            sourceComponent: modelData.kind === "header" ? headerComp : rowComp
            Component {
                id: headerComp
                Text {
                    topPadding: 4
                    text: entry.modelData.name.toUpperCase() + (entry.modelData.count > 1 ? "  ·  " + entry.modelData.count : "")
                    color: Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.4
                }
            }
            Component {
                id: rowComp
                NotificationCard {
                    row: entry.modelData.row
                    onDismissRequested: root.dismiss(entry.modelData.row)
                    nowMs: root.nowMs
                }
            }
        }
    }
}
