import QtQuick
import QtQuick.Shapes
import com.monolith.island 1.0
import "P8LiveCardsModel.js" as M

// Smooth (monotone cubic) sparkline with a gradient fill. Static: it only repaints when `values` or the size change.
Item {
    id: root
    property var values: []
    property color tint: Theme.accent
    property string label: ""
    readonly property var geo: M.curve(values, width, height, 3)
    implicitHeight: 56
    Accessible.role: Accessible.Graphic
    Accessible.name: label
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillGradient: LinearGradient {
                x1: 0; y1: 0; x2: 0; y2: root.height
                GradientStop { position: 0; color: Qt.alpha(root.tint, .32) }
                GradientStop { position: 1; color: Qt.alpha(root.tint, 0) }
            }
            strokeColor: "transparent"
            PathSvg { path: root.geo.area }
        }
        ShapePath {
            strokeColor: root.tint
            strokeWidth: 1.5
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: root.geo.line }
        }
    }
}
