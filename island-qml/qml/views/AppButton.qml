pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Action button (controls.css family): secondary / primary / quiet / danger variants, 6px radius.
Rectangle {
    id: root
    property string text
    property string variant: "secondary"
    property bool enabledLook: true
    property int fontSize: 12
    signal clicked

    implicitWidth: label.implicitWidth + 24
    implicitHeight: 28
    radius: 6
    opacity: enabledLook ? 1 : 0.4
    color: {
        const hov = area.containsMouse && enabledLook;
        if (variant === "primary")
            return hov ? Qt.darker(Theme.accent, 1.08) : Theme.accent;
        if (variant === "quiet")
            return hov ? Theme.v_hover : "transparent";
        if (variant === "danger")
            return Qt.alpha(Theme.error, hov ? 0.28 : 0.18);
        return hov ? Theme.v_hover : Theme.v_fill_hi;
    }
    Text {
        id: label
        anchors.centerIn: parent
        text: root.text
        color: root.variant === "primary" ? Theme.background : (root.variant === "danger" ? Theme.error : (root.variant === "quiet" ? Theme.text_secondary : Theme.text))
        font.family: Theme.font_family
        font.pixelSize: root.fontSize
        font.weight: root.variant === "primary" ? Font.DemiBold : Font.Normal
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        enabled: root.enabledLook
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
