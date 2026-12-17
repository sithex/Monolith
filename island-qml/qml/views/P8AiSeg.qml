pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Compact segmented control for the AI pages: one subtle container, a selection pill that glides to
// the picked chip, and hover fills that fade in and out. Motion matches the Settings section rail
// (same duration scale and curve); it snaps when Reduce Motion is on or the control is hidden.
// options = [[value, label], ...]; an option may carry a third entry (dot colour) for the Live chip.
Rectangle {
    id: root
    property var options: []
    property string value
    property real chipPad: 10
    signal picked(string value)
    readonly property int duration: Math.round(200 / Math.max(0.5, Math.min(2, Theme.animation_speed / 100)))
    // `settled` keeps the first layout (and option-list changes) from animating in from x = 0.
    property bool settled: false
    readonly property bool animated: settled && visible && !Theme.reduce_motion
    readonly property int selectedIndex: {
        const o = options || [];
        for (let i = 0; i < o.length; ++i)
            if (o[i][0] === value) return i;
        return -1;
    }
    readonly property Item selectedChip: chips.count > 0 && selectedIndex >= 0 ? chips.itemAt(selectedIndex) : null
    function chipFor(v) {
        const o = options || [];
        for (let i = 0; i < o.length; ++i)
            if (o[i][0] === v) return chips.itemAt(i);
        return null;
    }
    implicitWidth: row.implicitWidth + 4
    implicitHeight: 26
    radius: 8
    color: Theme.is_light ? Qt.alpha(Theme.text, .05) : Qt.alpha(Theme.background, .38)
    border.width: 1
    border.color: Theme.is_light ? Qt.alpha(Theme.text, .10) : Qt.alpha(Theme.text, .08)
    Component.onCompleted: Qt.callLater(() => root.settled = true)
    onOptionsChanged: { settled = false; Qt.callLater(() => root.settled = true) }

    component Glide: NumberAnimation {
        duration: root.duration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
    }
    component Fade: ColorAnimation {
        duration: root.duration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
    }

    Rectangle {
        id: pill
        objectName: 'aiSegPill'
        visible: !!root.selectedChip
        x: root.selectedChip ? row.x + root.selectedChip.x : row.x
        y: row.y
        width: root.selectedChip ? root.selectedChip.width : 0
        height: 20
        radius: 6
        color: Qt.alpha(Theme.text, Theme.is_light ? .10 : .12)
        Behavior on x { enabled: root.animated; Glide {} }
        Behavior on width { enabled: root.animated; Glide {} }
    }

    Row {
        id: row
        x: 2; y: 2
        spacing: 1
        Repeater {
            id: chips
            model: root.options
            Rectangle {
                id: seg
                required property var modelData
                required property int index
                readonly property bool on: root.selectedIndex === index
                width: inner.implicitWidth + root.chipPad * 2
                height: 20
                radius: 6
                // The pill paints the selected chip; this only fades the hover fill on the others.
                color: !on && ma.containsMouse ? Theme.v_hover : Qt.alpha(Theme.v_hover, 0)
                Behavior on color { enabled: root.animated; Fade {} }
                Row {
                    id: inner
                    anchors.centerIn: parent
                    spacing: 5
                    Rectangle { visible: seg.modelData.length > 2; width: 6; height: 6; radius: 3; color: seg.modelData[2] ?? 'transparent'; anchors.verticalCenter: parent.verticalCenter }
                    P8Text {
                        text: seg.modelData[1]; font.pixelSize: 11; font.weight: Font.Medium
                        color: seg.on || ma.containsMouse ? Theme.text : Theme.text_secondary
                        Behavior on color { enabled: root.animated; Fade {} }
                    }
                }
                MouseArea {
                    id: ma
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (!seg.on) root.picked(seg.modelData[0])
                }
            }
        }
    }
}
