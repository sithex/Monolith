pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Small rounded text button used across the Lane-B views.
Rectangle {
    id: pill
    property string text
    property bool primary: false
    property bool danger: false
    property bool enabledLook: true
    signal clicked

    implicitWidth: pillText.implicitWidth + 24
    implicitHeight: 28
    width: implicitWidth
    height: implicitHeight
    radius: 14
    opacity: enabledLook ? 1 : 0.4
    color: primary ? Theme.accent : (pillMouse.containsMouse ? Theme.v_hover : Theme.v_fill_soft)
    border.width: 1
    border.color: danger ? Theme.error : Theme.v_stroke

    Text {
        id: pillText
        anchors.centerIn: parent
        text: pill.text
        color: pill.primary ? Theme.background : (pill.danger ? Theme.error : Theme.text)
        font.family: Theme.font_family
        font.pixelSize: 12
    }
    MouseArea {
        id: pillMouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: pill.enabledLook
        cursorShape: Qt.PointingHandCursor
        onClicked: pill.clicked()
    }
}
