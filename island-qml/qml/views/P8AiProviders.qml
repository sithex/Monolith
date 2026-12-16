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
    implicitHeight: 164
    readonly property int gap: 8
    readonly property int rail: Math.round(Math.min(78, width * .115))
    readonly property real wide: width - 2 * (rail + gap)
    readonly property bool animated: visible && ready && !Theme.reduce_motion
    property bool ready: false
    property int current: 0
    readonly property int duration: Math.round(200 / Math.max(.5, Math.min(2, Theme.animation_speed / 100)))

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
        // Reserve the first few pixels for the outgoing text before accelerating.
        easing.bezierCurve: [.07, .01, .12, .02, .17, .04, .35, .9, .50, 1, 1, 1]
    }
    onAnimatedChanged: if (!animated) glide.complete()
    function expand(i) {
        if (i < 0 || i === current) return;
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
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        function pick(px) {
            for (let i = 0; i < panels.count; ++i) {
                const panel = panels.itemAt(i);
                if (px >= panel.x && px < panel.x + panel.width) {
                    root.expand(i);
                    return;
                }
            }
        }
        onPositionChanged: mouse => { if (!pressed && containsMouse) pick(mouse.x); }
        onClicked: mouse => pick(mouse.x)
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
            objectName: "aiPanel-" + modelData
            x: index === 0 ? 0 : index === 1 ? root.firstWidth + root.gap : root.width - root.lastWidth
            width: index === 0 ? root.firstWidth : index === 2 ? root.lastWidth
                : root.width - root.firstWidth - root.lastWidth - 2 * root.gap
            height: root.height
            radius: 12
            color: Qt.tint(Theme.is_light ? Theme.background : Theme.raised, Qt.alpha(ink, Theme.is_light ? .065 : .085))
            border.width: activeFocus ? 2 : 1
            border.color: activeFocus ? Theme.accent : Qt.alpha(ink, .27)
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

            P8ProviderIcon {
                objectName: "aiMark-" + panel.modelData
                anchors.centerIn: parent
                size: Math.round(root.rail * .54)
                provider: panel.modelData
                color: panel.ink
                gradient: panel.modelData === "antigravity" ? root.arch : null
                opacity: .86 * Math.max(0, Math.min(1, (root.wide - panel.width - 24) / 46))
                visible: opacity > 0
            }
            P8AiProviderDetails {
                objectName: "aiDetails-" + panel.modelData
                anchors.centerIn: parent
                // Fixed final text geometry. Fade only inside the padding, never crop or wrap a moving line.
                width: Math.max(0, root.wide - 32)
                height: parent.height - 24
                opacity: Math.max(0, Math.min(1, 1 - (root.wide - panel.width) / 24))
                visible: opacity > 0
                onConnectProvider: provider => root.connectProvider(provider)
                summary: root.summaries[panel.index] ?? null
                markGradient: panel.modelData === "antigravity" ? root.arch : null
                ink: panel.ink
                range: root.range
                env: root.env
            }
        }
    }
}