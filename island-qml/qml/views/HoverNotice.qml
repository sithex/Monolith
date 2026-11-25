pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

// Hover notice: the pending Hermes approval/clarify prompt (ApprovalNotice.tsx + approval-model.ts), else the
// newest notification popup. `active` tells IslandSurface whether to hide its placeholder card. The wanted
// surface size goes to the shell via Shell.report_hover_size (noticeHeight in approval-model.ts).
Item {
    id: root
    required property var viewData

    readonly property var approval: root.viewData.approval
    readonly property var prompt: approval && approval.prompt ? approval.prompt : null
    readonly property bool waiting: !prompt && approval && approval.waitingUnknown
    readonly property var popup: root.viewData.shownPopups.length > 0 ? root.viewData.shownPopups[0] : null
    readonly property bool active: prompt !== null || waiting || popup !== null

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
        if (promptId !== "")
            armTimer.restart();
    }
    Timer {
        id: armTimer
        interval: root.armDelayMs
        onTriggered: root.armed = true
    }

    function needsExpand(text) {
        return text.split("\n").length > 3 || text.length > 150;
    }
    function noticeHeight() {
        const CHROME = 42, LINE = 16;
        if (waiting)
            return CHROME + 96;
        if (!prompt)
            return popup ? 42 + 14 + body.implicitHeight : 116;
        const p = prompt;
        const textLines = expanded ? 9 : Math.min(3, Math.max(1, p.text.split("\n").length));
        const expandRow = (needsExpand(p.text) || p.textTruncated) ? 22 : 0;
        const desc = p.description ? 20 : 0;
        const choices = p.answerable ? (p.kind === "clarify" ? p.choices.length * 34 : 40) : 0;
        const note = !p.answerable ? 40 : 0;
        return CHROME + 14 + 24 + textLines * LINE + 12 + expandRow + desc + choices + note + 14;
    }
    readonly property real wantW: (prompt || waiting) ? 420 : 360
    readonly property real wantH: noticeHeight()

    function report() {
        // Never call back into Shell from inside one of its property notifications (the animator lock is held).
        Qt.callLater(root.doReport);
    }
    function doReport() {
        if (active)
            Shell.report_hover_size(wantW, wantH);
    }
    onWantWChanged: report()
    onWantHChanged: report()
    onActiveChanged: report()

    function dismiss() {
        Shell.dispatch_intent(JSON.stringify({ type: "dismissPreview", rev: root.viewData.stateRev }));
    }
    function answer(choice, detailOk) {
        if (!prompt || pending || !armed || !prompt.answerable || prompt.answered)
            return;
        pending = true;
        root.viewData.call("approval_answer", { answer: { promptId: prompt.id, choice: choice.id } }, function (ok) {
            if (!ok)
                root.pending = false;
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
        anchors.leftMargin: 4
        anchors.rightMargin: 4
        implicitHeight: popupCard.visible ? popupCard.implicitHeight : col.implicitHeight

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
                Rectangle {
                    Layout.preferredWidth: 24
                    Layout.preferredHeight: 24
                    radius: 8
                    color: dmouse.containsMouse ? Theme.v_hover : "transparent"
                    Text {
                        anchors.centerIn: parent
                        text: "×"
                        color: Theme.text_secondary
                        font.pixelSize: 16
                    }
                    MouseArea {
                        id: dmouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.dismiss()
                    }
                }
            }

            Rectangle {
                visible: root.prompt !== null
                Layout.fillWidth: true
                radius: 12
                color: Qt.rgba(0, 0, 0, 0.28)
                border.width: 1
                border.color: Theme.border
                implicitHeight: cmdText.implicitHeight + 14
                Text {
                    id: cmdText
                    anchors.fill: parent
                    anchors.margins: 7
                    anchors.leftMargin: 9
                    text: root.prompt ? root.prompt.text : ""
                    textFormat: Text.PlainText
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    maximumLineCount: root.expanded ? 9 : 3
                    elide: Text.ElideRight
                    lineHeight: 16
                    lineHeightMode: Text.FixedHeight
                    color: Theme.text
                    font.family: Theme.mono_family
                    font.pixelSize: 12
                }
            }

            Text {
                visible: root.prompt !== null && (root.needsExpand(root.prompt.text) || root.prompt.textTruncated)
                text: root.expanded ? "Show less" : "Show all"
                color: Theme.accent
                font.family: Theme.font_family
                font.pixelSize: 12
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.expanded = !root.expanded
                }
            }

            Text {
                visible: root.prompt !== null && root.prompt.description !== ""
                Layout.fillWidth: true
                text: root.prompt ? root.prompt.description : ""
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 11
                elide: Text.ElideRight
            }

            // Choices
            Flow {
                id: choices
                visible: root.prompt !== null && root.prompt.answerable
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: root.prompt && root.prompt.answerable ? root.prompt.choices : []
                    delegate: Rectangle {
                        id: ch
                        required property var modelData
                        readonly property bool clarify: root.prompt && root.prompt.kind === "clarify"
                        readonly property bool live: root.armed && !root.pending
                        width: clarify ? choices.width : Math.max(60, (choices.width - 6 * (root.prompt.choices.length - 1)) / root.prompt.choices.length)
                        height: 32
                        radius: 10
                        color: chMouse.containsMouse && live ? Theme.v_hover : Theme.v_fill_soft
                        border.width: 1
                        border.color: live ? root.styleColor(modelData.style) : Theme.v_stroke
                        opacity: live ? 1 : 0.55
                        Text {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            horizontalAlignment: ch.clarify ? Text.AlignLeft : Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: ch.modelData.label
                            elide: Text.ElideRight
                            color: Theme.text
                            font.family: Theme.font_family
                            font.pixelSize: 12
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

            RowLayout {
                visible: root.waiting || (root.prompt !== null && !root.prompt.answerable)
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: root.waiting ? "This prompt can only be answered in the terminal." : (root.prompt && root.prompt.note ? root.prompt.note : "Open the terminal to answer this")
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 11
                    wrapMode: Text.Wrap
                }
                Rectangle {
                    Layout.preferredWidth: openText.implicitWidth + 20
                    Layout.preferredHeight: 32
                    radius: 10
                    color: omouse.containsMouse ? Theme.v_hover : Theme.v_fill_soft
                    border.width: 1
                    border.color: Theme.v_stroke
                    Text {
                        id: openText
                        anchors.centerIn: parent
                        text: "Open terminal ↗"
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 12
                    }
                    MouseArea {
                        id: omouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Shell.select_view("terminal")
                    }
                }
            }
        }

        // Newest notification popup
        NotificationCard {
            id: popupCard
            visible: root.prompt === null && !root.waiting && root.popup !== null
            width: parent.width
            popup: true
            row: root.popup ? { item: root.popup.notification, ids: [root.popup.notification.id], count: 1 } : { item: ({ id: "", title: "", body: "", appName: "", iconPng: null, actions: [], canInvokeActions: false, progress: null, urgency: "normal", receivedAt: 0 }), ids: [], count: 1 }
            onDismissRequested: root.viewData.call("notification_popup", { op: { type: "dismiss", id: root.popup.notification.id } })
            onActionInvoked: function (key) {
                root.viewData.call("notification_popup", { op: { type: "invoke", id: root.popup.notification.id, key: key } });
            }
        }
    }
}
