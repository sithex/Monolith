import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8LiveFormat.js" as F

P8LiveTile {
    id: root
    objectName: "liveContextCard"
    property var c: ({})
    ariaLabel: "Context window"
    RowLayout {
        Layout.fillWidth: true
        P8LiveGlyph { kind: "context"; tint: Theme.text_secondary; implicitWidth: 13; implicitHeight: 13 }
        P8Text { text: "Context window"; font.pixelSize: 12; font.weight: Font.Medium; color: Theme.text_secondary; Layout.fillWidth: true }
        P8LiveMono { text: root.c.pct ?? ""; font.weight: Font.DemiBold }
    }
    RowLayout {
        Layout.fillWidth: true
        P8LiveMono { objectName: "ctxUsage"; text: root.c.usage ?? ""; font.pixelSize: 20; font.weight: Font.DemiBold; tip: root.c.usageTip ?? "" }
        Item { Layout.fillWidth: true }
        P8LiveMono { text: root.c.note ?? ""; dim: true; font.pixelSize: 11; elide: Text.ElideRight; Layout.maximumWidth: root.width / 2 }
    }
    P8LiveMeter { value: (root.c.ratio ?? 0) * 100; tint: F.CLAUDE; barHeight: 6; label: "Context window used" }
}
