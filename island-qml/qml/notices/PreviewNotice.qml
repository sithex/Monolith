import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import com.monolith.island 1.0

// Hover preview (Tauri PreviewNotice.tsx): one row, 64 px. The open button routes to the terminal,
// or, for a notification preview, to Agents / Notifications. The x button dismisses only this
// preview (by rev); it never removes history or touches the PTY.
//
// Buttons keep hoverEnabled off and use passive HoverHandlers: an accepting hover item here would
// make the surface's pointer-tracking MouseArea see an exit and collapse the preview under the cursor.
Item {
    id: root
    required property var notices
    implicitHeight: 64
    height: implicitHeight

    RowLayout {
        anchors.fill: parent
        spacing: 10

        AbstractButton {
            id: open
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumWidth: 0
            hoverEnabled: false
            enabled: root.notices.seeded
            leftPadding: 8
            rightPadding: 8
            topPadding: 6
            bottomPadding: 6
            Accessible.role: Accessible.Button
            Accessible.name: root.notices.label + ", " + root.notices.subtitle
            Accessible.onPressAction: open.clicked()
            onClicked: root.notices.openPreview()

            contentItem: Column {
                spacing: 4
                Text {
                    width: parent.width
                    text: root.notices.label
                    color: Theme.text
                    font.family: Theme.font_family
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    textFormat: Text.PlainText
                }
                Text {
                    width: parent.width
                    text: root.notices.subtitle
                    color: Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 11
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    textFormat: Text.PlainText
                }
            }
            background: Rectangle {
                radius: 10
                color: openHover.hovered || open.visualFocus ? Theme.v_hover : "transparent"
                HoverHandler {
                    id: openHover
                    cursorShape: Qt.PointingHandCursor
                }
            }
        }

        AbstractButton {
            id: dismiss
            Layout.preferredWidth: 32
            Layout.preferredHeight: 32
            Layout.alignment: Qt.AlignVCenter
            hoverEnabled: false
            enabled: root.notices.seeded
            padding: 0
            Accessible.role: Accessible.Button
            Accessible.name: "Dismiss preview"
            Accessible.onPressAction: dismiss.clicked()
            onClicked: root.notices.dismissPreview()

            contentItem: Text {
                text: "\u00d7"
                color: Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: 20
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
                radius: 8
                color: dismissHover.hovered || dismiss.visualFocus ? Theme.v_hover : Theme.v_fill_soft
                border.width: 1
                border.color: dismiss.visualFocus ? Theme.accent : Theme.v_stroke
                HoverHandler {
                    id: dismissHover
                    cursorShape: Qt.PointingHandCursor
                }
            }
            InstantTooltip {
                target: dismiss
                text: "Dismiss preview"
                shown: dismiss.enabled && (dismissHover.hovered || dismiss.visualFocus) && !dismiss.down
            }
        }
    }
}
