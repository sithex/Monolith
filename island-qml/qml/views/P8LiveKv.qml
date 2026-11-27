pragma ComponentBehavior: Bound
import QtQuick
pragma ComponentBehavior: Bound
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8LiveFormat.js" as F

// .al-kv: two-column key/value grid. rows = [[key, value, tip?], ...]
GridLayout {
    id: root
    property var entries: []
    columns: 2
    columnSpacing: 10
    rowSpacing: 0
    Layout.fillWidth: true
    Layout.topMargin: 4
    Repeater {
        model: root.entries.map(e => String(e[0]))
        delegate: RowLayout {
            id: entry
            required property int index
            required property string modelData
            readonly property var row: root.entries[index] ?? [modelData, F.DASH]
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.preferredHeight: 15
            spacing: 4
            P8Text { text: String(entry.row[0]); muted: true; color: Theme.text_hint; font.pixelSize: 11 }
            Item { Layout.fillWidth: true }
            P8Text {
                text: String(entry.row[1])
                font.pixelSize: 11
                color: entry.row[1] === F.DASH ? Theme.text_hint : Theme.text
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignRight
                Layout.maximumWidth: 120
            }
        }
    }
}
