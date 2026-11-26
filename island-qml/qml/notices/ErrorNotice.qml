import QtQuick
import com.monolith.island 1.0

// Short error message inside the open island (Tauri .island-error): bottom-centre, click to
// dismiss, auto-dismissed after 8 s by NoticeController. Shown only while the island is large.
// Root is an Item because IslandSurface loads this inside Loader { anchors.fill: parent }.
Item {
    id: root
    required property var notices

    readonly property bool open: root.notices.errorText !== "" && Shell.mode === "large"
    property string shownText: root.notices ? root.notices.errorText : ""
    readonly property color errorColor: Qt.color(Theme.error)

    // Ensure the Loader hosting ErrorNotice stacks above ViewPager (requested on IslandSurface.qml).
    Component.onCompleted: if (parent && parent.z < 40) parent.z = 40

    Connections {
        target: root.notices
        function onErrorTextChanged() {
            if (root.notices.errorText !== "") root.shownText = root.notices.errorText;
        }
    }

    Rectangle {
        id: pill
        width: Math.min(root.width - 48, Math.ceil(label.implicitWidth) + 42)
        height: Math.ceil(label.implicitHeight) + 16
        x: Math.round((root.width - width) / 2)
        y: root.height - height - 14 + (root.open ? 0 : 10)
        z: 40
        radius: 16
        color: Qt.tint(Theme.raised, Qt.rgba(root.errorColor.r, root.errorColor.g, root.errorColor.b, 0.14))
        border.width: 1
        border.color: Qt.rgba(root.errorColor.r, root.errorColor.g, root.errorColor.b, 0.45)
        opacity: root.open ? 1 : 0
        visible: opacity > 0

        Behavior on opacity {
            NumberAnimation { duration: Theme.reduce_motion ? 120 : (root.open ? 240 : 140); easing.type: Easing.OutCubic }
        }
        Behavior on y {
            enabled: !Theme.reduce_motion
            NumberAnimation { duration: root.open ? 240 : 140; easing.type: Easing.OutCubic }
        }

        Accessible.role: Accessible.AlertMessage
        Accessible.name: root.shownText

        Rectangle {
            x: 14
            y: Math.round((parent.height - height) / 2) + 1
            width: 6
            height: 6
            radius: 3
            color: Theme.error
        }
        Text {
            id: label
            x: 28
            y: 8
            width: pill.width - 42
            text: root.shownText
            color: Theme.text
            font.family: Theme.font_family
            font.pixelSize: 13
            lineHeight: 1.35
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            textFormat: Text.PlainText
        }
        MouseArea {
            anchors.fill: parent
            enabled: root.open
            cursorShape: Qt.PointingHandCursor
            onClicked: root.notices.clearError()
        }
    }
}
