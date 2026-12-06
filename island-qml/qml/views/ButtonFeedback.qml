import QtQuick
import com.monolith.island 1.0

// components/controls.css:10,22–23 and surface.css:15,19–22.
// Keep the hit target in its owning control; transform the presentation only.
Item {
    id: root
    property bool down: false
    property bool keyboardFocus: false
    property real corner: 6
    // Click sounds: one tick per press (the setting is checked in Rust).
    property bool clickSound: true
    onDownChanged: if (down && clickSound && enabled) Shell.play_click(false)
    readonly property real speed: Math.max(.5, Math.min(2, Theme.animation_speed / 100))
    property real pressScale: !Theme.reduce_motion && down ? .97 : 1
    Behavior on pressScale {
        enabled: !Theme.reduce_motion
        NumberAnimation {
            duration: Math.round((root.down ? 120 : 200) / root.speed)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [.23, 1, .32, 1, 1, 1]
        }
    }
    Rectangle {
        anchors.fill: parent
        anchors.margins: -4
        radius: root.corner + 4
        color: "transparent"
        border.width: 2
        border.color: Theme.accent
        visible: root.keyboardFocus
    }
}
