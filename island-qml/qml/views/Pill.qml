pragma ComponentBehavior: Bound
import QtQuick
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
    scale: pillMouse.pressed && enabledLook ? 0.97 : 1
    Behavior on scale {
        enabled: !Theme.reduce_motion
        NumberAnimation {
            duration: 150
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
        }
    }
    readonly property bool hot: pillMouse.containsMouse && enabledLook
    color: {
        if (primary)
            return hot ? Qt.tint(Theme.accent, Qt.rgba(0, 0, 0, 0.12)) : Theme.accent;
        if (danger)
            return Qt.alpha(Theme.error, hot ? 0.24 : 0.16);
        if (quiet)
            return "transparent";
        return Theme.v_fill_hi;
    }
    border.width: 1
    border.color: "transparent"

    Text {
        id: pillText
        anchors.centerIn: parent
        text: pill.text
        color: pill.primary ? Theme.background : (pill.danger ? Theme.error : (pill.quiet ? (pill.hot ? Theme.text : Theme.text_secondary) : Theme.text))
        font.family: Theme.font_family
        font.pixelSize: 13
        font.weight: pill.primary ? Font.DemiBold : Font.Normal
        lineHeightMode: Text.FixedHeight
        lineHeight: 15.6
    }
    MouseArea {
        id: pillMouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: pill.enabledLook
        cursorShape: Qt.PointingHandCursor
        onClicked: pill.clicked()
    }
}
