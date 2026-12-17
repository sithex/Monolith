pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import com.monolith.island 1.0
import "P8AiUsageModel.js" as U
import "P8LiveFormat.js" as F

// One stationary hit surface. Moving panel edges never synthesize another selection.
Item {
    id: root
    signal connectProvider(string provider)
    required property var summaries
    required property string provider
    required property string range
    required property string env
    // Sized to its content, not the page: 14 px margins, 36 px header, 86 px per limit window (up to 3 per page of
    // the pager), 62 px stats strip. The floor keeps the collapsed previews (name, mark, two mini bars) uncramped.
    readonly property int rowsShown: Math.max(1, ...(summaries || []).map(s => Math.min(3, (s?.windows ?? []).length)))
    implicitHeight: Math.max(280, 28 + 36 + 86 * rowsShown + 62)
    property real now: Date.now()
    readonly property int gap: 10
    // Collapsed rail ~21 % of the width, open panel the rest (≈ 55–58 %): the pointer travels little, previews have room.
    readonly property int rail: Math.round(Math.max(108, Math.min(165, width * 0.21)))
    readonly property real wide: Math.max(rail, width - 2 * (rail + gap))
    readonly property bool animated: visible && ready && !Theme.reduce_motion
    property bool ready: false
    property int current: 0
    // Pointer must dwell this long over another panel before it opens (clicks and keys are instant).
    readonly property int hoverIntentMs: 70
    readonly property int duration: Math.round(500 / Math.max(.5, Math.min(2, Theme.animation_speed / 100)))

    function shortLabel(w) {
        if (!w) return ""
        return w.detail ? w.detail : (w.window === "Current session" ? "Session" : w.window === "Current week" ? "Weekly" : w.window)
    }
    /** One-line pace hint for the collapsed preview: the first window that has a projection. */
    function paceHint(summary) {
        const ws = summary?.windows ?? []
        for (const w of ws) {
            const p = U.pace(w, now)
            if (p.state === "unknown" || p.state === "reset" || p.state === "early") continue
            return { text: p.text.split(" · ")[0].replace("runs out in ", "runs out "), warn: p.state === "over" || p.state === "out" }
        }
        return { text: F.DASH, warn: false }
    }

    // The existing Antigravity path takes a single shared fill at both sizes.
    property LinearGradient arch: LinearGradient {
        x1: 2; y1: 12; x2: 22; y2: 12
        GradientStop { position: 0; color: "#3984fa" }
        GradientStop { position: .34; color: "#7358ee" }
        GradientStop { position: .58; color: "#dc4797" }
        GradientStop { position: .78; color: "#f4633c" }
        GradientStop { position: 1; color: "#f9b627" }
    }

    // Interpolate *both* edges from the current frame with one clock. The middle takes
    // the remainder, including rounding, even for a three-way reversal mid-flight.
    property real progress: 1
    property real fromLeft: 1
    property real fromRight: 0
    readonly property real leftShare: fromLeft * (1 - progress) + (current === 0 ? progress : 0)
    readonly property real rightShare: fromRight * (1 - progress) + (current === 2 ? progress : 0)
    readonly property real firstWidth: rail + Math.round(leftShare * (wide - rail))
    readonly property real lastWidth: rail + Math.round(rightShare * (wide - rail))
    NumberAnimation {
        id: glide
        target: root; property: "progress"
        from: 0; to: 1; duration: root.duration
        easing.type: Easing.BezierSpline
        // One ease-out segment: fast start, long soft landing.
        easing.bezierCurve: [.22, 1, .36, 1, 1, 1]
    }
    onAnimatedChanged: if (!animated) glide.complete()
    function expand(i) {
        if (i < 0 || i === current) return;
        intent.stop();
        glide.stop();
        const l = leftShare, r = rightShare;
        fromLeft = l;
        fromRight = r;
        progress = animated ? 0 : 1;
        current = i;
        if (animated) glide.start();
    }
    function navigate(i) {
        const next = (i + panels.count) % panels.count;
        panels.itemAt(next).forceActiveFocus(Qt.TabFocusReason);
        expand(next);
    }
    Component.onCompleted: {
        current = Math.max(0, U.PANEL_ORDER.indexOf(provider));
        ready = true;
    }
    onProviderChanged: if (ready) expand(U.PANEL_ORDER.indexOf(provider))

    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        property int pending: -1
        function indexAt(px) {
            for (let i = 0; i < panels.count; ++i) {
                const panel = panels.itemAt(i);
                if (px >= panel.x && px < panel.x + panel.width) return i;
            }
            return -1;
        }
        function pick(px) {
            intent.stop();
            pending = -1;
            root.expand(indexAt(px));
        }
        // Hover intent: the pointer must rest on a different panel for 70 ms, so sweeping across to the toolbar never switches.
        onPositionChanged: mouse => {
            if (pressed || !containsMouse) return;
            const i = indexAt(mouse.x);
            if (i < 0 || i === root.current) { intent.stop(); pending = -1; return; }
            if (i !== pending) { pending = i; intent.restart(); }
        }
        onExited: { intent.stop(); pending = -1; }
        onClicked: mouse => pick(mouse.x)
        Timer {
            id: intent
            objectName: "aiHoverIntent"
            interval: root.hoverIntentMs
            onTriggered: { if (pointer.pending >= 0) root.expand(pointer.pending); pointer.pending = -1; }
        }
    }
    Repeater {
        id: panels
        model: U.PANEL_ORDER
        Rectangle {
            id: panel
            required property string modelData
            required property int index
            readonly property bool selected: root.current === index
            readonly property color ink: index === 0 ? (Theme.is_light ? "#c55e40" : F.CLAUDE)
                : index === 1 ? (Theme.is_light ? "#705bd8" : "#a294ff")
                : (Theme.is_light ? "#2865bb" : "#7db9ff")
            readonly property var summary: root.summaries[index] ?? null
            // Matte "off" tint when collapsed, richer "on" tint when open (dark: fixed surfaces; light: the ink over the page).
            readonly property var darkTints: [["#1d1410", "#33231b", "#291b14", "#543829"],
                ["#181626", "#2c2845", "#221e38", "#4b4278"], ["#161f29", "#283747", "#1e2c3c", "#3f5b7a"]]
            objectName: "aiPanel-" + modelData
            x: index === 0 ? 0 : index === 1 ? root.firstWidth + root.gap : root.width - root.lastWidth
            width: index === 0 ? root.firstWidth : index === 2 ? root.lastWidth
                : root.width - root.firstWidth - root.lastWidth - 2 * root.gap
            height: root.height
            radius: 12
            clip: true
            color: Theme.is_light ? Qt.tint(Theme.background, Qt.alpha(ink, selected ? .11 : .045))
                : darkTints[index][selected ? 2 : 0]
            border.width: activeFocus ? 2 : 1
            border.color: activeFocus ? Theme.accent : Theme.is_light ? Qt.alpha(ink, selected ? .38 : .18)
                : darkTints[index][selected ? 3 : 1]
            Behavior on color { enabled: root.animated; ColorAnimation { duration: root.duration; easing.type: Easing.OutCubic } }
            Behavior on border.color { enabled: root.animated; ColorAnimation { duration: root.duration; easing.type: Easing.OutCubic } }
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: U.providerLabel(modelData)
            Accessible.expandable: true
            Accessible.expanded: selected
            Accessible.onPressAction: root.expand(index)
            Keys.onLeftPressed: root.navigate(index - 1)
            Keys.onRightPressed: root.navigate(index + 1)
            Keys.onReturnPressed: root.expand(index)
            Keys.onEnterPressed: root.expand(index)
            Keys.onSpacePressed: root.expand(index)

            // Collapsed preview: name + pace hint, raw official mark, Session/Weekly mini bars. Fixed to the rail width
            // so nothing reflows while the panel grows; it fades out over the first ~35 % of the expansion.
            Item {
                id: preview
                objectName: "aiPreview-" + panel.modelData
                width: root.rail; height: panel.height
                opacity: Math.max(0, Math.min(1, 1 - (panel.width - root.rail) / Math.max(1, (root.wide - root.rail) * .35)))
                visible: opacity > 0
                readonly property var hint: root.paceHint(panel.summary)
                readonly property var wins: (panel.summary?.windows ?? []).slice(0, 2)
                Column {
                    x: 11; y: 12
                    width: parent.width - 22
                    spacing: 2
                    P8AiText {
                        objectName: "aiPreviewName"
                        width: parent.width
                        text: panel.summary?.name ?? ""
                        font.pixelSize: 13; font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    P8AiText {
                        objectName: "aiPreviewHint"
                        width: parent.width
                        text: preview.hint.text
                        font.pixelSize: 11
                        num: true
                        color: preview.hint.warn ? F.AMBER : Qt.alpha(Theme.text, Theme.is_light ? .58 : .64)
                        elide: Text.ElideRight
                    }
                }
                P8ProviderIcon {
                    objectName: "aiMark-" + panel.modelData
                    x: Math.round((parent.width - width) / 2)
                    y: Math.round((parent.height - height) / 2)
                    size: Math.round(Math.max(64, Math.min(72, root.rail * .5)))
                    provider: panel.modelData
                    color: panel.ink
                    gradient: panel.modelData === "antigravity" ? root.arch : null
                    opacity: .9
                }
                Column {
                    x: 11
                    width: parent.width - 22
                    anchors.bottom: parent.bottom; anchors.bottomMargin: 12
                    spacing: 8
                    Repeater {
                        model: preview.wins.length
                        Item {
                            id: mini
                            required property int index
                            readonly property var win: preview.wins[index]
                            readonly property var leftPct: win && !win.expired ? win.leftPct : null
                            objectName: "aiMini-" + panel.modelData + "-" + index
                            width: parent.width; height: 26
                            P8AiText {
                                objectName: "aiMiniLabel"
                                anchors.left: parent.left
                                anchors.right: pct.left; anchors.rightMargin: 4
                                text: root.shortLabel(mini.win)
                                font.pixelSize: 11; muted: true
                                elide: Text.ElideRight
                            }
                            P8AiText {
                                id: pct
                                objectName: "aiMiniPct"
                                anchors.right: parent.right
                                text: mini.leftPct === null ? F.DASH : U.remainingText(mini.leftPct)
                                font.pixelSize: 11; num: true; font.weight: Font.DemiBold
                            }
                            P8AiUsageLimits {
                                objectName: "aiMiniBar"
                                mini: true
                                anchors.left: parent.left; anchors.right: parent.right
                                anchors.bottom: parent.bottom; anchors.bottomMargin: 3
                                leftPct: mini.leftPct
                                elapsed: mini.win?.elapsed ?? null
                                ink: panel.ink
                            }
                        }
                    }
                }
            }
            P8AiProviderDetails {
                objectName: "aiDetails-" + panel.modelData
                x: 18; y: 14
                // Fixed final text geometry: it never wraps or reflows while the panel grows. It fades in over the
                // last ~45 % of the expansion, after the collapsed preview is gone.
                width: Math.max(0, root.wide - 36)
                height: parent.height - 28
                opacity: Math.max(0, Math.min(1, (panel.width - (root.rail + (root.wide - root.rail) * .55)) / Math.max(1, (root.wide - root.rail) * .45)))
                visible: opacity > 0
                onConnectProvider: provider => root.connectProvider(provider)
                summary: panel.summary
                markGradient: panel.modelData === "antigravity" ? root.arch : null
                ink: panel.ink
                range: root.range
                env: root.env
                now: root.now
            }
        }
    }
}
