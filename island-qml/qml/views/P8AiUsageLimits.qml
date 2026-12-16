import QtQuick
import com.monolith.island 1.0

// Inline quota track inside the expanded provider.
Rectangle {
    id: root
    required property var leftPct
    required property var elapsed
    required property color ink
    // `mini` = the thinner collapsed-preview bar (4 px, 1.5 px tick).
    property bool mini: false
    objectName: "aiQuotaTrack"
    height: mini ? 4 : 5; radius: 3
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
        // Ideal remaining share at this point of the window (1 - elapsed): a bar ending left of the tick burns faster than pace.
        x: Math.max(0, Math.min(parent.width - width, parent.width * (1 - (root.elapsed ?? 0)) - width / 2))
        anchors.verticalCenter: parent.verticalCenter
        width: root.mini ? 1.5 : 2; height: root.mini ? 8 : 9; radius: 1
        color: Theme.text
        Accessible.name: "Elapsed window time"
    }
}
