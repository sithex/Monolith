pragma ComponentBehavior: Bound
import QtQuick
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
    scale: area.pressed && enabledLook ? 0.97 : 1
    Behavior on scale {
        enabled: !Theme.reduce_motion
        NumberAnimation {
            duration: 150
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
        }
    }
    color: {
        const hov = area.containsMouse && enabledLook;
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
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        enabled: root.enabledLook
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
