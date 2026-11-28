import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

// .ai-meter: rounded track + filled bar; optional pace tick (.ai-meter > b). `value` is 0..100.
Rectangle {
    id: root
    property real value: 0
    property color tint: Theme.accent
    property real pace: -1          // 0..100 marker, < 0 = none
    property string label: ""
    property int barHeight: 9
    Layout.fillWidth: true
    Layout.preferredHeight: barHeight
    radius: 10
    color: Theme.v_track
    clip: true
    Accessible.role: Accessible.ProgressBar
    Accessible.name: label
    Accessible.description: Math.round(value) + " %"
    readonly property real ratio: Math.max(0, Math.min(100, root.value)) / 100
    property real shownRatio: ratio
    Behavior on shownRatio {
        enabled: !Theme.reduce_motion
        NumberAnimation { duration: Math.round(280 / Math.max(0.5, Math.min(2, Theme.animation_speed / 100))); easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
    }
    Rectangle {
        width: parent.width * root.shownRatio
        height: parent.height
        radius: parent.radius
        color: root.tint
    }
    Rectangle {
        visible: root.pace >= 0
        x: parent.width * Math.max(0, Math.min(100, root.pace)) / 100 - 0.5
        width: 1
        height: parent.height
        color: Qt.rgba(1, 1, 1, 0.9)
    }
}
