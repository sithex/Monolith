pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0
import ".." as Views

// The shared button family (controls.css): 13 px (11 px for .lyrics-off), 6 px radius, 4/12 padding, press scale .97.
Rectangle {
    id: tb

    required property Views.MusicView view

    property string text
    property bool primary: false
    property bool quiet: false
    signal clicked
    implicitWidth: label.implicitWidth + 26
    implicitHeight: quiet ? 23.2 : 26  // .lyrics-off: 11px / 13.2 line + 4px padding + 1px border x2 (controls.css:25, media.css:95)
    radius: 6
    activeFocusOnTab: true
    color: primary
        ? (ma.containsMouse ? Qt.tint(Theme.accent, Qt.rgba(0, 0, 0, 0.12)) : Theme.accent)
        : (quiet ? (ma.containsMouse ? Theme.v_hover : "transparent")
                 : (ma.containsMouse ? Theme.v_hover : Theme.v_fill_hi))
    scale: ma.pressed && !Theme.reduce_motion ? 0.97 : 1
    Behavior on scale {
        enabled: !Theme.reduce_motion
        NumberAnimation { duration: ma.pressed ? 120 / tb.view.sp : 200 / tb.view.sp; easing.type: Easing.BezierSpline; easing.bezierCurve: tb.view.easeOut }
    }
    Behavior on color {
        enabled: !Theme.reduce_motion
        ColorAnimation { duration: 150 / tb.view.sp }
    }
    Views.ButtonFeedback {
        anchors.fill: parent
        down: ma.pressed
        keyboardFocus: tb.activeFocus
        corner: tb.radius
    }
    Keys.onSpacePressed: e => { tb.clicked(); e.accepted = true; }
    Keys.onReturnPressed: e => { tb.clicked(); e.accepted = true; }
    Text {
        id: label
        anchors.centerIn: parent
        text: tb.text
        color: tb.primary ? Theme.background : (tb.quiet && !ma.containsMouse ? Theme.text_secondary : Theme.text)
        font.family: Theme.font_family
        font.pixelSize: tb.quiet ? 11 : 13
        font.weight: tb.primary ? Font.DemiBold : Font.Normal
    }
    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: tb.clicked()
    }
}
