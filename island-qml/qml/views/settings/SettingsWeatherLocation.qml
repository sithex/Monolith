pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

ColumnLayout {
    id: root

    property var value: null

    signal savePlace(var place)

    // surface.css:226–235 — 4px block-start pad, 6px gap, 30px search.
    spacing: 6
    Layout.fillWidth: true

    property string query: ""
    property var places: []
    property bool busy: false
    property string errorText: ""
    property int generation: 0

    SettingsIpc { id: ipc }

    function runSearch() {
        let q = query.trim();
        if (!q) return;
        generation += 1;
        let reqGen = generation;
        busy = true;
        errorText = "";
        ipc.invoke("weather_geocode", { query: q }, function(ok, data) {
            if (reqGen !== root.generation) return;
            root.busy = false;
            if (!ok) {
                root.errorText = typeof data === "string" ? data : "Geocode lookup failed";
                return;
            }
            root.places = Array.isArray(data) ? data : [];
            if (root.places.length === 0) root.errorText = "No matching places";
        });
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 4
        spacing: 6

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
                text: root.value ? (root.value.name + " · " + root.value.country) : "No location selected"
                color: root.value ? Theme.text : Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: 12
                font.weight: root.value ? Font.Medium : Font.Normal
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            Text {
                visible: Boolean(root.value)
                text: root.value ? (root.value.latitude + ", " + root.value.longitude) : ""
                color: Theme.text_hint
                font.family: Theme.mono_family
                font.pixelSize: 11
            }
        }

        SettingsButton {
            text: "Clear location"
            variant: "quiet"
            implicitHeight: 25.6
            controlEnabled: Boolean(root.value)
            onClicked: {
                root.places = [];
                root.errorText = "";
                root.savePlace(null);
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
            border.color: searchBox.activeFocus ? Theme.accent : Theme.v_stroke_hi

            TextInput {
                id: searchBox
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                verticalAlignment: TextInput.AlignVCenter
                text: root.query
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: 12
                onTextEdited: root.query = text
                Keys.onReturnPressed: root.runSearch()

                Text {
                    visible: searchBox.text === ""
                    text: "City or place"
                    color: Theme.text_hint
                    font: searchBox.font
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }

        SettingsButton {
            text: root.busy ? "Searching…" : "Find"
            variant: "secondary"
            implicitHeight: 30
            controlEnabled: !(root.busy || root.query.trim() === "")
            onClicked: root.runSearch()
        }
    }

    ColumnLayout {
        visible: root.places.length > 0
        Layout.fillWidth: true
        spacing: 4

        Repeater {
            model: root.places
            SettingsButton {
                required property var modelData
                Layout.fillWidth: true
                text: modelData.name + " · " + modelData.latitude + ", " + modelData.longitude + " · " + modelData.country
                variant: "quiet"
                onClicked: {
                    let picked = modelData;
                    root.places = [];
                    root.errorText = "";
                    root.savePlace(picked);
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
