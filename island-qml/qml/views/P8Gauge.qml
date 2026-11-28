import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

P8Card {
    id: root
    required property string title
    required property var percent
    property string hint: ""
    property bool loading: false
    readonly property bool available: typeof percent === "number" && Number.isFinite(percent)
    readonly property real ratio: available ? Math.max(0, Math.min(100, percent)) / 100 : 0
    property real shownRatio: ratio
    Behavior on shownRatio {
        enabled: !Theme.reduce_motion
        NumberAnimation { duration: Math.round(280 / Math.max(0.5, Math.min(2, Theme.animation_speed / 100))); easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
    }
    RowLayout {
        Layout.fillWidth: true
        P8Text { text: root.title; font.weight: Font.DemiBold; Layout.fillWidth: true }
        P8Text { text: root.available ? (root.ratio * 100).toFixed(1) + "%" : root.loading ? "Sampling…" : "Unavailable"; font.pixelSize: 22; font.weight: Font.DemiBold; font.features: ({ "tnum": 1 }) }
    }
    Rectangle {
        visible: root.available
        Layout.fillWidth: true
        Layout.preferredHeight: 7
        radius: 3.5
        color: Theme.v_track
        Rectangle {
            width: parent.width * root.shownRatio
            height: parent.height
            radius: parent.radius
            color: Theme.accent
        }
    }
    P8Text {
        visible: root.hint.length > 0
        text: root.hint
        color: Theme.text_hint
        font.pixelSize: 11
        Layout.fillWidth: true
        wrapMode: Text.Wrap
    }
}
