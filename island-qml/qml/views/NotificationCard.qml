pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Shapes
import com.monolith.island 1.0
import "../notices/NoticeModel.js" as Notices

// NotificationCards.tsx: retain row/dismiss/action for the existing hover host.
// The stack and open banner can supply the full Popup and own the operation queue.
Rectangle {
    id: card
    property var row
    property var snapshot: null
    property bool popup: false
    property bool redact: false
    property int queued: -1 // >= 0 is the open banner, even for Colour picker
    property bool canMute: false
    signal dismissRequested
    signal actionInvoked(string key)
    signal muteRequested(string app, string id)
    signal pauseRequested(bool paused)

    readonly property var item: row ? row.item : ({})
    readonly property string notificationId: item.id || ""
    readonly property bool banner: queued >= 0
    readonly property bool critical: item.urgency === "critical"
    readonly property string pickedHex: Notices.pickedHex(item)
    readonly property string hex: banner ? "" : pickedHex
    readonly property string rgb: {
        const v = parseInt(hex.slice(1), 16);
        return `rgb(${v >> 16 & 255}, ${v >> 8 & 255}, ${v & 255})`;
    }
    readonly property string bodyText: redact ? "" : (item.body || "")
    readonly property var actions: {
        const all = item.actions || [];
        if (!item.canInvokeActions) return [];
        const buttons = all.filter(a => a.key !== "default" && a.key !== "inline-reply").slice(0, 4);
        if (all.some(a => a.key === "inline-reply"))
            buttons.push({ key: "default", label: "Reply in app ↗" });
        return buttons;
    }
    readonly property bool interacting: hover.hovered || focusScope.activeFocus
    readonly property bool holding: visible && enabled && !hex && !!snapshot && interacting
    onHoldingChanged: pauseRequested(holding)

    onNotificationIdChanged: {
        // The P6 host reuses a single delegate. A late result must not dismiss its next row.
        copyRequest = 0;
        copied = "";
        dismissTimer.stop();
    }
    property int copyRequest: 0
    property string copyText: ""
    property string copied: ""
    function copy(value: string): void {
        dismissTimer.stop();
        copyText = value;
        copyRequest = Backend.invoke("terminal_copy", JSON.stringify({text: value}));
    }
    Connections {
        target: Backend
        enabled: card.copyRequest !== 0
        function onResult(requestId: int, ok: bool, payloadJson: string): void {
            if (requestId !== card.copyRequest) return;
            card.copyRequest = 0;
            card.copied = ok ? card.copyText : "failed";
            if (ok) dismissTimer.restart();
        }
    }
    Timer {
        id: dismissTimer
        interval: 650
        onTriggered: card.dismissRequested()
    }

    width: parent ? parent.width : 400
    implicitHeight: banner ? 36 : (popup ? 22 : 30) + column.implicitHeight
    height: implicitHeight
    radius: banner ? 10 : 16
    antialiasing: true
    color: banner ? Theme.surface : (popup ? Qt.alpha(Theme.text, .05) : Theme.background)
    border.width: critical || !popup || banner ? 1 : 0
    border.color: critical ? Theme.error : (banner ? Theme.border : Qt.alpha(Theme.accent, .24))
    Accessible.role: Accessible.StaticText
    Accessible.name: hex ? "Picked colour " + hex : (item.title || "")

    // FocusScope lets the card pause its countdown even when a child button has keyboard focus.
    FocusScope {
        id: focusScope
        anchors.fill: parent
        HoverHandler { id: hover }
        MouseArea {
            anchors.fill: parent
            enabled: !!card.hex
            cursorShape: Qt.PointingHandCursor
            onClicked: card.dismissRequested()
        }

        Column {
            id: column
            visible: !card.banner
            x: card.popup ? 12 : 15
            y: card.popup ? 10 : 15
            width: card.width - 2 * x
            RowLayout {
                width: column.width + 5.5 // close button's +2 / -7.5px inline margins
                height: 28
                spacing: 8
                Item {
                    Layout.preferredWidth: 26
                    Layout.preferredHeight: 26
                    Rectangle {
                        visible: !!card.hex
                        anchors.centerIn: parent
                        width: 14; height: 14; radius: 7
                        color: card.hex || "transparent"
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 42 / 255)
                    }
                    CardIcon { anchors.fill: parent; visible: !card.hex }
                }
                Text {
                    Layout.fillWidth: true
                    text: card.item.appName || ""
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 13
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                }
                Text {
                    text: card.hex ? "Click to close" : (card.critical ? "Critical" : "Now")
                    color: card.critical ? Theme.error : Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 11
                }
                MuteButton {}
                CloseButton { Layout.leftMargin: 2 }
            }

            Loader {
                width: column.width
                active: card.visible && !card.banner
                sourceComponent: card.hex ? colourBody : plainBody
                onLoaded: { if (card.hex) Notices.pingIcon("picker"); }
            }
        }

        Loader {
            anchors.fill: parent
            active: card.visible && card.banner
            sourceComponent: bannerBody
        }
        Loader {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            active: card.visible && !card.banner && !card.hex && !card.critical && !!card.snapshot && card.snapshot.remainingMs != null
            sourceComponent: countdown
        }
    }

    component CardIcon: Item {
        // IslandNotification.iconPng is already a data URI (NotificationCards.tsx:108).
        readonly property string png: (card.item.iconPng || "").startsWith("data:image/png;base64,") ? card.item.iconPng : ""
        Rectangle {
            visible: !parent.png
            anchors.fill: parent
            radius: 6
            color: Qt.alpha(Theme.accent, .12)
            Text {
                anchors.centerIn: parent
                text: (card.item.appName || "").slice(0, 1).toLocaleUpperCase()
                color: Theme.accent
                font.family: Theme.font_family
                font.pixelSize: 14
                font.weight: Font.DemiBold
                textFormat: Text.PlainText
            }
        }
        Image {
            anchors.fill: parent
            visible: status === Image.Ready
            source: parent.png
            fillMode: Image.PreserveAspectFit
            // `contain` before corner clipping, just like the CSS img box.
            layer.enabled: visible
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: iconMask
                maskThresholdMin: .5
                maskSpreadAtMin: .15
            }
        }
        Rectangle { id: iconMask; anchors.fill: parent; radius: 6; visible: false; layer.enabled: !!parent.png }
    }

    // controls.css:5–10,22,39–48. Only the paint scales, not the input target.
    component NoticeButton: Controls.Button {
        id: button
        property bool quiet: false
        property bool copySelected: false
        property bool bare: false
        property int labelSize: 13
        property color ink: copySelected ? Theme.background : (quiet ? Theme.text_secondary : Theme.text)
        readonly property real speed: Math.max(.5, Math.min(2, Theme.animation_speed / 100))
        property real pressScale: down && !Theme.reduce_motion ? .97 : 1
        Behavior on pressScale {
            enabled: !Theme.reduce_motion
            NumberAnimation {
                duration: Math.round((button.down ? 120 : 200) / button.speed)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [.23, 1, .32, 1, 1, 1]
            }
        }
        implicitWidth: label.implicitWidth + 26
        implicitHeight: 25.6
        padding: 0
        hoverEnabled: true
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: Rectangle {
            radius: 6
            scale: button.pressScale
            color: button.bare ? "transparent" : button.copySelected ? Theme.accent : button.hovered ? Theme.v_hover : button.quiet ? "transparent" : Theme.v_fill_hi
            border.width: button.visualFocus ? 2 : 0
            border.color: Theme.accent
            Behavior on color {
                enabled: !Theme.reduce_motion
                ColorAnimation {
                    duration: Math.round(150 / button.speed)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: [.25, .1, .25, 1, 1, 1]
                }
            }
        }
        contentItem: Text {
            id: label
            text: button.text
            color: button.ink
            scale: button.pressScale
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.family: Theme.font_family
            font.pixelSize: button.labelSize
            renderType: Text.NativeRendering
            font.hintingPreference: Font.PreferFullHinting
            elide: Text.ElideRight
            textFormat: Text.PlainText
        }
    }
    component MuteButton: NoticeButton {
        objectName: "notification-mute"
        visible: card.canMute
        opacity: card.interacting ? 1 : 0
        text: "Mute"
        ink: Theme.text_hint
        Accessible.name: "Mute " + card.item.appName
        labelSize: 11
        implicitHeight: 23.2
        onClicked: card.muteRequested(card.item.appName, card.notificationId)
    }
    component CloseButton: NoticeButton {
        id: close
        objectName: "notification-close"
        quiet: true
        implicitWidth: 26
        implicitHeight: 26
        Accessible.name: card.hex ? "Dismiss picked colour" : "Dismiss " + card.item.title
        contentItem: Item {
            Shape {
                anchors.centerIn: parent
                width: 11; height: 11
                scale: close.pressScale
                ShapePath {
                    strokeColor: close.ink
                    strokeWidth: 11 * 1.6 / 12
                    capStyle: ShapePath.RoundCap
                    fillColor: "transparent"
                    PathSvg { path: "M1.833 1.833L9.167 9.167 M9.167 1.833L1.833 9.167" }
                }
            }
        }
        onClicked: card.dismissRequested()
    }

    Component {
        id: colourBody
        Column {
            spacing: 8
            topPadding: 10
            RowLayout {
                width: card.width - 2 * column.x
                spacing: 12
                Rectangle {
                    id: swatch
                    objectName: "colour-card-swatch"
                    Layout.preferredWidth: 56
                    Layout.preferredHeight: 56
                    color: card.hex || "transparent"
                    border.color: Qt.rgba(1, 1, 1, 38 / 255)
                    border.width: 1
                    radius: Theme.reduce_motion ? 16 : 28
                    scale: Theme.reduce_motion ? 1 : .45
                    property real springTime: 0
                    opacity: 0
                    RectangularShadow {
                        anchors.fill: parent
                        z: -1
                        radius: swatch.radius
                        offset: Qt.vector2d(0, 4)
                        blur: 14
                        // RectangularShadow's finite kernel falls off faster than WebKit's
                        // 14px CSS box-shadow. Match the painted edge, with the same tint.
                        spread: 1.5
                        color: Qt.rgba(0, 0, 0, 1 / 3)
                    }
                    NumberAnimation {
                        target: swatch; property: "opacity"; running: true
                        from: 0; to: 1; duration: 120
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: [0, 0, .58, 1, 1, 1]
                    }
                    // Motion's underdamped spring (k=420, c=22, m=1, v0=0).
                    // Two properties have different rest tolerances in Motion.
                    FrameAnimation {
                        id: drop
                        running: !Theme.reduce_motion
                        onTriggered: {
                            const w = Math.sqrt(420 - 121);
                            const t = swatch.springTime = elapsedTime;
                            const e = Math.exp(-11 * t);
                            const sin = Math.sin(w * t);
                            const remaining = e * (Math.cos(w * t) + 11 / w * sin);
                            const speed = Math.abs(e * 420 / w * sin);
                            if (swatch.scale !== 1)
                                swatch.scale = .55 * Math.abs(remaining) <= .005 && .55 * speed <= .01 ? 1 : 1 - .55 * remaining;
                            if (swatch.radius !== 16)
                                swatch.radius = 12 * Math.abs(remaining) <= .5 && 12 * speed <= 2 ? 16 : 16 + 12 * remaining;
                            if (swatch.scale === 1 && swatch.radius === 16) stop();
                        }
                    }
                }
                Column {
                    id: values
                    Layout.fillWidth: true
                    spacing: 4
                    TextEdit {
                        objectName: "colour-card-hex"
                        width: values.width
                        height: 24.2
                        text: card.hex.toUpperCase()
                        color: Theme.text
                        readOnly: true; selectByMouse: true; activeFocusOnPress: false
                        font.family: Theme.mono_family
                        font.pixelSize: 22
                        font.weight: Font.DemiBold
                        font.letterSpacing: .44
                        textFormat: TextEdit.PlainText
                        TapHandler { onTapped: card.dismissRequested() }
                    }
                    TextEdit {
                        objectName: "colour-card-rgb"
                        width: values.width
                        height: 15.6
                        text: card.rgb
                        color: Theme.text_hint
                        readOnly: true; selectByMouse: true; activeFocusOnPress: false
                        font.family: Theme.mono_family
                        font.pixelSize: 13
                        textFormat: TextEdit.PlainText
                        TapHandler { onTapped: card.dismissRequested() }
                    }
                }
                Item {
                    id: copies
                    Layout.preferredWidth: Math.max(copyHex.implicitWidth, copyRgb.implicitWidth)
                    Layout.preferredHeight: copyButtons.implicitHeight
                    // The 6px gap is inside the copy region (TSX stopPropagation).
                    MouseArea { anchors.fill: parent }
                    Column {
                        id: copyButtons
                        anchors.fill: parent
                        spacing: 6
                        NoticeButton {
                            id: copyHex
                            objectName: "copy-hex"
                            width: copies.width
                            text: copySelected ? "Copied" : "Copy hex"
                            copySelected: card.copied === card.hex
                            onClicked: card.copy(card.hex)
                        }
                        NoticeButton {
                            id: copyRgb
                            objectName: "copy-rgb"
                            width: copies.width
                            text: copySelected ? "Copied" : "Copy rgb"
                            copySelected: card.copied === card.rgb
                            onClicked: card.copy(card.rgb)
                        }
                    }
                }
            }
            Text {
                objectName: "colour-card-error"
                visible: card.copied === "failed"
                width: card.width - 2 * column.x
                text: "Couldn't copy. The colour was copied when it was picked."
                wrapMode: Text.Wrap
                Accessible.role: Accessible.AlertMessage
                color: Theme.error
                font.family: Theme.font_family
                font.pixelSize: 13
            }
        }
    }

    Component {
        id: plainBody
        Column {
            NoticeButton {
                id: open
                width: card.width - 2 * column.x
                // The column already carries the 8px/2px content padding.
                // Reserve only the button's two 1px borders (controls.css).
                implicitHeight: message.implicitHeight + 2
                bare: true
                Accessible.name: "Open " + card.item.appName + ": " + card.item.title
                onClicked: card.actionInvoked("default")
                contentItem: Column {
                    id: message
                    topPadding: 8
                    bottomPadding: 2
                    spacing: 5
                    scale: open.pressScale
                    Text {
                        width: message.width
                        text: card.item.title || ""
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 19.6
                    }
                    Text {
                        visible: card.bodyText !== ""
                        width: message.width
                        text: card.bodyText
                        color: Theme.text_hint
                        font.family: Theme.font_family
                        font.pixelSize: 13
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 18.85
                    }
                }
            }
            Item { width: 1; height: 10; visible: card.actions.length > 0 }
            Flow {
                id: actionFlow
                width: card.width - 2 * column.x
                spacing: 6
                Repeater {
                    model: card.actions
                    NoticeButton {
                        required property var modelData
                        width: Math.min(implicitWidth, actionFlow.width)
                        text: modelData.label
                        onClicked: card.actionInvoked(modelData.key)
                    }
                }
            }
        }
    }

    Component {
        id: bannerBody
        RowLayout {
            anchors.fill: parent
            anchors.margins: 5
            anchors.leftMargin: 9
            anchors.rightMargin: 9
            spacing: 8
            NoticeButton {
                id: bannerOpen
                Layout.fillWidth: true
                implicitHeight: 22 // 20px icon plus the 1px transparent action border
                Accessible.name: "Open " + card.item.appName + ": " + card.item.title
                onClicked: {
                    if (card.pickedHex) card.dismissRequested();
                    else card.actionInvoked("default");
                }
                leftPadding: 1
                rightPadding: 1
                contentItem: RowLayout {
                    spacing: 8
                    scale: bannerOpen.pressScale
                    CardIcon { Layout.preferredWidth: 20; Layout.preferredHeight: 20 }
                    Text {
                        Layout.maximumWidth: bannerOpen.width * .3
                        text: (card.item.appName || "").replace(/[ \t\r\n\f]+/g, " ").trim()
                        color: Theme.text_hint
                        font.family: Theme.font_family
                        font.pixelSize: 13
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: card.bodyText === ""
                        Layout.minimumWidth: 0
                        text: (card.item.title || "").replace(/[ \t\r\n\f]+/g, " ").trim()
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 13
                        font.weight: Font.Bold
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        visible: card.bodyText !== ""
                        // notification-cards.css:39 — nowrap collapses HTML whitespace.
                        text: card.bodyText.replace(/[ \t\r\n\f]+/g, " ").trim()
                        color: Theme.text_hint
                        font.family: Theme.font_family
                        font.pixelSize: 13
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                    }
                }
            }
            Text {
                visible: card.queued > 0
                text: "+" + card.queued
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 11
            }
            MuteButton {}
            CloseButton {}
        }
    }
    Component {
        id: countdown
        Rectangle {
            id: track
            height: 2
            color: Qt.rgba(1, 1, 1, 10 / 255)
            readonly property real remaining: card.snapshot ? (card.snapshot.remainingMs || 0) : 0
            readonly property real total: card.snapshot ? (card.snapshot.ttlMs || 1) : 1
            readonly property bool backendPaused: !!(card.snapshot && card.snapshot.paused)
            readonly property bool held: card.holding || backendPaused
            function sync(): void {
                decay.stop();
                bar.fraction = Math.min(1, track.remaining / track.total);
                if (!track.held && bar.fraction > 0) decay.start();
            }
            onRemainingChanged: sync()
            onTotalChanged: sync()
            // TSX keys the countdown on (remainingMs, paused). Rust may
            // toggle paused without changing remainingMs.
            onBackendPausedChanged: sync()
            onHeldChanged: {
                if (decay.running) decay.paused = held;
                else if (!held && bar.fraction > 0) decay.start();
            }
            Component.onCompleted: sync()
            Rectangle {
                id: bar
                property real fraction: 0
                width: track.width * fraction
                height: track.height
                color: Theme.accent
            }
            NumberAnimation { id: decay; target: bar; property: "fraction"; to: 0; duration: Math.round(track.remaining) }
        }
    }
}
