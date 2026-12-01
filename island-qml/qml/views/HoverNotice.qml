pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Layouts
import com.monolith.island 1.0

// Hover notice: the pending Hermes approval/clarify prompt (ApprovalNotice.tsx + approval-model.ts), else the
// newest notification popup. `active` tells IslandSurface whether to hide its placeholder card. The wanted
// surface size goes to the shell via Shell.report_hover_size (noticeHeight in approval-model.ts).
Item {
    id: root
    required property var viewData
    required property var notices
    property bool showStack: false
    property bool open: false
    readonly property bool presentingApproval: !open && (prompt !== null || waiting)
    readonly property var approval: root.viewData.approval
    readonly property var prompt: approval && approval.prompt ? approval.prompt : null
    readonly property bool waiting: !!(!prompt && approval && approval.waitingUnknown)
    readonly property Stack stackItem: stack.item as Stack
    readonly property bool keepingPopup: stackItem ? stackItem.hasRows : false
    readonly property bool active: presentingApproval || showStack
    implicitHeight: presentingApproval ? body.implicitHeight : stack.implicitHeight
    height: implicitHeight
    focus: !open
    Keys.onEscapePressed: event => {
        if (root.presentingApproval) {
            root.dismiss();
            event.accepted = true;
        } else event.accepted = false;
    }

    // approval-model.ts constants
    readonly property int armDelayMs: 450
    property bool armed: false
    property bool pending: false
    property bool expanded: false
    readonly property string promptId: prompt ? prompt.id : ""

    onPromptIdChanged: {
        armed = false;
        pending = false;
        expanded = false;
        if (promptId !== "" && !open)
            armTimer.restart();
    }
    Timer {
        id: armTimer
        interval: root.armDelayMs
        onTriggered: root.armed = true
    }

    Loader {
        active: Backend.test_mode === "p12s-probe" && root.presentingApproval && !!root.prompt
        sourceComponent: Item {
            id: approvalProbe
            property string previous: ""
            FrameAnimation {
                running: true
                onTriggered: {
                    if (!root.visible || !root.prompt || !root.prompt.answerable || choices.width <= 0) return;
                    const buttons = {};
                    for (const row of choices.children) {
                        if (!row.modelData || !row.width || !row.height) continue;
                        const p = row.mapToGlobal(row.width / 2, row.height / 2);
                        buttons[row.modelData.id] = [Math.round(p.x), Math.round(p.y)];
                    }
                    if (Object.keys(buttons).length !== root.prompt.choices.length) return;
                    const value = {id: root.promptId, text: root.prompt.text, armed: root.armed, pending: root.pending, buttons};
                    const signature = JSON.stringify({id: value.id, armed: value.armed, pending: value.pending});
                    if (approvalProbe.previous === signature) return;
                    approvalProbe.previous = signature;
                    value.at = Date.now();
                    value.visiblePopups = root.stackItem ? root.stackItem.hasRows : false;
                    console.log("P14N_LIVE_APPROVAL " + JSON.stringify(value));
                }
            }
        }
    }

    function needsExpand(text) {
        return text.split("\n").length > 3 || text.length > 150;
    }
    function noticeHeight() {
        const CHROME = 42, LINE = 16;
        if (waiting)
            return CHROME + 96;
        if (!prompt)
            return showStack || keepingPopup ? 42 + Math.ceil(implicitHeight) + 12 : 116;
        const p = prompt;
        const textLines = expanded ? 9 : Math.min(3, Math.max(1, p.text.split("\n").length));
        const expandRow = (needsExpand(p.text) || p.textTruncated) ? 22 : 0;
        const desc = p.description ? 20 : 0;
        const choices = p.answerable ? (p.kind === "clarify" ? p.choices.length * 34 : 40) : 0;
        const note = !p.answerable ? 40 : 0;
        return CHROME + 14 + 24 + textLines * LINE + 12 + expandRow + desc + choices + note + 14;
    }
    readonly property real wantW: active || keepingPopup ? 420 : 360
    readonly property real wantH: noticeHeight()

    function report() {
        // Never call back into Shell from inside one of its property notifications (the animator lock is held).
        Qt.callLater(root.doReport);
    }
    function doReport() {
        if (!open && (active || keepingPopup))
            Shell.report_hover_size(wantW, wantH);
    }
    onWantWChanged: report()
    onWantHChanged: report()
    onActiveChanged: report()

    function dismiss() {
        Shell.dispatch_intent(JSON.stringify({ type: "dismissPreview", rev: root.viewData.stateRev }));
    }
    function answer(choice) {
        if (!prompt || pending || !armed || !prompt.answerable || prompt.answered)
            return;
        const id = prompt.id;
        pending = true;
        root.viewData.call("approval_answer", { answer: { promptId: id, choice: choice.id } }, function (ok, state) {
            if (ok)
                root.viewData.acceptApproval(state);
            else if (root.promptId === id) {
                root.pending = false;
                root.notices.fail(state);
            }
        });
    }

    function styleColor(style) {
        if (style === "deny")
            return Theme.error;
        if (style === "always")
            return "#ff9f0a";
        return Theme.accent;
    }

    Item {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: implicitHeight
        anchors.leftMargin: 4
        anchors.topMargin: 2
        anchors.rightMargin: 4
        visible: root.presentingApproval
        implicitHeight: col.implicitHeight

        // Approval / clarify prompt
        ColumnLayout {
            id: col
            visible: root.prompt !== null || root.waiting
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: root.waiting ? "Hermes is waiting for you" : (root.prompt && root.prompt.kind === "clarify" ? "Hermes has a question" : "Hermes needs approval")
                    color: Theme.text
                    font.family: Theme.font_family
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    visible: root.prompt !== null && root.prompt.more > 0
                    text: root.prompt ? "+" + root.prompt.more + " more" : ""
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 11
                }
                // .approval-dismiss: quiet 24x24 button, --fs-title (15px) glyph at line-height 1, 6px radius.
                Rectangle {
                    id: dismissBtn
                    Layout.preferredWidth: 24
                    Layout.preferredHeight: 24
                    radius: 6
                    color: dmouse.containsMouse ? Theme.v_hover : "transparent"
                    Text {
                        anchors.centerIn: parent
                        text: "×"
                        color: Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 15
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 15
                    }
                    MouseArea {
                        id: dmouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.dismiss()
                    }
                    InstantTooltip {
                        target: dismissBtn
                        text: "Dismiss (Esc)"
                        shown: dmouse.containsMouse && !dmouse.pressed
                    }
                }
            }

            Rectangle {
                visible: root.prompt !== null
                Layout.fillWidth: true
                // .approval-text: padding 7px 9px + 1px border, 10px radius, 13px/16px mono.
                radius: 10
                color: Qt.rgba(0, 0, 0, 0.28)
                border.width: 1
                border.color: Theme.border
                implicitHeight: cmdText.implicitHeight + 16
                Text {
                    id: cmdText
                    anchors.fill: parent
                    anchors.margins: 8
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    text: root.prompt ? root.prompt.text : ""
                    textFormat: Text.PlainText
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    maximumLineCount: root.expanded ? 9 : 3
                    elide: Text.ElideRight
                    lineHeight: 16
                    lineHeightMode: Text.FixedHeight
                    color: Theme.text
                    font.family: Theme.mono_family
                    font.pixelSize: 13
                }
            }

            // .approval-expand: quiet button, align-self flex-start
            AppButton {
                visible: root.prompt !== null && (root.needsExpand(root.prompt.text) || root.prompt.textTruncated)
                variant: "quiet"
                text: root.expanded ? "Show less" : "Show all"
                onClicked: root.expanded = !root.expanded
            }

            Text {
                visible: !!root.prompt?.description
                Layout.fillWidth: true
                text: root.prompt ? root.prompt.description : ""
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 11
                elide: Text.ElideRight
            }

            // Choices (.approval-actions: gap 8, clarify = column gap 4; 32px buttons; once = primary, deny = danger)
            Flow {
                id: choices
                visible: root.prompt !== null && root.prompt.answerable
                Layout.fillWidth: true
                spacing: root.prompt && root.prompt.kind === "clarify" ? 4 : 8
                Repeater {
                    model: root.prompt && root.prompt.answerable ? root.prompt.choices : []
                    delegate: Rectangle {
                        id: ch
                        required property var modelData
                        readonly property bool clarify: root.prompt && root.prompt.kind === "clarify"
                        readonly property bool live: root.armed && !root.pending
                        readonly property bool hov: chMouse.containsMouse && live
                        readonly property string st: modelData.style
                        width: clarify ? choices.width : Math.max(60, (choices.width - 8 * (root.prompt.choices.length - 1)) / root.prompt.choices.length)
                        height: 32
                        radius: 6
                        color: st === "once" ? (hov ? Qt.tint(Theme.accent, Qt.rgba(0, 0, 0, 0.12)) : Theme.accent)
                             : st === "deny" ? Qt.alpha(Theme.error, hov ? 0.24 : 0.16)
                             : (hov ? Theme.v_hover : Theme.v_fill_hi)
                        opacity: root.pending ? 0.4 : (live ? 1 : 0.55)
                        scale: chMouse.pressed && live ? .97 : 1
                        Behavior on opacity {
                            enabled: !Theme.reduce_motion
                            NumberAnimation {
                                duration: Math.round(20000 / Math.min(200, Math.max(50, Theme.animation_speed)))
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: [.23, 1, .32, 1, 1, 1]
                            }
                        }
                        Behavior on scale {
                            enabled: !Theme.reduce_motion
                            NumberAnimation {
                                duration: Math.round((chMouse.pressed ? 12000 : 20000) / Math.min(200, Math.max(50, Theme.animation_speed)))
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: [.23, 1, .32, 1, 1, 1]
                            }
                        }
                        Text {
                            anchors.fill: parent
                            anchors.leftMargin: 13
                            anchors.rightMargin: 13
                            horizontalAlignment: ch.clarify ? Text.AlignLeft : Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: ch.modelData.label
                            elide: Text.ElideRight
                            color: ch.st === "once" ? Theme.background : (ch.st === "deny" ? Theme.error : Theme.text)
                            font.family: Theme.font_family
                            font.pixelSize: 13
                            font.weight: ch.st === "once" ? Font.DemiBold : Font.Normal
                        }
                        MouseArea {
                            id: chMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            // Pointer clicks only: keyboard activation never approves.
                            onClicked: root.answer(ch.modelData)
                        }
                    }
                }
            }

            // ApprovalNotice.tsx:55–58: waiting has two separate rows, unlike a read-only prompt.
            Text {
                visible: root.waiting
                Layout.fillWidth: true
                text: "This prompt can only be answered in the terminal."
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 11
                lineHeightMode: Text.FixedHeight
                lineHeight: 16.5
                wrapMode: Text.Wrap
            }
            AppButton {
                visible: root.waiting
                Layout.alignment: Qt.AlignLeft
                Layout.preferredHeight: 32
                variant: "quiet" // controls.css:14 (.approval-open)
                text: "Open terminal ↗"
                onClicked: Shell.select_view("terminal")
            }
            RowLayout {
                visible: root.prompt !== null && !root.prompt.answerable
                Layout.fillWidth: true
                spacing: 8
                Text {
                    Layout.fillWidth: true
                    text: root.prompt && root.prompt.note ? root.prompt.note : "Open the terminal to answer this"
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 11
                    wrapMode: Text.Wrap
                }
                AppButton {
                    Layout.preferredHeight: 32
                    visible: !!(root.prompt && !root.prompt.answered)
                    text: "Open terminal ↗"
                    onClicked: Shell.select_view("terminal")
                }
            }
        }

    }

    Loader {
        id: stack
        width: root.width
        active: !root.presentingApproval
        sourceComponent: Stack { viewData: root.viewData; notices: root.notices; parentHover: root.showStack; open: root.open }
    }

    // NotificationCards.tsx:140–185. Keep keyed delegates alive across snapshot
    // updates, including during exit. Only live rows participate in input.
    component Stack: Column {
        id: cards
        required property var viewData
        required property var notices
        property bool open: false
        property bool parentHover: false
        readonly property int limit: open ? 1 : 3
        readonly property var shown: open || parentHover ? viewData.shownPopups : []
        move: Transition {
            NumberAnimation {
                properties: "y"
                duration: Theme.reduce_motion ? 0 : cards.motionMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [.23, 1, .32, 1, 1, 1]
            }
        }
        readonly property bool hasRows: slots.count > 0
        readonly property int motionMs: Math.round(150 / Math.min(2, Math.max(.5, Theme.animation_speed / 100)))
        property bool initialized: false
        property var deferredIds: []
        property var heldIds: new Set()
        readonly property var pauseOwner: ({})
        spacing: 6

        function hold(id, value) {
            if (value === heldIds.has(id)) return;
            if (value) heldIds.add(id);
            else heldIds.delete(id);
            if (!deferredIds.includes(id)) pause(id, value);
        }

        function pause(id, value) {
            notices.setPopupPaused(viewData, pauseOwner, id, value);
        }

        function perform(op) {
            const notice = notices;
            viewData.changePopup(op, (ok, error) => { if (!ok) notice.fail(error); });
        }
        function invoke(notification, key) {
            if (notification.source !== "system") {
                const notice = notices;
                const data = viewData;
                data.call("island_dispatch", {intent: {type: "selectView", view: notification.appName === "Agents" ? "agents" : "notifications"}}, function(ok, error) {
                    if (!ok) notice.fail(error);
                    else data.changePopup({type: "dismiss", id: notification.id}, (done, err) => { if (!done) notice.fail(err); });
                });
            } else perform({type: "invoke", id: notification.id, key});
        }
        function removeRow(uid) {
            for (let i = 0; i < slots.count; ++i) {
                if (slots.get(i).uid !== uid) continue;
                if (slots.get(i).departing) slots.remove(i);
                break;
            }
        }
        function releasePauses() {
            for (const id of new Set([...deferredIds, ...heldIds]))
                pause(id, false);
        }
        function sync() {
            if (!initialized) return;
            const live = shown.slice(0, limit);
            const ids = new Set(live.map(p => p.notification.id));
            for (let i = slots.count - 1; i >= 0; --i) {
                if (ids.has(slots.get(i).uid)) continue;
                if (open) slots.remove(i, 1);
                else slots.setProperty(i, "departing", true);
            }
            for (let row = 0; row < live.length; ++row) {
                const uid = live[row].notification.id;
                let pos = row;
                // Keep exiting elements at their previous flow position until their fade completes.
                for (let i = 0; i <= pos && i < slots.count; ++i)
                    if (slots.get(i).departing && !ids.has(slots.get(i).uid)) pos++;
                let prev = -1;
                for (let i = 0; i < slots.count; ++i) if (slots.get(i).uid === uid) { prev = i; break; }
                if (prev < 0) slots.insert(Math.min(pos, slots.count), {uid, departing: false, enter: readyForEntry});
                else {
                    slots.setProperty(prev, "departing", false);
                    if (prev !== pos) slots.move(prev, Math.min(pos, slots.count - 1), 1);
                }
            }
            const deferred = open ? [] : shown.slice(limit).map(p => p.notification.id);
            for (const id of deferredIds) if (!deferred.includes(id) && !heldIds.has(id)) pause(id, false);
            for (const id of deferred) if (!deferredIds.includes(id) && !heldIds.has(id)) pause(id, true);
            deferredIds = deferred;
        }
        property bool readyForEntry: false
        onShownChanged: sync()
        onLimitChanged: sync()
        Component.onCompleted: {
            initialized = true;
            readyForEntry = open;
            sync();
            readyForEntry = true;
        }
        Component.onDestruction: releasePauses()
        ListModel { id: slots }

        RowLayout {
            visible: !!cards.notices.mutedNotice
            width: cards.width
            height: muteLabel.implicitHeight + 8 > undo.implicitHeight + 8 ? muteLabel.implicitHeight + 8 : undo.implicitHeight + 8
            spacing: 8
            Item { Layout.preferredWidth: 0 }
            Text {
                id: muteLabel
                Layout.minimumWidth: 0
                Layout.maximumWidth: Math.max(0, cards.width - undo.implicitWidth - 24)
                text: cards.notices.mutedNotice ? "Muted " + cards.notices.mutedNotice.app : ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.family: Theme.font_family
                font.pixelSize: 13
                color: Theme.text
            }
            AppButton {
                id: undo
                text: "Undo"
                onClicked: cards.notices.undoMute(cards.viewData)
                Loader {
                    active: Backend.test_mode === "p12s-probe" && undo.visible
                    sourceComponent: Item {
                        FrameAnimation {
                            running: true
                            onTriggered: {
                                if (Shell.animating || !undo.visible) return;
                                const p = undo.mapToGlobal(undo.width / 2, undo.height / 2);
                                console.log("P14N_LIVE_UNDO " + JSON.stringify({at: Date.now(), center: [Math.round(p.x), Math.round(p.y)]}));
                                running = false;
                            }
                        }
                    }
                }
            }
            Item { Layout.fillWidth: true }
        }
        Repeater {
            model: slots
            delegate: Item {
                id: entry
                required property string uid
                required property bool departing
                required property bool enter
                property var cached: null
                readonly property var current: cards.shown.find(p => p.notification.id === uid) || null
                onCurrentChanged: { if (current) cached = current; }
                width: cards.width
                height: card.implicitHeight + (cards.open ? 4 : 0)
                property real phase: 1
                property bool mounted: false
                onDepartingChanged: {
                    if (mounted) {
                        motion.to = departing ? 0 : 1;
                        motion.restart();
                    }
                }
                Component.onCompleted: {
                    mounted = true;
                    if (current) cached = current;
                    if (enter && !(cards.open && Theme.reduce_motion)) {
                        phase = 0;
                        motion.start();
                    }
                }
                NumberAnimation {
                    id: motion
                    target: entry; property: "phase"; to: 1
                    duration: cards.motionMs
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: [.23, 1, .32, 1, 1, 1]
                    onFinished: { if (entry.departing) cards.removeRow(entry.uid); }
                }
                NotificationCard {
                    id: card
                    popup: true
                    snapshot: entry.cached
                    row: entry.cached ? {item: entry.cached.notification} : null
                    canMute: true
                    redact: !!cards.viewData.settings.redactBodies
                    queued: cards.open ? Math.max(0, cards.shown.length - 1) : -1
                    enabled: !entry.departing
                    opacity: entry.phase
                    transformOrigin: Item.Top
                    y: Theme.reduce_motion ? 0 : (cards.open ? -4 : -8) * (1 - entry.phase)
                    scale: Theme.reduce_motion || cards.open ? 1 : .97 + .03 * entry.phase
                    onDismissRequested: cards.perform({type: "dismiss", id: entry.uid})
                    onActionInvoked: key => { if (entry.cached) cards.invoke(entry.cached.notification, key); }
                    onMuteRequested: (app, id) => cards.notices.mutePopup(cards.viewData, app, id)
                    onPauseRequested: paused => cards.hold(entry.uid, paused)
                    Component.onDestruction: { if (holding) cards.hold(entry.uid, false); }
                }
                Loader {
                    active: Backend.test_mode === "p12s-probe" && cards.open && !!card.row
                    sourceComponent: Item {
                        FrameAnimation {
                            running: true
                            onTriggered: {
                                if (!card.visible || !card.width || !card.height || !entry.phase || entry.departing) return;
                                const p = card.mapToGlobal(0, 0);
                                console.log("P14N_LIVE_BANNER " + JSON.stringify({at: Date.now(), id: entry.uid, phase: entry.phase, rect: [p.x, p.y, card.width, card.height], queued: card.queued, app: card.row.item.appName}));
                                if (entry.phase === 1) {
                                    card.grabToImage(image => image.saveToFile("p14n-banner-" + entry.uid + ".png"));
                                    running = false;
                                }
                            }
                        }
                    }
                }
                Loader {
                    active: Backend.test_mode === "p12s-probe" && !!card.hex && !cards.open
                    sourceComponent: Component {
                        Item {
                            id: probe
                            property bool captured: false
                            function find(item: Item, name: string): Item {
                                if (item.objectName === name) return item;
                                for (const child of item.children) {
                                    const match = find(child, name);
                                    if (match) return match;
                                }
                                return null;
                            }
                            function center(item: Item): var {
                                const p = item.mapToGlobal(item.width / 2, item.height / 2);
                                return [Math.round(p.x), Math.round(p.y)];
                            }
                            FrameAnimation {
                                running: !probe.captured
                                onTriggered: {
                                    if (Shell.animating || !card.visible || Shell.mode !== "hover") return;
                                    const hex = probe.find(card, "copy-hex");
                                    const rgb = probe.find(card, "copy-rgb");
                                    if (!hex || !rgb) return;
                                    probe.captured = true;
                                    card.grabToImage(result => result.saveToFile("p14n-colour.png"));
                                    const mute = probe.find(card, "notification-mute");
                                    console.log("P14N_LIVE_CARD " + JSON.stringify({id: entry.uid, width: card.width, height: card.height, hex: card.hex, rgb: card.rgb, hexButton: probe.center(hex), rgbButton: probe.center(rgb), muteButton: mute ? probe.center(mute) : null}));
                                }
                            }
                            Connections {
                                target: card
                                function onCopiedChanged() {
                                    if (card.copied)
                                        console.log("P14N_LIVE_COPIED " + JSON.stringify({text: card.copied, at: Date.now()}));
                                }
                                function onDismissRequested() {
                                    console.log("P14N_LIVE_DISMISS " + Date.now());
                                }
                            }
                        }
                    }
                }
            }
        }
        Controls.Button {
            id: overflow
            visible: !cards.open && cards.shown.length > cards.limit
            anchors.horizontalCenter: parent.horizontalCenter
            text: "+" + (cards.shown.length - cards.limit) + " more · Open history"
            implicitWidth: overflowLabel.implicitWidth + 26
            implicitHeight: 25.6
            padding: 0
            hoverEnabled: true
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            ButtonFeedback { id: feedback; down: overflow.down }
            background: Rectangle {
                radius: 6
                // controls.css:40–48 — inside focus edge, quiet at rest.
                color: overflow.hovered ? Theme.v_hover : "transparent"
                scale: feedback.pressScale
                border.width: overflow.visualFocus ? 2 : 0
                border.color: Theme.accent
                Behavior on color {
                    enabled: !Theme.reduce_motion
                    ColorAnimation {
                        duration: Math.round(150 / feedback.speed)
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: [.25, .1, .25, 1, 1, 1]
                    }
                }
            }
            contentItem: Text {
                id: overflowLabel
                text: overflow.text
                color: Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: 13
                // Match the small, pixel-hinted WebKit action label; the default
                // Qt distance field advances give this label a 4 px wider box.
                renderType: Text.NativeRendering
                font.hintingPreference: Font.PreferFullHinting
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                scale: feedback.pressScale
            }
            onClicked: cards.notices.selectView("notifications")
        }
    }
}
