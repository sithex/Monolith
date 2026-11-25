import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic
import com.monolith.island 1.0
import "P8LiveFormat.js" as F

// Small rounded label: .al-prov (provenance) via `kind`, .al-chip via `tint`, .cc-src via neither.
Rectangle {
    id: root
    property string text: ""
    property string kind: ""       // "official" | "exact" | "estimate" | "stale"; "" = plain
    property color tint: "transparent"
    property string tip: ""
    readonly property bool chip: tint.a > 0
    readonly property color fg: chip ? tint : kind === "official" ? F.GREEN : kind === "stale" ? F.AMBER : Theme.text_hint
    implicitWidth: label.implicitWidth + 8
    implicitHeight: chip ? 15 : 13
    radius: 6
    color: chip ? Qt.alpha(tint, 0.16) : kind === "official" ? Qt.alpha(F.GREEN, 0.13) : kind === "stale" ? Qt.alpha(F.AMBER, 0.13) : Theme.v_fill_soft
    Layout.maximumWidth: 110
    Accessible.role: Accessible.StaticText
    Accessible.name: text
    P8Text {
        id: label
        anchors.centerIn: parent
        width: Math.min(implicitWidth, root.width - 8)
        text: root.text
        color: root.fg
        font.pixelSize: 11
        elide: Text.ElideRight
    }
    HoverHandler { id: hover }
    ToolTip.visible: hover.hovered && tip !== ""
    ToolTip.text: tip
    ToolTip.delay: 400
}
