pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Notifications history (NotificationsView.tsx + workshop-apps.css): toolbar (count, settings gear, Clear all),
// then one group per app: head (bell, name, count, Dismiss all) and a list of rows on --ui-surface (radius 10,
// padding 4 4 4 12): line (icon, title, x2 repeat, age, x button), body, passive action buttons.
Item {
    id: root
    required property var viewData

    readonly property var items: (root.viewData.notifications || []).map(n => redact
        ? Object.assign({}, n, {hidden: true, body: null, iconPng: null, actions: []}) : n)
    readonly property bool redact: !!viewData.settings.redactBodies
    readonly property bool dnd: !!viewData.settings.dnd
    readonly property string unavailable: {
        const status = viewData.notificationService;
        return status && !status.available && status.detail !== "starting" ? status.detail : "";
    }
    readonly property var groups: groupNotifications(items)
    property real nowMs: Date.now()

    implicitHeight: scroller.implicitHeight

    // service-reasons.ts: source-specific notifications and the monitor's detail codes.
    function serviceReason(raw) {
        const code = raw.trim();
        const known = {
            "starting": ["Starting…", true],
            "fetching": ["Loading…", true],
            "disabled": ["This is turned off.", true],
            "idle": ["Nothing to show right now.", true],
            "monitoring": ["Getting ready…", true],
            "unsupported": ["Not supported on this system."],
            "stopped": ["This service stopped. Restart Monolith to bring it back."],
            "bus-unavailable": ["Can’t reach the desktop message bus."],
            "no-notification-owner": ["No notification service is running."],
            "monitor-permission-denied": ["The desktop refused access to notifications."],
            "monitor-state-poisoned": ["Notification watching hit an internal error. Restart Monolith."],
            "start-failed": ["Notifications failed to start. Restart Monolith to try again."],
            "delivery-restarting": ["Notifications hit a problem and are restarting…", true],
            "delivery-stopped": ["Notifications stopped after repeated failures. Restart Monolith to bring them back."]
        };
        if (Object.prototype.hasOwnProperty.call(known, code))
            return { text: known[code][0], quiet: !!known[code][1], code: "" };
        if (code && !/^[a-z][a-z0-9]*(?:-[a-z0-9]+)*$/.test(code))
            return { text: code, quiet: false, code: "" };
        return { text: "Something went wrong with this service.", quiet: false, code: code };
    }

    // notification-groups.ts
    function groupNotifications(list) {
        const sorted = list.slice().sort((a, b) => b.receivedAt - a.receivedAt);
        const order = [];
        const map = new Map();
        for (const item of sorted) {
            let g = map.get(item.appName);
            if (!g) {
                g = { name: item.appName, count: 0, rows: [], folded: new Map() };
                map.set(item.appName, g);
                order.push(g);
            }
            g.count += 1;
            const foldable = item.actions.length === 0 && item.urgency !== "critical" && item.progress === null;
            const sig = foldable ? JSON.stringify([item.title, item.body, item.urgency]) : null;
            const twin = sig === null ? undefined : g.folded.get(sig);
            if (twin) {
                twin.ids.push(item.id);
                twin.count += 1;
                continue;
            }
            const row = { key: item.id, ids: [item.id], count: 1, item: item };
            g.rows.push(row);
            if (sig !== null)
                g.folded.set(sig, row);
        }
        return order.map(g => ({ name: g.name, count: g.count, rows: g.rows }));
    }

    // formatters.ts relativeAge
    function age(ts) {
        const s = Math.max(0, Math.floor((nowMs - ts) / 1000));
        if (s < 60)
            return "just now";
        if (s < 3600)
            return Math.floor(s / 60) + " min ago";
        if (s < 86400)
            return Math.floor(s / 3600) + " hr ago";
        return Math.floor(s / 86400) + " days ago";
    }

    function dismiss(ids) {
        for (const id of ids)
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

    // Quiet text button (controls.css quiet variant): transparent, secondary text, hover fill.
    component QuietButton: Rectangle {
        id: qb
        property string text
        signal clicked
        implicitWidth: qbText.implicitWidth + 26
        implicitHeight: 25.6
        radius: 6
        color: qbMouse.containsMouse ? Theme.v_hover : "transparent"
        Text {
            id: qbText
            anchors.centerIn: parent
            text: qb.text
            color: qbMouse.containsMouse ? Theme.text : Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 13
            lineHeightMode: Text.FixedHeight
            lineHeight: 15.6
        }
        MouseArea {
            id: qbMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: qb.clicked()
        }
    }

    AppScroll {
        id: scroller
        anchors.fill: parent
        spacing: 14

        // .app-toolbar
        Item {
            width: parent.width
            height: 28
            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: root.items.length + " notifications"
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 14
                lineHeightMode: Text.FixedHeight
                lineHeight: 21
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Rectangle {
                    id: gearBtn
                    width: 28
                    height: 28
                    radius: 6
                    color: gearMouse.containsMouse ? Theme.v_hover : "transparent"
                    IslandIcon {
                        anchors.centerIn: parent
                        name: "settings"
                        size: 16
                        tintColor: gearMouse.containsMouse ? Theme.text : Theme.text_secondary
                    }
                    MouseArea {
                        id: gearMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        Accessible.name: "Notification settings"
                        onClicked: root.viewData.openNotificationSettings()
                    }
                    InstantTooltip {
                        target: gearBtn
                        text: "Notification settings"
                        shown: gearMouse.containsMouse && !gearMouse.pressed
                    }
                }
                Pill {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Clear all"
                    enabledLook: root.items.length > 0
                    onClicked: root.viewData.call("notifications_clear", {})
                }
            }
        }

        // AppPrimitives.tsx:162–171, workshop-apps.css:11–18: full card, not the inline variant.
        Loader {
            width: parent.width
            active: root.unavailable !== ""
            visible: active
            sourceComponent: Rectangle {
                id: statusCard
                readonly property var status: root.serviceReason(root.unavailable)
                implicitHeight: statusBody.implicitHeight + 56
                radius: 16
                color: Theme.surface
                Accessible.role: Accessible.StatusBar
                Accessible.name: statusText.text
                Column {
                    id: statusBody
                    x: 18
                    y: 28
                    width: parent.width - 36
                    spacing: 10
                    IslandIcon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        name: "bell"
                        size: 32
                        // The island's amber and accent both resolve to the scheme accent.
                        tintColor: statusCard.status.quiet ? Theme.text_hint : Theme.accent
                    }
                    Text {
                        id: statusText
                        width: parent.width
                        text: statusCard.status.text + (statusCard.status.code ? " · " + statusCard.status.code : "")
                        textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignHCenter
                        color: Theme.text_hint
                        font.family: Theme.font_family
                        font.pixelSize: 13
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 19.5
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
        Rectangle {
            visible: root.dnd
            width: parent.width
            height: 40
            radius: 16
            color: Theme.v_fill
            border.color: Theme.v_stroke
            border.width: 1
            Row {
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                IslandIcon { name: "moon"; size: 18; tintColor: Theme.text }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Do Not Disturb · Notifications are quiet"
                    textFormat: Text.PlainText
                    font.family: Theme.font_family
                    font.pixelSize: 13
                    color: Theme.text
                }
            }
        }
        Column {
            visible: root.items.length === 0
            width: parent.width
            topPadding: 36
            bottomPadding: 36
            spacing: 8
            IslandIcon { anchors.horizontalCenter: parent.horizontalCenter; name: "bell"; size: 32; tintColor: Theme.accent }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "All caught up"
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 14
            }
        }

        Repeater {
            model: root.groups
            delegate: Column {
                id: group
                required property var modelData
                width: parent.width
                spacing: 4
                // .notification-group-head
                Item {
                    width: parent.width
                    height: 29.5
                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8
                            IslandIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "bell"
                                size: 17
                                tintColor: Theme.text
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: group.modelData.name
                                textFormat: Text.PlainText
                                color: Theme.text
                                font.family: Theme.font_family
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                lineHeightMode: Text.FixedHeight
                                lineHeight: 19.5
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: 3
                            text: group.modelData.count
                            color: Theme.text_hint
                            font.family: Theme.font_family
                            font.pixelSize: 11
                        }
                    }
                    QuietButton {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        visible: group.modelData.count > 1
                        text: "Dismiss all"
                        onClicked: root.dismiss(group.modelData.rows.reduce((a, r) => a.concat(r.ids), []))
                    }
                }
                Column {
                    width: parent.width
                    spacing: 4
                    Repeater {
                        model: group.modelData.rows
                        delegate: Rectangle {
                            id: nrow
                            required property var modelData
                            readonly property var item: modelData.item
                            width: (parent ? parent.width : 0)
                            height: 8 + rowCol.implicitHeight
                            radius: 10
                            color: Theme.surface
                            Column {
                                id: rowCol
                                x: 12
                                y: 4
                                width: parent.width - 16
                                // .notification-row-line (min-height 28, gap 8)
                                Item {
                                    width: parent.width
                                    height: 28
                                    Row {
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 8
                                        Rectangle {
                                            visible: nrow.item.iconPng !== null && nrow.item.iconPng !== ""
                                            width: 20
                                            height: 20
                                            radius: 4
                                            anchors.verticalCenter: parent.verticalCenter
                                            clip: true
                                            color: "transparent"
                                            Image {
                                                anchors.fill: parent
                                                source: /^(data:image\/(png|jpeg|webp);base64,[A-Za-z0-9+/=]+)$/.test(nrow.item.iconPng || "") ? nrow.item.iconPng : ""
                                                fillMode: Image.PreserveAspectFit
                                            }
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: nrow.item.title
                                            textFormat: Text.PlainText
                                            color: Theme.text
                                            font.family: Theme.font_family
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            lineHeightMode: Text.FixedHeight
                                            lineHeight: 19.5
                                        }
                                        Text {
                                            visible: nrow.modelData.count > 1
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "×" + nrow.modelData.count
                                            color: Theme.text_secondary
                                            font.family: Theme.font_family
                                            font.pixelSize: 11
                                        }
                                    }
                                    Row {
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 8
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: root.age(nrow.item.receivedAt)
                                            color: Theme.text_hint
                                            font.family: Theme.font_family
                                            font.pixelSize: 11
                                        }
                                        Rectangle {
                                            width: 28
                                            height: 28
                                            radius: 6
                                            color: xMouse.containsMouse ? Theme.v_hover : "transparent"
                                            Text {
                                                anchors.centerIn: parent
                                                text: "×"
                                                color: xMouse.containsMouse ? Theme.text : Theme.text_secondary
                                                font.family: Theme.font_family
                                                font.pixelSize: 15
                                            }
                                            MouseArea {
                                                id: xMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.dismiss(nrow.modelData.ids)
                                            }
                                        }
                                    }
                                }
                                Item {
                                    visible: nrow.item.hidden === true || !!nrow.item.body
                                    width: parent.width
                                    height: bodyText.implicitHeight + 8
                                    Text {
                                        id: bodyText
                                        width: parent.width - 12
                                        text: nrow.item.hidden === true ? "Content hidden" : (nrow.item.body || "")
                                        color: Theme.text_secondary
                                        font.family: Theme.font_family
                                        font.pixelSize: 13
                                        lineHeightMode: Text.FixedHeight
                                        lineHeight: 19.5
                                        wrapMode: Text.Wrap
                                        textFormat: Text.PlainText
                                    }
                                }
                                // .app-footer: passive mirror, buttons disabled (0.4)
                                Row {
                                    visible: nrow.item.actions.length > 0
                                    spacing: 8
                                    bottomPadding: 8
                                    Repeater {
                                        model: nrow.item.actions
                                        delegate: Pill {
                                            required property var modelData
                                            text: modelData.label
                                            enabledLook: false
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
