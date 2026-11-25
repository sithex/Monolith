import QtQuick
import QtQuick.Shapes
import "P8LiveFormat.js" as F

// .al-spark: polyline of `values`, stroke 1.2 in `tint`; hidden below 2 values.
Item {
    id: root
    property var values: []
    property color tint: F.CLAUDE
    property string label: ""
    readonly property var pts: F.sparkPoints(values, width, height)
    implicitWidth: 60
    implicitHeight: 12
    visible: pts !== null
    Accessible.role: Accessible.Graphic
    Accessible.name: label
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: root.tint
            strokeWidth: 1.2
            fillColor: "transparent"
            joinStyle: ShapePath.RoundJoin
            capStyle: ShapePath.RoundCap
            PathPolyline { path: (root.pts || []).map(function (p) { return Qt.point(p.x, p.y) }) }
        }
    }
}
