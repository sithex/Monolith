pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Action button family matching Tauri UI v5.4.1 (removed)
Rectangle {
    id: root

    property string text: ""
    property string variant: "secondary" // "primary" | "secondary" | "quiet" | "danger"
    property bool controlEnabled: true
    property bool pressedHighlight: false
    property real horizontalPadding: 12
    property string fontFamily: Theme.font_family
    property int fontPixelSize: 13
    // CSS .link in Settings rows: 13px/1.2, 4px vertical padding,
    // and 1px transparent border (controls.css:5–14).
    property bool inlineLink: false
    readonly property bool hovered: btnMouse.containsMouse
    readonly property bool pressed: btnMouse.pressed

    signal clicked()

    implicitWidth: labelText.implicitWidth + (horizontalPadding + (inlineLink ? 1 : 0)) * 2
    implicitHeight: inlineLink ? (fontPixelSize === 13 ? 25.59375 : labelText.implicitHeight + 10) : 28
    radius: 6
    opacity: controlEnabled ? 1.0 : 0.4
    layer.enabled: !controlEnabled
    scale: btnMouse.pressed && controlEnabled && !Theme.reduce_motion ? 0.97 : 1.0

    color: {
        if (pressedHighlight) {
            return Qt.tint(Theme.surface, Qt.rgba(Qt.color(Theme.accent).r, Qt.color(Theme.accent).g, Qt.color(Theme.accent).b, 0.18));
        }
        if (variant === "primary") {
            return btnMouse.containsMouse && controlEnabled
                ? Qt.lighter(Theme.accent, 1.08)
                : Theme.accent;
        }
        if (variant === "danger") {
            const e = Qt.color(Theme.error);
            return Qt.rgba(e.r, e.g, e.b, btnMouse.containsMouse && controlEnabled ? 0.24 : 0.16);
        }
        if (variant === "quiet") {
            return btnMouse.containsMouse && controlEnabled ? Theme.v_hover : "transparent";
        }
        return btnMouse.containsMouse && controlEnabled ? Theme.v_hover : Theme.v_fill_hi;
    }

    Text {
        id: labelText
        anchors.centerIn: parent
        text: root.text
        color: {
            if (root.pressedHighlight) return Theme.accent;
            if (root.variant === "primary") return Theme.is_light ? "#ffffff" : Theme.background;
            if (root.variant === "danger") return Theme.error;
            if (root.variant === "quiet") return btnMouse.containsMouse && root.controlEnabled ? Theme.text : Theme.text_secondary;
            return Theme.text;
        }
        font.family: root.fontFamily
        font.pixelSize: root.fontPixelSize
        font.weight: root.variant === "primary" ? Font.DemiBold : Font.Normal
    }

    MouseArea {
        id: btnMouse
        anchors.fill: parent
        enabled: root.controlEnabled
        hoverEnabled: true
        cursorShape: root.controlEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPressed: Shell.play_click(false)
        onClicked: root.clicked()
    }
}
