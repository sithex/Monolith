pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Controls
import com.monolith.island 1.0

// The island's default button (components/controls.css): 13px/1.2 text, 1px transparent border, 6px radius,
// 4px/12px padding, v-fill-hi fill. primary = accent fill with 600 text, quiet = transparent with secondary
// text, danger = 16 % danger tint. Hover primary mixes 12 % ink in, press scales to .97 (--dur-fast).
Rectangle {
    id: pill
    property string text
    property bool primary: false
    property bool danger: false
    property bool quiet: false
    property bool enabledLook: true
    property int fixedHeight: 0
    signal clicked

    implicitWidth: pillText.implicitWidth + 26
    implicitHeight: fixedHeight > 0 ? fixedHeight : 25.6
    width: implicitWidth
    height: implicitHeight
    radius: 6
    opacity: enabledLook ? 1 : 0.4
    scale: feedback.pressScale
    ButtonFeedback {
        id: feedback
        anchors.fill: parent
        down: pillMouse.down
        keyboardFocus: pillMouse.visualFocus
        corner: pill.radius
    }
    readonly property bool hot: pillMouse.hovered && enabledLook
    color: {
        if (primary)
            return hot ? Qt.tint(Theme.accent, Qt.rgba(0, 0, 0, 0.12)) : Theme.accent;
        if (danger)
            return Qt.alpha(Theme.error, hot ? 0.24 : 0.16);
        return hot ? Theme.v_hover : quiet ? "transparent" : Theme.v_fill_hi;
    }
    border.width: 1
    border.color: "transparent"

    Text {
        id: pillText
        anchors.centerIn: parent
        text: pill.text
        textFormat: Text.PlainText
        color: pill.primary ? Theme.background : (pill.danger ? Theme.error : (pill.quiet ? (pill.hot ? Theme.text : Theme.text_secondary) : Theme.text))
        font.family: Theme.font_family
        font.pixelSize: 13
        font.weight: pill.primary ? Font.DemiBold : Font.Normal
        lineHeightMode: Text.FixedHeight
        lineHeight: 15.6
    }
    Behavior on color {
        enabled: !Theme.reduce_motion
        ColorAnimation { duration: Math.round(150 / feedback.speed); easing.type: Easing.BezierSpline; easing.bezierCurve: [.25, .1, .25, 1, 1, 1] }
    }
    Controls.Button {
        id: pillMouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: pill.enabledLook
        Accessible.name: pill.text
        background: null
        contentItem: null
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        onClicked: pill.clicked()
    }
}
