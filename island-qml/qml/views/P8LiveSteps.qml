pragma ComponentBehavior: Bound
import QtQuick
pragma ComponentBehavior: Bound
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8LiveFormat.js" as F

// .al-steps: wrap of the last 5 tool steps [{tool, status?, ms?}].
Flow {
    id: root
    property var steps: []
    readonly property var shown: Array.isArray(steps) ? steps.slice(-5) : []
    visible: shown.length > 0
    Layout.fillWidth: true
    Layout.topMargin: 4
    spacing: 4
    Repeater {
        model: root.shown.length
        delegate: Rectangle {
            id: step
            required property int index
            readonly property var row: root.shown[index] ?? ({ tool: "", status: "ok" })
            readonly property string st: row.status || "ok"
            width: Math.min(140, lbl.implicitWidth + 8)
            height: 14
            radius: 6
            color: st === "running" ? Qt.alpha(F.CODEX, 0.16) : st === "error" ? Qt.rgba(0.937, 0.357, 0.357, 0.14) : (Theme.is_light ? Qt.alpha(Theme.text, 0.08) : Qt.rgba(1, 1, 1, 0.08))
            P8LiveText {
                id: lbl
                anchors.centerIn: parent
                width: parent.width - 8
                text: step.row.tool + (F.isNum(step.row.ms) ? " " + F.dur(step.row.ms) : "")
                color: parent.st === "running" ? F.CODEX : parent.st === "error" ? Theme.error : Theme.text
                elide: Text.ElideRight
            }
        }
    }
}
