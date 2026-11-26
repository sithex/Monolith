pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import com.monolith.island 1.0
import "./settings"

Item {
    id: root

    property bool active: true
    property var persistedState: null
    readonly property int preferredContentHeight: contentCol.implicitHeight + 12
    implicitHeight: contentCol.implicitHeight + 12

    signal openWeatherLocationSettings()

    SettingsIpc { id: ipc }

    readonly property color cardFill: Theme.is_light && Theme.translucent
        ? Qt.rgba(Qt.color(Theme.text).r, Qt.color(Theme.text).g, Qt.color(Theme.text).b, 0.06)
        : Theme.v_fill

    property var weather: null
    property var power: null
    property var bluetoothDevices: []
    property string weatherServiceReason: ""
    property string powerServiceReason: ""
    property string btServiceReason: ""
    property bool refreshingWeather: false

    readonly property var wmoConditions: ({
        0: "Clear sky", 1: "Mainly clear", 2: "Partly cloudy", 3: "Overcast",
        45: "Fog", 48: "Depositing rime fog",
        51: "Light drizzle", 53: "Moderate drizzle", 55: "Dense drizzle",
        56: "Light freezing drizzle", 57: "Dense freezing drizzle",
        61: "Slight rain", 63: "Moderate rain", 65: "Heavy rain",
        66: "Light freezing rain", 67: "Heavy freezing rain",
        71: "Slight snowfall", 73: "Moderate snowfall", 75: "Heavy snowfall",
        77: "Snow grains",
        80: "Slight rain showers", 81: "Moderate rain showers", 82: "Violent rain showers",
        85: "Slight snow showers", 86: "Heavy snow showers",
        95: "Thunderstorm", 96: "Thunderstorm with slight hail", 97: "Heavy thunderstorm", 99: "Thunderstorm with heavy hail"
    })

    readonly property var powerLabels: ({
        charging: "Charging",
        fullyCharged: "Fully charged",
        discharging: "On battery",
        unknown: "Charge state unknown",
        empty: "Empty",
        pendingCharge: "Pending charge",
        pendingDischarge: "Pending discharge"
    })

    function weatherIconName(code, isDay) {
        if (code === null || code === undefined || !wmoConditions[code]) return "weather";
        if (code <= 1) return isDay === false ? "moon" : "sun";
        if (code >= 95) return "storm";
        if (code >= 71 && code <= 86 && code !== 80 && code !== 81 && code !== 82) return "snow";
        if (code >= 51) return "rain";
        return "cloud";
    }

    function conditionLabel(code) {
        if (code === null || code === undefined) return "Unknown condition";
        return wmoConditions[code] || ("Unknown condition · WMO " + code);
    }

    function formattedTemp() {
        if (!weather || weather.temp === null || weather.temp === undefined) return "--";
        let suffix = weather.unit === "fahrenheit" ? "°F" : "°C";
        return Math.round(Number(weather.temp)) + suffix;
    }

    function relativeUpdatedLabel() {
        if (!weather || weather.updatedAt === null || weather.updatedAt === undefined) return "";
        let secs = Math.max(0, Math.floor((Date.now() - Number(weather.updatedAt)) / 1000));
        if (secs < 60) return "just now";
        let mins = Math.floor(secs / 60);
        if (mins < 60) return mins + " min ago";
        let hrs = Math.floor(mins / 60);
        return hrs + " hr ago";
    }

    function loadBootstrap() {
        ipc.invoke("island_bootstrap", {}, function(ok, data) {
            if (!ok || !data) return;
            if (data.weather) root.weather = data.weather;
            if (data.power) root.power = data.power;
            if (data.bluetooth && Array.isArray(data.bluetooth.devices)) {
                root.bluetoothDevices = data.bluetooth.devices;
            }
            if (Array.isArray(data.services)) {
                for (let i = 0; i < data.services.length; ++i) {
                    let s = data.services[i];
                    if (s.name === "weather") root.weatherServiceReason = s.available ? "" : (s.detail || "Unavailable");
                    if (s.name === "power") root.powerServiceReason = s.available ? "" : (s.detail || "Unavailable");
                    if (s.name === "bluetooth") root.btServiceReason = s.available ? "" : (s.detail || "Unavailable");
                }
            }
        });
    }

    Connections {
        target: Backend
        function onEvent(name, payloadJson) {
            try {
                let p = JSON.parse(payloadJson);
                if (name === "weather-changed") {
                    root.weather = p;
                } else if (name === "power-changed") {
                    root.power = p;
                } else if (name === "bluetooth-changed") {
                    root.bluetoothDevices = (p && Array.isArray(p.devices)) ? p.devices : [];
                } else if (name === "service-status" && p && p.name) {
                    let reason = p.available ? "" : (p.detail || "Unavailable");
                    if (p.name === "weather") root.weatherServiceReason = reason;
                    else if (p.name === "power") root.powerServiceReason = reason;
                    else if (p.name === "bluetooth") root.btServiceReason = reason;
                }
            } catch (e) {}
        }
    }

    Component.onCompleted: {
        if (persistedState && persistedState.contentY > 0)
            Qt.callLater(() => { qiScroll.contentY = persistedState.contentY; });
        if (ipc.bootstrapAllowed) loadBootstrap();
    }
    Component.onDestruction: {
        if (persistedState) persistedState.contentY = qiScroll.contentY;
    }
    onActiveChanged: if (active && ipc.bootstrapAllowed) loadBootstrap()

    Flickable {
        id: qiScroll
        anchors.fill: parent
        anchors.topMargin: 4
        anchors.bottomMargin: 4
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: width
        contentHeight: contentCol.implicitHeight + 8

        ScrollBar.vertical: ScrollBar {
            id: qiVBar
            policy: ScrollBar.AsNeeded
            width: 6
            anchors.right: qiScroll.right
            anchors.rightMargin: 2
            background: Item {}
            contentItem: Rectangle {
                implicitWidth: 4
                radius: 2
                color: Theme.v_stroke_hi
                visible: qiScroll.contentHeight > qiScroll.height
                opacity: qiVBar.pressed ? 0.95 : (qiVBar.hovered || qiVBar.active ? 0.8 : 0.45)
            }
        }

        ColumnLayout {
            id: contentCol
            x: 6
            y: 0
            width: Math.max(80, qiScroll.width - 18)
            spacing: 14

            // ── CARD 1: WEATHER ──────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: weatherCol.implicitHeight + 28
                radius: 16
                color: root.cardFill
                border.width: 0.5
                border.color: Theme.v_stroke

                ColumnLayout {
                    id: weatherCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 14
                    spacing: 10

                    Text {
                        text: "Weather"
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        Layout.fillWidth: true
                    }

                    // Weather active reading
                    ColumnLayout {
                        visible: Boolean(root.weather && root.weather.available)
                        Layout.fillWidth: true
                        spacing: 4

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            IslandIcon {
                                name: root.weather ? root.weatherIconName(root.weather.code, root.weather.isDay) : "weather"
                                size: 32
                                tintColor: Theme.accent
                            }

                            Text {
                                text: root.formattedTemp()
                                color: Theme.text
                                font.family: Theme.font_family
                                font.pixelSize: 28
                                font.weight: Font.Normal
                                font.letterSpacing: -0.5
                            }

                            Rectangle {
                                visible: Boolean(root.weather && root.weather.stale)
                                Layout.preferredHeight: 18
                                Layout.preferredWidth: staleLabel.implicitWidth + 10
                                radius: 9
                                color: Theme.v_fill
                                border.width: 1
                                border.color: Theme.error
                                Text {
                                    id: staleLabel
                                    anchors.centerIn: parent
                                    text: "Stale"
                                    color: Theme.error
                                    font.family: Theme.font_family
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }
                            }
                        }

                        Text {
                            text: root.weather ? root.conditionLabel(root.weather.code) : "Unknown condition"
                            color: Theme.text
                            font.family: Theme.font_family
                            font.pixelSize: 13
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                            Layout.topMargin: 2
                        }

                        Text {
                            text: {
                                let placeName = (root.weather && root.weather.place && root.weather.place.name)
                                    ? root.weather.place.name
                                    : "Location unavailable";
                                let rel = root.relativeUpdatedLabel();
                                return rel ? (placeName + " · " + rel) : placeName;
                            }
                            color: Theme.text_hint
                            font.family: Theme.font_family
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                    }

                    RowLayout {
                        visible: !root.weather || !root.weather.available
                        Layout.fillWidth: true
                        spacing: 8

                        IslandIcon {
                            name: "weather"
                            size: 16
                            tintColor: Theme.text_secondary
                        }

                        Text {
                            text: root.weatherServiceReason || "Weather unavailable — set a location in Settings."
                            color: Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 13
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }

                        SettingsButton {
                            visible: root.weather && !root.weather.available && root.weather.detail === "no-location"
                            text: "Choose location"
                            variant: "quiet"
                            onClicked: root.openWeatherLocationSettings()
                        }
                    }
                }
            }

            // ── CARD 2: BATTERY / POWER ──────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: powerCol.implicitHeight + 28
                radius: 16
                color: root.cardFill
                border.width: 0.5
                border.color: Theme.v_stroke

                ColumnLayout {
                    id: powerCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 14
                    spacing: 10

                    Text {
                        text: "Battery"
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        Layout.fillWidth: true
                    }

                    ColumnLayout {
                        visible: Boolean(root.power && root.power.available)
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            visible: root.power && !root.power.present
                            text: "No battery present"
                            color: Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 13
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }

                        RowLayout {
                            visible: Boolean(root.power && root.power.present)
                            Layout.fillWidth: true
                            spacing: 12
                            IslandIcon { name: "power"; size: 32; tintColor: Theme.accent }
                            Text {
                                text: (root.power && root.power.percent !== null && root.power.percent !== undefined)
                                    ? (Math.round(root.power.percent) + "%")
                                    : "Unknown charge"
                                color: Theme.text
                                font.family: Theme.font_family
                                font.pixelSize: 28
                                font.weight: Font.Normal
                                font.letterSpacing: -0.5
                            }
                        }

                        Text {
                            visible: Boolean(root.power && root.power.present)
                            text: root.power ? (root.powerLabels[root.power.state] || "Charge state unknown") : ""
                            color: Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 13
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                    }

                    RowLayout {
                        visible: !root.power || !root.power.available
                        Layout.fillWidth: true
                        spacing: 8
                        IslandIcon { name: "power"; size: 16; tintColor: Theme.text_secondary }
                        Text {
                            text: root.powerServiceReason || "Power unavailable"
                            color: Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 13
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                    }
                }
            }

            // ── CARD 3: BLUETOOTH ────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: btCol.implicitHeight + 28
                radius: 16
                color: root.cardFill
                border.width: 0.5
                border.color: Theme.v_stroke

                ColumnLayout {
                    id: btCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 14
                    spacing: 10

                    Text {
                        text: "Bluetooth"
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        Layout.fillWidth: true
                    }

                    RowLayout {
                        visible: root.btServiceReason !== ""
                        Layout.fillWidth: true
                        spacing: 8
                        IslandIcon { name: "bluetooth"; size: 16; tintColor: Theme.text_secondary }
                        Text {
                            text: root.btServiceReason
                            color: Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 13
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                    }

                    ColumnLayout {
                        visible: root.btServiceReason === "" && root.bluetoothDevices.length === 0
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        Layout.bottomMargin: 4
                        spacing: 6
                        IslandIcon {
                            Layout.alignment: Qt.AlignHCenter
                            name: "bluetooth"
                            size: 20
                            tintColor: Theme.text_secondary
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: "No Bluetooth devices"
                            color: Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 13
                            wrapMode: Text.WordWrap
                        }
                    }

                    ColumnLayout {
                        visible: root.btServiceReason === "" && root.bluetoothDevices.length > 0
                        Layout.fillWidth: true
                        spacing: 0

                        Repeater {
                            model: root.bluetoothDevices
                            ColumnLayout {
                                id: btRow
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                spacing: 0

                                Rectangle {
                                    visible: btRow.index > 0
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 1
                                    color: Theme.v_stroke
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 8
                                    Layout.bottomMargin: 8
                                    spacing: 10

                                    IslandIcon { name: "bluetooth"; size: 16; tintColor: btRow.modelData.connected ? Theme.primary : Theme.text_hint }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text {
                                            text: btRow.modelData.name || btRow.modelData.address || "Device"
                                            color: Theme.text
                                            font.family: Theme.font_family
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                        Text {
                                            text: btRow.modelData.connected ? "Connected" : (btRow.modelData.paired ? "Paired · Disconnected" : "Disconnected")
                                            color: Theme.text_hint
                                            font.family: Theme.font_family
                                            font.pixelSize: 11
                                        }
                                    }

                                    Text {
                                        text: (btRow.modelData.batteryPercent !== null && btRow.modelData.batteryPercent !== undefined)
                                            ? (btRow.modelData.batteryPercent + "%")
                                            : "Battery unknown"
                                        color: Theme.text_secondary
                                        font.family: Theme.font_family
                                        font.pixelSize: 11
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
