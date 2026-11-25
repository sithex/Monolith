import QtQuick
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
        model: root.shown
        delegate: Rectangle {
            id: step
            required property var modelData
            readonly property string st: modelData.status || "ok"
            width: Math.min(140, lbl.implicitWidth + 8)
            height: 14
            radius: 6
            color: st === "running" ? Qt.alpha(F.CODEX, 0.16) : st === "error" ? Qt.rgba(0.937, 0.357, 0.357, 0.14) : Qt.rgba(1, 1, 1, 0.08)
            P8LiveText {
                id: lbl
                anchors.centerIn: parent
                width: parent.width - 8
                text: step.modelData.tool + (F.isNum(step.modelData.ms) ? " " + F.dur(step.modelData.ms) : "")
                color: parent.st === "running" ? F.CODEX : parent.st === "error" ? Theme.error : Theme.text
                elide: Text.ElideRight
            }
        }
    }
}
