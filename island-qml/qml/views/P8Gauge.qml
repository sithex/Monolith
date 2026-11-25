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
            width: parent.width * root.ratio
            height: parent.height
            radius: parent.radius
            color: Theme.accent
            Behavior on width { enabled: !Theme.reduce_motion; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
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
