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
        clip: true
        contentWidth: width
        contentHeight: contentCol.implicitHeight + 12

        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        ColumnLayout {
            id: contentCol
            width: qiScroll.width - 6
            spacing: 10

            // ── CARD 1: WEATHER ──────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: weatherCol.implicitHeight + 24
                radius: 16
                color: root.cardFill
                border.width: 1
                border.color: Theme.v_stroke

                ColumnLayout {
                    id: weatherCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 12
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        IslandIcon { name: "weather"; size: 15; tintColor: Theme.primary }
                        Text {
                            text: "Weather"
                            color: Theme.text
                            font.family: Theme.font_family
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            Layout.fillWidth: true
                        }

                        SettingsButton {
                            text: "Set location"
                            variant: "quiet"
                            onClicked: root.openWeatherLocationSettings()
                        }

                        SettingsButton {
                            text: root.refreshingWeather ? "Refreshing…" : "Refresh"
                            variant: "secondary"
                            controlEnabled: !root.refreshingWeather
                            onClicked: {
                                root.refreshingWeather = true;
                                ipc.invoke("weather_refresh", {}, function(ok, data) {
                                    root.refreshingWeather = false;
                                    if (ok && data) root.weather = data;
                                });
                            }
                        }
                    }

                    // Weather active reading
                    ColumnLayout {
                        visible: Boolean(root.weather && root.weather.available)
                        Layout.fillWidth: true
                        spacing: 4

                        RowLayout {
                            spacing: 10

                            IslandIcon {
                                name: root.weather ? root.weatherIconName(root.weather.code, root.weather.isDay) : "weather"
                                size: 28
                                tintColor: Theme.accent
                            }

                            Text {
                                text: root.formattedTemp()
                                color: Theme.text
                                font.family: Theme.font_family
                                font.pixelSize: 22
                                font.weight: Font.Bold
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
                            font.pixelSize: 12
                        }

                        Text {
                            text: {
                                let placeName = (root.weather && root.weather.place && root.weather.place.name)
                                    ? root.weather.place.name
                                    : "Location unavailable";
                                let rel = root.relativeUpdatedLabel();
                                return rel ? (placeName + " · " + rel) : placeName;
                            }
                            color: Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 11
                        }
                    }

                    Text {
                        visible: !root.weather || !root.weather.available
                        text: root.weatherServiceReason || "Weather unavailable — set a location in Settings."
                        color: Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 12
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                }
            }

            // ── CARD 2: BATTERY / POWER ──────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: powerCol.implicitHeight + 24
                radius: 16
                color: root.cardFill
                border.width: 1
                border.color: Theme.v_stroke

                ColumnLayout {
                    id: powerCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 12
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        IslandIcon { name: "power"; size: 15; tintColor: Theme.primary }
                        Text {
                            text: "Battery"
                            color: Theme.text
                            font.family: Theme.font_family
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            Layout.fillWidth: true
                        }
                    }

                    ColumnLayout {
                        visible: Boolean(root.power && root.power.available)
                        Layout.fillWidth: true
                        spacing: 4

                        Text {
                            visible: root.power && !root.power.present
                            text: "No battery present"
                            color: Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 12
                        }

                        RowLayout {
                            visible: Boolean(root.power && root.power.present)
                            spacing: 8
                            Text {
                                text: (root.power && root.power.percent !== null && root.power.percent !== undefined)
                                    ? (Math.round(root.power.percent) + "%")
                                    : "Unknown charge"
                                color: Theme.text
                                font.family: Theme.font_family
                                font.pixelSize: 18
                                font.weight: Font.Bold
                            }
                            Text {
                                text: root.power ? (root.powerLabels[root.power.state] || "Charge state unknown") : ""
                                color: Theme.text_secondary
                                font.family: Theme.font_family
                                font.pixelSize: 12
                            }
                        }
                    }

                    Text {
                        visible: !root.power || !root.power.available
                        text: root.powerServiceReason || "Power unavailable"
                        color: Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 12
                    }
                }
            }

            // ── CARD 3: BLUETOOTH ────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: btCol.implicitHeight + 24
                radius: 16
                color: root.cardFill
                border.width: 1
                border.color: Theme.v_stroke

                ColumnLayout {
                    id: btCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 12
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        IslandIcon { name: "bluetooth"; size: 15; tintColor: Theme.primary }
                        Text {
                            text: "Bluetooth"
                            color: Theme.text
                            font.family: Theme.font_family
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            Layout.fillWidth: true
                        }
                    }

                    Text {
                        visible: root.btServiceReason !== ""
                        text: root.btServiceReason
                        color: Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 12
                    }

                    Text {
                        visible: root.btServiceReason === "" && root.bluetoothDevices.length === 0
                        text: "No Bluetooth devices"
                        color: Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 12
                    }

                    ColumnLayout {
                        visible: root.btServiceReason === "" && root.bluetoothDevices.length > 0
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: root.bluetoothDevices
                            Rectangle {
                                id: btRow
                                required property var modelData
                                Layout.fillWidth: true
                                height: 38
                                radius: 9
                                color: Theme.v_fill
                                border.width: 1
                                border.color: Theme.v_stroke

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 8

                                    IslandIcon { name: "bluetooth"; size: 13; tintColor: btRow.modelData.connected ? Theme.primary : Theme.text_hint }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 0
                                        Text {
                                            text: btRow.modelData.name || btRow.modelData.address || "Device"
                                            color: Theme.text
                                            font.family: Theme.font_family
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                        Text {
                                            text: btRow.modelData.connected ? "Connected" : (btRow.modelData.paired ? "Paired · Disconnected" : "Disconnected")
                                            color: Theme.text_secondary
                                            font.family: Theme.font_family
                                            font.pixelSize: 10
                                        }
                                    }

                                    Text {
                                        text: (btRow.modelData.batteryPercent !== null && btRow.modelData.batteryPercent !== undefined)
                                            ? (btRow.modelData.batteryPercent + "%")
                                            : "Battery unknown"
                                        color: Theme.text_secondary
                                        font.family: Theme.mono_family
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
