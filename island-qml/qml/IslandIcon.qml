pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import com.monolith.island 1.0

Item {
    id: root
    property string name: "spark"
    property bool active: false
    property color tintColor: Theme.text
    property real size: 20

    width: size
    height: size

    readonly property var glyphMap: {
        try {
            return JSON.parse(Theme.glyphs_json || "{}");
        } catch (e) {
            return {};
        }
    }
    readonly property var activeGlyphMap: {
        try {
            return JSON.parse(Theme.active_glyphs_json || "{}");
        } catch (e) {
            return {};
        }
    }
    readonly property var paths: {
        if (root.active && root.activeGlyphMap[root.name]) {
            return root.activeGlyphMap[root.name];
        }
        return root.glyphMap[root.name] || root.glyphMap["spark"] || [];
    }

    Item {
        id: viewBox
        width: 56
        height: 56
        transformOrigin: Item.TopLeft
        scale: Math.min(root.width, root.height) / 56.0
        x: (root.width - 56 * scale) / 2
        y: (root.height - 56 * scale) / 2

        Repeater {
            model: root.paths

            delegate: Item {
                id: pathItem
                required property var modelData
                width: 56
                height: 56
                x: 4 + parseTx(pathItem.modelData.t)
                y: 4 + parseTy(pathItem.modelData.t)
                rotation: parseRot(pathItem.modelData.t)
                transformOrigin: Item.Center

                function parseTx(t) {
                    if (!t) return 0;
                    const m = /translate\(\s*([-\d.]+)(?:[\s,]+([-\d.]+))?\s*\)/.exec(t);
                    return m ? parseFloat(m[1]) || 0 : 0;
                }
                function parseTy(t) {
                    if (!t) return 0;
                    const m = /translate\(\s*([-\d.]+)(?:[\s,]+([-\d.]+))?\s*\)/.exec(t);
                    return (m && m[2] !== undefined) ? (parseFloat(m[2]) || 0) : 0;
                }
                function parseRot(t) {
                    if (!t) return 0;
                    const m = /rotate\(\s*([-\d.]+)/.exec(t);
                    return m ? parseFloat(m[1]) || 0 : 0;
                }

                Shape {
                    anchors.fill: parent
                    antialiasing: true
                    preferredRendererType: Shape.CurveRenderer

                    ShapePath {
                        fillColor: {
                            if (pathItem.modelData.stroke !== undefined && pathItem.modelData.stroke !== null) {
                                return pathItem.modelData.fill ? root.tintColor : "transparent";
                            }
                            return root.tintColor;
                        }
                        strokeColor: (pathItem.modelData.stroke !== undefined && pathItem.modelData.stroke !== null) ? root.tintColor : "transparent"
                        strokeWidth: (pathItem.modelData.stroke !== undefined && pathItem.modelData.stroke !== null) ? Number(pathItem.modelData.stroke) : 0
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin
                        fillRule: pathItem.modelData.evenodd ? ShapePath.OddEvenFill : ShapePath.WindingFill

                        PathSvg {
                            path: pathItem.modelData.d || ""
                        }
                    }
                }
            }
        }
    }
}
