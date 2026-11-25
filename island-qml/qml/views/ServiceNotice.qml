pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// A service that can't show its content (AppPrimitives ServiceNotice, inline form).
Rectangle {
    id: root
    property string icon: "spark"
    property string reason
    implicitHeight: row.implicitHeight + 20
    radius: 12
    color: Theme.v_fill_soft
    Row {
        id: row
        x: 12
        y: 10
        width: parent.width - 24
        spacing: 10
        IslandIcon {
            name: root.icon
            size: 18
            tintColor: Theme.text_hint
        }
        Text {
            width: parent.width - 28
            text: root.reason
            wrapMode: Text.Wrap
            color: Theme.text_hint
            font.family: Theme.font_family
            font.pixelSize: 12
        }
    }
}
