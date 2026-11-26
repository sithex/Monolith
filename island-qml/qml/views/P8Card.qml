import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

Rectangle {
    default property alias content: body.data
    implicitHeight: body.implicitHeight + 28
    implicitWidth: body.implicitWidth + 28
    radius: 16
    color: Theme.v_fill
    border.width: 0.5
    border.color: Theme.v_stroke
    ColumnLayout {
        id: body
        anchors.fill: parent
        anchors.margins: 14
        spacing: 8
    }
}
