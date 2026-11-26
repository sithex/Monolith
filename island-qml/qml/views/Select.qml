pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import com.monolith.island 1.0

// Dropdown (components/dropdown.css): a pill trigger; clicking unfolds the options inline below it (the island
// is one surface, so no popup window). options = [{value, label}, ...].
Item {
    id: root
    property var options: []
    property var current: null
    property string placeholder: "Choose…"
    property bool open: false
    // fit: shrink to the content like a bare .dropdown-trigger (the mixer's centred output picker).
    property bool fit: false
    // .dropdown-icon: an optional 16px glyph before the value (the voice picker).
    property string icon: ""
    signal picked(string value)
    readonly property string currentLabel: {
        for (const o of options) {
            if (o.value === current)
                return o.label;
        }
        return placeholder;
    }
    implicitWidth: fit ? 14 + (icon !== "" ? 22 : 0) + valueText.implicitWidth + 6 + 14 + 10 : 200
    implicitHeight: 32 + (open ? list.height + 8 : 0)

    // 32px pill, padding 0 10px 0 14px, 13px/600 value, 14px chevron that turns over (200 ms) when open.
    Rectangle {
        id: field
        width: parent.width
        height: 32
        radius: 16
        color: root.open || fieldArea.containsMouse ? Theme.v_fill_hi : Theme.v_fill
        scale: fieldArea.pressed ? 0.98 : 1
        Behavior on color {
            enabled: !Theme.reduce_motion
            ColorAnimation {
                duration: 140
            }
        }
        IslandIcon {
            visible: root.icon !== ""
            x: 14
            anchors.verticalCenter: parent.verticalCenter
            name: root.icon
            size: 16
            tintColor: Theme.text
        }
        Text {
            id: valueText
            anchors.left: parent.left
            anchors.leftMargin: 14 + (root.icon !== "" ? 22 : 0)
            anchors.right: chevron.left
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            text: root.currentLabel
            elide: Text.ElideRight
            color: root.current === null ? Theme.text_secondary : Theme.text
            font.family: Theme.font_family
            font.pixelSize: 13
            font.weight: root.current === null ? Font.Normal : Font.DemiBold
            lineHeightMode: Text.FixedHeight
            lineHeight: 15.6
        }
        Shape {
            id: chevron
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            width: 14
            height: 14
            rotation: root.open ? 180 : 0
            preferredRendererType: Shape.CurveRenderer
            Behavior on rotation {
                enabled: !Theme.reduce_motion
                NumberAnimation {
                    duration: 200
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
                }
            }
            ShapePath {
                strokeColor: Theme.text_secondary
                strokeWidth: 1.6
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                startX: 3.5
                startY: 5.5
                PathLine {
                    x: 7
                    y: 9
                }
                PathLine {
                    x: 10.5
                    y: 5.5
                }
            }
        }
        MouseArea {
            id: fieldArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.open = !root.open
        }
    }
    Rectangle {
        id: list
        visible: root.open
        y: 40
        width: parent.width
        height: opts.implicitHeight + 12
        radius: 16
        color: Theme.raised
        border.width: 0.5
        border.color: Theme.border
        Column {
            id: opts
            x: 6
            y: 6
            width: parent.width - 12
            Repeater {
                model: root.options
                delegate: Rectangle {
                    id: opt
                    required property var modelData
                    width: opts.width
                    height: 30
                    radius: 10
                    color: optArea.containsMouse ? Theme.v_hover : "transparent"
                    Text {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        verticalAlignment: Text.AlignVCenter
                        text: opt.modelData.label
                        elide: Text.ElideRight
                        color: opt.modelData.value === root.current ? Theme.accent : Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 13
                    }
                    MouseArea {
                        id: optArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.open = false;
                            root.picked(opt.modelData.value);
                        }
                    }
                }
            }
        }
    }
}
