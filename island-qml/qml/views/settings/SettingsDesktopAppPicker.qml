pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

ColumnLayout {
    id: root

    property Item anchorRoot: null

    signal pickedApp(var app)

    spacing: 6

    property bool open: false
    property bool loading: false
    property string errorText: ""
    property string query: ""
    property var apps: []

    SettingsIpc { id: ipc }

    function filteredOptions() {
        let q = query.trim().toLowerCase();
        let out = [];
        for (let i = 0; i < apps.length; ++i) {
            let a = apps[i];
            if (!a || !a.name) continue;
            if (!q || String(a.name).toLowerCase().indexOf(q) >= 0) {
                out.push({ value: a.id, label: a.name });
            }
        }
        return out;
    }

    function toggleOpen() {
        if (open) {
            open = false;
            return;
        }
        open = true;
        loading = true;
        errorText = "";
        query = "";
        ipc.invoke("desktop_apps_list", {}, function(ok, data) {
            root.loading = false;
            if (!ok) {
                root.errorText = typeof data === "string" ? data : "Failed to read desktop apps";
                root.apps = [];
                return;
            }
            root.apps = Array.isArray(data) ? data : [];
        });
    }

    SettingsButton {
        text: root.open ? "Cancel app selection" : "Choose desktop app…"
        variant: "quiet"
        onClicked: root.toggleOpen()
    }

    ColumnLayout {
        visible: root.open
        Layout.fillWidth: true
        spacing: 6

        Text {
            visible: root.loading
            text: "Reading installed apps…"
            color: Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 11
        }

        Text {
            visible: !root.loading && root.errorText !== ""
            text: root.errorText
            color: Theme.error
            font.family: Theme.font_family
            font.pixelSize: 11
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }

        Rectangle {
            visible: !root.loading && root.errorText === ""
            Layout.fillWidth: true
            Layout.preferredHeight: 28
            radius: 8
            color: Qt.rgba(Qt.color(Theme.background).r, Qt.color(Theme.background).g, Qt.color(Theme.background).b, 0.55)
            border.width: 1
            border.color: filterInput.activeFocus ? Theme.accent : Theme.v_stroke_hi

            TextInput {
                id: filterInput
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                verticalAlignment: TextInput.AlignVCenter
                text: root.query
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: 12
                onTextEdited: root.query = text

                Text {
                    visible: filterInput.text === ""
                    text: "Find an installed app…"
                    color: Theme.text_hint
                    font: filterInput.font
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }

        SettingsDropdown {
            visible: !root.loading && root.errorText === "" && root.apps.length > 0
            Layout.fillWidth: true
            value: ""
            placeholder: "Choose an app…"
            options: root.filteredOptions()
            onSelected: function(appId) {
                for (let i = 0; i < root.apps.length; ++i) {
                    if (root.apps[i].id === appId) {
                        root.open = false;
                        root.pickedApp(root.apps[i]);
                        return;
                    }
                }
            }
        }

        Text {
            visible: !root.loading && root.errorText === "" && root.apps.length === 0
            text: "No desktop apps available."
            color: Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 11
        }
    }
}
