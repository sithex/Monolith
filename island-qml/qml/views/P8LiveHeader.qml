import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

// .ai-card-header: glyph + h3 title on the left, `content` (provenance chip, small caption) on the right.
RowLayout {
    id: root
    property string title: ""
    property string kind: "now"
    property color tint: Theme.text_hint
    default property alias trailing: right.data
    Layout.fillWidth: true
    Layout.preferredHeight: 16
    Layout.bottomMargin: 6
    spacing: 6
    RowLayout {
        spacing: 8
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        P8LiveGlyph { kind: root.kind; tint: root.tint }
        P8Text {
            text: root.title
            font.pixelSize: 11
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            Layout.fillWidth: true
            Accessible.role: Accessible.Heading
        }
    }
    RowLayout { id: right; spacing: 6 }
}
