pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes

// Dashed rounded border used by LauncherView's hidden drop zone and reduced-motion edit outline.
Shape {
    id: dashed
    property real inset: .5
    property real radius: 12
    property color ink: "white"
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
        fillColor: "transparent"
        strokeColor: dashed.ink
        strokeWidth: 1
        strokeStyle: ShapePath.DashLine
        dashPattern: [3, 3]
        PathRectangle {
            x: dashed.inset
            y: dashed.inset
            width: dashed.width - 2 * dashed.inset
            height: dashed.height - 2 * dashed.inset
            radius: dashed.radius
        }
    }
}
