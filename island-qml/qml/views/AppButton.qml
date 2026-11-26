pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Controls
import com.monolith.island 1.0

// Action button (components/controls.css): 13px/1.2 text, 4px 12px padding (25.6px tall), 6px radius,
// 1px transparent border. secondary = v-fill-hi, primary = accent + 600 ink, quiet = transparent with
// secondary text, danger = 16 % error tint with error text.
Rectangle {
    id: root
    property string text
    property string variant: "secondary"
    property bool enabledLook: true
    property int fontSize: 13
    signal clicked

    implicitWidth: label.implicitWidth + 26
    implicitHeight: 25.6
    radius: 6
    opacity: enabledLook ? 1 : 0.4
    scale: feedback.pressScale
    ButtonFeedback {
        id: feedback
        anchors.fill: parent
        down: area.down
        keyboardFocus: area.visualFocus
        corner: root.radius
    }
    color: {
        const hov = area.hovered && enabledLook;
        if (variant === "primary")
            return hov ? Qt.tint(Theme.accent, Qt.rgba(0, 0, 0, 0.12)) : Theme.accent;
        if (variant === "quiet")
            return hov ? Theme.v_hover : "transparent";
        if (variant === "danger")
            return Qt.alpha(Theme.error, hov ? 0.24 : 0.16);
        return hov ? Theme.v_hover : Theme.v_fill_hi;
    }
    Text {
        id: label
        anchors.centerIn: parent
        text: root.text
        color: root.variant === "primary" ? Theme.background : (root.variant === "danger" ? Theme.error : (root.variant === "quiet" ? Theme.text_secondary : Theme.text))
        font.family: Theme.font_family
        font.pixelSize: root.fontSize
        font.weight: root.variant === "primary" ? Font.DemiBold : Font.Normal
        lineHeightMode: Text.FixedHeight
        lineHeight: 15.6
    }
    Behavior on color {
        enabled: !Theme.reduce_motion
        ColorAnimation { duration: Math.round(150 / feedback.speed); easing.type: Easing.BezierSpline; easing.bezierCurve: [.25, .1, .25, 1, 1, 1] }
    }
    Controls.Button {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        enabled: root.enabledLook
        Accessible.name: root.text
        background: null
        contentItem: null
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        onClicked: root.clicked()
    }
}
