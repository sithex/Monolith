import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8LiveFormat.js" as F

// .al-dot: 6px status dot; thinking/running/tool pulse unless reduce-motion.
Rectangle {
    id: root
    property string status: "idle"
    implicitWidth: 6
    implicitHeight: 6
    Layout.preferredWidth: 6
    Layout.preferredHeight: 6
    Layout.alignment: Qt.AlignVCenter
    radius: 3
    color: F.dotColor(status, Qt.rgba(1, 1, 1, 0.28))
    SequentialAnimation on opacity {
        running: F.dotPulses(root.status) && !Theme.reduce_motion && root.visible
        loops: Animation.Infinite
        NumberAnimation { to: 0.35; duration: 700; easing.type: Easing.InOutQuad }
        NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutQuad }
    }
}
