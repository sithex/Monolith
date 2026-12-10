pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import ".." as Views
import "../settings"

// Subscription banner / card (hidden when unconfigured and skipped, preserving local features and existing accounts)
Rectangle {
    id: card
    required property Views.CalendarView view

    visible: subCol.configured || card.view.subEditing || !card.view.setupSkipped
    Layout.fillWidth: true
    implicitHeight: subCol.implicitHeight + 28
    radius: 16
    color: Theme.is_light && Theme.translucent
        ? Qt.rgba(Qt.color(Theme.text).r, Qt.color(Theme.text).g, Qt.color(Theme.text).b, 0.06)
        : Theme.v_fill
    border.width: 0.5
    border.color: Theme.v_stroke

    ColumnLayout {
        id: subCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 14
        spacing: 10

        readonly property bool configured: Boolean(card.view.calendarData && card.view.calendarData.configured)

        // Connected summary bar
        RowLayout {
            visible: subCol.configured && !card.view.subEditing
            Layout.fillWidth: true
            spacing: 8

            Rectangle { Layout.preferredWidth: 8; Layout.preferredHeight: 8; radius: 4; color: Theme.primary }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Text { text: "Calendar subscription connected"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.DemiBold }
                Text { text: "Phone calendar · read-only · refreshes ~15 min"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 11 }
            }

            SettingsButton {
                visible: !card.view.subConfirmDisconnect
                text: "Change link"
                variant: "quiet"
                controlEnabled: !card.view.subBusy
                onClicked: { card.view.subEditing = true; card.view.subError = ""; }
            }

            SettingsButton {
                visible: !card.view.subConfirmDisconnect
                text: "Disconnect"
                variant: "quiet"
                controlEnabled: !card.view.subBusy
                onClicked: card.view.subConfirmDisconnect = true
            }

            SettingsButton {
                visible: card.view.subConfirmDisconnect
                text: "Keep"
                variant: "quiet"
                controlEnabled: !card.view.subBusy
                onClicked: card.view.subConfirmDisconnect = false
            }

            SettingsButton {
                visible: card.view.subConfirmDisconnect
                text: card.view.subBusy ? "Removing…" : "Disconnect"
                variant: "danger"
                controlEnabled: !card.view.subBusy
                onClicked: card.view.setSubscription(null)
            }
        }

        // Full subscription setup form (shown directly when !configured or when editing)
        ColumnLayout {
            visible: !subCol.configured || card.view.subEditing
            Layout.fillWidth: true
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                IslandIcon { name: "calendar"; size: 22; tintColor: Theme.error }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Text {
                        text: subCol.configured ? "Change calendar subscription" : "Connect your calendar"
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                    }
                    Text {
                        text: "iCal (ICS) subscription · read-only"
                        color: Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 11
                    }
                }
            }

            Text {
                text: "Shows your phone’s calendar here. Add an event on your phone and it appears on the island within about 15 minutes. It is one-way: events you create on the island stay on this PC. No password is shared; the private link is stored only on this PC and never shown again."
                color: Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: 13
                lineHeight: 1.35
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            SettingsSegmented {
                value: card.view.subProvider
                options: [{ value: "google", label: "Google" }, { value: "outlook", label: "Outlook" }, { value: "icloud", label: "iCloud" }]
                onSelected: function(p) { card.view.subProvider = p; }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                Repeater {
                    model: card.view.providers[card.view.subProvider].steps
                    Text {
                        required property string modelData
                        required property int index
                        text: (index + 1) + ". " + modelData
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 13
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    radius: 10
                    color: Qt.rgba(Qt.color(Theme.background).r, Qt.color(Theme.background).g, Qt.color(Theme.background).b, 0.55)
                    border.width: 0.5
                    border.color: subInput.activeFocus ? Theme.accent : Theme.v_stroke_hi

                    TextInput {
                        id: subInput
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        verticalAlignment: TextInput.AlignVCenter
                        text: card.view.subUrlDraft
                        color: Theme.text
                        font.family: Theme.mono_family
                        font.pixelSize: 12
                        onTextEdited: {
                            card.view.subUrlDraft = text;
                            card.view.subError = "";
                        }

                        Text {
                            visible: subInput.text === ""
                            text: card.view.providers[card.view.subProvider].example
                            color: Theme.text_hint
                            font: subInput.font
                            elide: Text.ElideRight
                            width: parent.width
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }

                SettingsButton {
                    Layout.preferredHeight: 34
                    text: card.view.subBusy ? "Connecting…" : "Connect"
                    variant: "primary"
                    controlEnabled: !(card.view.subBusy || card.view.subUrlDraft.trim() === "")
                    onClicked: card.view.setSubscription(card.view.subUrlDraft.trim())
                }

                SettingsButton {
                    visible: card.view.subEditing
                    text: "Cancel"
                    variant: "quiet"
                    controlEnabled: !card.view.subBusy
                    onClicked: {
                        card.view.subEditing = false;
                        card.view.subError = "";
                    }
                }

                SettingsButton {
                    visible: !subCol.configured && !card.view.subEditing
                    text: "Skip for now"
                    variant: "quiet"
                    controlEnabled: !card.view.subBusy
                    onClicked: card.view.skipSetup()
                }
            }
        }

        Text {
            visible: card.view.subError !== ""
            text: card.view.subError
            color: Theme.error
            font.family: Theme.font_family
            font.pixelSize: 11
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }
    }
}
