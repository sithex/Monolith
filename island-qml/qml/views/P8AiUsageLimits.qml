import QtQuick
import com.monolith.island 1.0

// Inline quota track inside the expanded provider.
Rectangle {
    id: root
    required property var leftPct
    required property var elapsed
    required property color ink
    objectName: "aiQuotaTrack"
    height: 5; radius: 3
    color: Qt.alpha(Theme.text, .11)
    visible: leftPct !== null
    Rectangle {
        width: parent.width * (root.leftPct ?? 0) / 100
        height: parent.height; radius: 3
        color: root.ink
    }
    Rectangle {
        objectName: "aiLimitPace"
        visible: root.elapsed !== null
        x: Math.max(0, Math.min(parent.width - width, parent.width * (root.elapsed ?? 0) - width / 2))
        anchors.verticalCenter: parent.verticalCenter
        width: 2; height: 9; radius: 1
        color: Theme.text
        Accessible.name: "Elapsed window time"
    }
}
