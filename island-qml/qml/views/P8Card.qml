import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

Rectangle {
    default property alias content: body.data
    property real pad: 14
    property real bodySpacing: 8
    implicitHeight: body.implicitHeight + 2 * pad
    implicitWidth: body.implicitWidth + 2 * pad
    radius: 16
    color: Theme.v_fill
    border.width: 0.5
    border.color: Theme.v_stroke
    ColumnLayout {
        id: body
        anchors.fill: parent
        anchors.margins: pad
        spacing: bodySpacing
    }
}
