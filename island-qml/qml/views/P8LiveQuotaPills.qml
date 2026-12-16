pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "P8LiveFormat.js" as F

// One pill per low (<= 25 % left) or exhausted account window; red under 10 %, amber otherwise. Hidden when none.
Flow {
    id: root
    property var pills: []
    spacing: 8
    visible: pills.length > 0
    Repeater {
        model: root.pills
        Rectangle {
            id: pill
            required property var modelData
            readonly property color tone: modelData.sev === "r" ? F.RED : F.AMBER
            objectName: "quotaPill"
            implicitWidth: row.implicitWidth + 20
            implicitHeight: 28
            radius: 10
            color: Qt.alpha(tone, .10)
            border.width: 1
            border.color: Qt.alpha(tone, .38)
            Accessible.role: Accessible.StaticText
            Accessible.name: modelData.text + ", resets in " + modelData.reset
            Row {
                id: row
                anchors.centerIn: parent
                spacing: 6
                P8ProviderIconStub { provider: pill.modelData.provider; size: 12; anchors.verticalCenter: parent.verticalCenter }
                P8Text { text: (pill.modelData.sev === "r" ? "⚠ " : "") + pill.modelData.text; color: pill.tone; font.pixelSize: 12; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                P8LiveMono { text: pill.modelData.resetText; color: Qt.alpha(pill.tone, .8); font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter }
            }
        }
    }
}
