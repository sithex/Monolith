import QtQuick
import QtQuick.Shapes
import "P8LiveFormat.js" as F

// .ai-glyph: 12px icon from the 16x16 viewBox, stroke 1.35, currentColor.
Item {
    id: root
    property string kind: "now"
    property color tint: "white"
    readonly property var def: F.glyph(kind)
    implicitWidth: 12
    implicitHeight: 12
    Shape {
        width: 16
        height: 16
        scale: Math.max(1, root.width) / 16
        transformOrigin: Item.TopLeft
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: root.def.fill ? "transparent" : root.tint
            strokeWidth: 1.35
            fillColor: root.def.fill ? root.tint : "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: root.def.d }
        }
    }
}
