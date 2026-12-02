pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

ColumnLayout {
    id: root

    property bool setupSkipped: false
    signal subscriptionUpdated(bool connected)

    spacing: 8
    Layout.fillWidth: true

    SettingsIpc { id: ipc }

    property bool configured: false
    property bool loaded: false
    property string provider: "google"
    property string urlDraft: ""
    property bool editing: false
    property bool confirmDisconnect: false
    property bool busy: false
    property string errorText: ""

    readonly property var providers: ({
        google: {
            name: "Google",
            example: "https://calendar.google.com/calendar/ical/…/private-…/basic.ics",
            steps: [
                "On a computer, open calendar.google.com (the phone app can’t show this link).",
                "Click the gear ⚙ → Settings, then pick your calendar under “Settings for my calendars” on the left.",
                "Scroll to “Integrate calendar” and copy “Secret address in iCal format” (it ends in basic.ics).",
                "Paste it below and press Connect."
            ]
        },
        outlook: {
            name: "Outlook",
            example: "https://outlook.office365.com/owa/calendar/…/calendar.ics",
            steps: [
                "Open Outlook on the web → Settings ⚙ → Calendar → Shared calendars.",
                "Under “Publish a calendar”, pick your calendar and “Can view all details”, then Publish.",
                "Copy the ICS link and paste it below."
            ]
        },
        icloud: {
            name: "iCloud",
            example: "webcal://p…-caldav.icloud.com/published/2/…",
            steps: [
                "Open icloud.com/calendar and click the share icon next to a calendar.",
                "Tick “Public Calendar” and copy the webcal:// link.",
                "Paste it below and press Connect."
            ]
        }
    })

    function friendlyError(msg) {
        let t = String(msg || "");
        if (/HTTPS|URL invalid/i.test(t)) return "That doesn’t look like a calendar link. Paste the full https:// (or webcal://) address.";
        if (/HTTP failure/i.test(t)) return "The calendar server refused that link. Check it is the private/secret iCal address.";
        if (/request failed|body failed/i.test(t)) return "Couldn’t reach the calendar server. Check your connection and try again.";
        if (/Invalid calendar|encoding/i.test(t)) return "That link didn’t return a calendar (ICS) file.";
        if (/too large/i.test(t)) return "That calendar is larger than 1 MB, which the island can’t load.";
        return t;
    }

    function refreshStatus() {
        let start = new Date();
        let startS = Math.floor(start.getTime() / 1000);
        ipc.invoke("calendar_get", {
            query: {
                startS: startS,
                endS: startS + 86400,
                localOffsetS: -start.getTimezoneOffset() * 60
            }
        }, function(ok, data) {
            if (!ok || !data) return;
            root.loaded = true;
            root.configured = Boolean(data.configured);
        });
    }

    function setSubscription(urlOrNull) {
        busy = true;
        errorText = "";
        ipc.invoke("calendar_set_subscription", { url: urlOrNull }, function(ok, data) {
            root.busy = false;
            if (!ok) {
                root.errorText = root.friendlyError(data);
                return;
            }
            root.configured = urlOrNull !== null;
            root.loaded = true;
            root.urlDraft = "";
            root.editing = false;
            root.confirmDisconnect = false;
            root.subscriptionUpdated(urlOrNull !== null);
            root.refreshStatus();
        });
    }

    Connections {
        target: Backend
        function onEvent(name, payloadJson) {
            if (name !== "calendar-changed") return;
            try {
                let p = JSON.parse(payloadJson);
                if (p && p.configured !== undefined) {
                    root.configured = Boolean(p.configured);
                    root.loaded = true;
                }
            } catch (e) {}
        }
    }

    Component.onCompleted: {
        if (ipc.bootstrapAllowed) refreshStatus();
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 2
        spacing: 8

        Rectangle {
            visible: root.configured
            Layout.preferredWidth: 8
            Layout.preferredHeight: 8
            radius: 4
            color: Theme.primary
        }

        Text {
            Layout.fillWidth: true
            text: root.configured
                ? "Calendar subscription connected · read-only"
                : (root.setupSkipped ? "Not connected · setup prompt skipped" : "Not connected")
            color: root.configured ? Theme.text : Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 12
            font.weight: root.configured ? Font.Medium : Font.Normal
            wrapMode: Text.WordWrap
        }

        SettingsButton {
            visible: !root.configured
            text: root.editing ? "Close" : "Connect"
            variant: root.editing ? "quiet" : "secondary"
            implicitHeight: 25.6
            controlEnabled: !root.busy
            onClicked: {
                root.editing = !root.editing;
                root.errorText = "";
            }
        }

        SettingsButton {
            visible: root.configured && !root.confirmDisconnect
            text: root.editing ? "Close" : "Change link"
            variant: "quiet"
            implicitHeight: 25.6
            controlEnabled: !root.busy
            onClicked: {
                root.editing = !root.editing;
                root.errorText = "";
            }
        }

        SettingsButton {
            visible: root.configured && !root.confirmDisconnect
            text: "Disconnect"
            variant: "quiet"
            implicitHeight: 25.6
            controlEnabled: !root.busy
            onClicked: root.confirmDisconnect = true
        }

        SettingsButton {
            visible: root.configured && root.confirmDisconnect
            text: "Keep"
            variant: "quiet"
            implicitHeight: 25.6
            controlEnabled: !root.busy
            onClicked: root.confirmDisconnect = false
        }

        SettingsButton {
            visible: root.configured && root.confirmDisconnect
            text: root.busy ? "Removing…" : "Disconnect"
            variant: "danger"
            implicitHeight: 25.6
            controlEnabled: !root.busy
            onClicked: root.setSubscription(null)
        }
    }

    ColumnLayout {
        visible: root.editing
        Layout.fillWidth: true
        spacing: 8

        SettingsSegmented {
            value: root.provider
            options: [
                { value: "google", label: "Google" },
                { value: "outlook", label: "Outlook" },
                { value: "icloud", label: "iCloud" }
            ]
            onSelected: function(p) { root.provider = p; }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            Repeater {
                model: root.providers[root.provider].steps
                Text {
                    required property string modelData
                    required property int index
                    text: (index + 1) + ". " + modelData
                    color: Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                radius: 10
                color: Qt.rgba(Qt.color(Theme.background).r, Qt.color(Theme.background).g, Qt.color(Theme.background).b, 0.55)
                border.width: 1
                border.color: urlInput.activeFocus ? Theme.accent : Theme.v_stroke_hi

                TextInput {
                    id: urlInput
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    verticalAlignment: TextInput.AlignVCenter
                    text: root.urlDraft
                    color: Theme.text
                    font.family: Theme.mono_family
                    font.pixelSize: 11
                    onTextEdited: {
                        root.urlDraft = text;
                        root.errorText = "";
                    }
                    Keys.onReturnPressed: if (root.urlDraft.trim() !== "" && !root.busy) root.setSubscription(root.urlDraft.trim())

                    Text {
                        visible: urlInput.text === ""
                        text: root.providers[root.provider].example
                        color: Theme.text_hint
                        font: urlInput.font
                        elide: Text.ElideRight
                        width: parent.width
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }

            SettingsButton {
                text: root.busy ? "Connecting…" : "Connect"
                variant: "primary"
                implicitHeight: 30
                controlEnabled: !(root.busy || root.urlDraft.trim() === "")
                onClicked: root.setSubscription(root.urlDraft.trim())
            }

            SettingsButton {
                text: "Cancel"
                variant: "quiet"
                implicitHeight: 30
                controlEnabled: !root.busy
                onClicked: {
                    root.editing = false;
                    root.errorText = "";
                }
            }
        }
    }

    Text {
        visible: root.errorText !== ""
        text: root.errorText
        color: Theme.error
        font.family: Theme.font_family
        font.pixelSize: 11
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }
}
