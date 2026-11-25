pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

Rectangle {
    id: root

    property var settings: ({})
    property var outputs: null
    property string cardId: "notch"
    property string label: "Notch"
    property bool showNote: true
    property var recentColors: []
    property Item anchorRoot: null
    property string highlightRowId: ""

    signal patchSetting(var patchObj)
    signal recentAdded(string hex)

    color: Theme.is_light && Theme.translucent
        ? Qt.rgba(Qt.color(Theme.text).r, Qt.color(Theme.text).g, Qt.color(Theme.text).b, 0.06)
        : Theme.v_fill
    radius: 16
    border.width: 1
    border.color: Theme.v_stroke
    implicitHeight: cardCol.implicitHeight + 24

    SettingsModel { id: modelHelper }

    readonly property bool isNotchCard: cardId === "notch"
    readonly property string panelFallback: (settings && settings.background) ? settings.background : Theme.surface
    readonly property string borderFallback: (settings && settings.accent) ? settings.accent : Theme.accent
    readonly property bool shelfGroupEnabled: modelHelper.groupEnabled("shelf", settings)
    readonly property bool borderGroupEnabled: modelHelper.groupEnabled("notchBorder", settings)
    readonly property var savedMonitors: Array.isArray(settings && settings.notchMonitors) ? settings.notchMonitors : []
    readonly property var knownOutputs: Array.isArray(outputs) ? outputs : []
    readonly property var monitorChoicesList: modelHelper.monitorChoices(savedMonitors, knownOutputs)

    function flagOn(key) {
        if (!settings) return key !== "showNotchOnEveryMonitor";
        if (key === "showNotchOnEveryMonitor") return settings[key] === true;
        return settings[key] !== false;
    }

    function companionMonitorOptions() {
        let opts = [{ value: "", label: "Every notch" }];
        let seen = { "": true };
        for (let i = 0; i < knownOutputs.length; ++i) {
            if (!seen[knownOutputs[i]]) {
                seen[knownOutputs[i]] = true;
                opts.push({ value: knownOutputs[i], label: knownOutputs[i] });
            }
        }
        let cur = (settings && settings.companionMonitor) ? settings.companionMonitor : "";
        if (cur && !seen[cur]) opts.push({ value: cur, label: cur });
        return opts;
    }

    ColumnLayout {
        id: cardCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 12
        spacing: 10

        Text {
            visible: root.isNotchCard
            text: root.label
            color: Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 11
            font.weight: Font.DemiBold
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 0.4
            Layout.fillWidth: true
        }

        Text {
            visible: root.showNote && root.isNotchCard
            text: "Taskbar notch only. The open island keeps its own appearance."
            color: Theme.text_secondary
            font.family: Theme.font_family
            font.pixelSize: 11
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }

        Loader {
            Layout.fillWidth: true
            sourceComponent: root.isNotchCard ? notchCardComp : companionCardComp
        }
    }

    Component {
        id: notchCardComp

        // ── NOTCH CARD ROWS ──────────────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 10

            // showNotchOnEveryMonitor
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text { text: "Show notch on every monitor"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.Normal }
                    Text { text: "Adds notches to existing top panels, without creating panels"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                }
                SettingsSwitch {
                    checked: root.flagOn("showNotchOnEveryMonitor")
                    onToggled: function(v) { root.patchSetting({ showNotchOnEveryMonitor: v }); }
                }
            }

            // notchMonitors checklist
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text { text: "Notch monitors"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.Normal }
                        Text {
                            text: (root.savedMonitors.length ? (root.savedMonitors.length + " selected") : "All monitors") + (root.outputs === null ? " · detecting…" : "")
                            color: Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 11
                        }
                    }
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 10
                    Repeater {
                        model: root.monitorChoicesList
                        Row {
                            id: monRow
                            required property var modelData
                            spacing: 6
                            SettingsSwitch {
                                small: true
                                checked: monRow.modelData.checked
                                onToggled: function(v) {
                                    let next = modelHelper.toggleMonitor(root.savedMonitors, root.knownOutputs, monRow.modelData.name, v);
                                    root.patchSetting({ notchMonitors: next });
                                }
                            }
                            Text {
                                text: monRow.modelData.name + (monRow.modelData.connected ? "" : " (disconnected)")
                                color: monRow.modelData.connected ? Theme.text : Theme.text_hint
                                font.family: Theme.font_family
                                font.pixelSize: 11
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                    }
                }
                Text {
                    visible: root.monitorChoicesList.length === 0
                    text: root.outputs === null ? "Detecting monitors…" : "No monitors reported"
                    color: Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 11
                }
            }

            // waitingPulse
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text { text: "Pulse while waiting"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.Normal }
                    Text { text: "The notch breathes while Hermes waits for you"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                }
                SettingsSwitch {
                    checked: root.flagOn("notchWaitingPulse")
                    onToggled: function(v) { root.patchSetting({ notchWaitingPulse: v }); }
                }
            }

            // hoverPeek
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text { text: "Hover peek"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.Normal }
                    Text { text: "Hovering the notch previews the island"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                }
                SettingsSwitch {
                    checked: root.flagOn("notchHoverPeek")
                    onToggled: function(v) { root.patchSetting({ notchHoverPeek: v }); }
                }
            }

            // copyProgress
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text { text: "File-copy progress"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.Normal }
                    Text { text: "Shows KDE copy and move progress in the notch and on the Downloads page"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                }
                SettingsSwitch {
                    checked: root.flagOn("notchCopyProgress")
                    onToggled: function(v) { root.patchSetting({ notchCopyProgress: v }); }
                }
            }

            // shelfEnabled group
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text { text: "Drop shelf"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.Normal }
                        Text { text: "Drag files onto the notch to park them on the Shelf page (paths only)"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                    }
                    SettingsSwitch {
                        checked: root.flagOn("shelfEnabled")
                        onToggled: function(v) { root.patchSetting({ shelfEnabled: v }); }
                    }
                }
                Item {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    implicitHeight: shelfGroupCol.implicitHeight + 4
                    opacity: root.shelfGroupEnabled ? 1.0 : 0.45
                    enabled: root.shelfGroupEnabled

                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 1
                        color: Theme.v_stroke
                    }

                    ColumnLayout {
                        id: shelfGroupCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.leftMargin: 12
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text { text: "Shelf size"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.Normal }
                                Text { text: "Most files kept on the shelf; the oldest go first"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                            }
                            SettingsStepper {
                                minimumValue: 1
                                maximumValue: 50
                                stepSize: 1
                                value: Number(root.settings.shelfMaxItems !== undefined ? root.settings.shelfMaxItems : 12)
                                controlEnabled: root.shelfGroupEnabled
                                onCommitted: function(val, isFinal) { if (isFinal) root.patchSetting({ shelfMaxItems: val }); }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text { text: "Remove after dragging out"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.Normal }
                                Text { text: "A file dragged from the shelf into another app leaves the shelf"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                            }
                            SettingsSwitch {
                                checked: root.flagOn("shelfRemoveAfterDrag")
                                controlEnabled: root.shelfGroupEnabled
                                onToggled: function(v) { root.patchSetting({ shelfRemoveAfterDrag: v }); }
                            }
                        }
                    }
                }
            }

            // notchColor (panelClockColor)
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Text { text: "Notch colour"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.Normal; Layout.fillWidth: true }
                SettingsColorField {
                    label: "Notch colour"
                    value: root.settings.panelClockColor || ""
                    fallback: root.panelFallback
                    recentColors: root.recentColors
                    anchorRoot: root.anchorRoot
                    onChangeColor: function(hex) { root.patchSetting({ panelClockColor: hex }); }
                    onRecentAdded: function(hex) { root.recentAdded(hex); }
                }
            }

            // notchWidth
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Text { text: "Notch width"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.Normal; Layout.fillWidth: true }
                SettingsRange {
                    Layout.preferredWidth: 160
                    minimumValue: 110
                    maximumValue: 320
                    stepSize: 2
                    value: Number(root.settings.notchWidth !== undefined ? root.settings.notchWidth : 144)
                    unit: "px"
                    onCommitted: function(val, isFinal) { if (isFinal) root.patchSetting({ notchWidth: val }); }
                }
            }

            // notchBorder group
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    Text { text: "Notch border"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.Normal; Layout.fillWidth: true }
                    SettingsSwitch {
                        checked: root.flagOn("notchBorderEnabled")
                        onToggled: function(v) { root.patchSetting({ notchBorderEnabled: v }); }
                    }
                }
                Item {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    implicitHeight: borderGroupCol.implicitHeight + 4
                    opacity: root.borderGroupEnabled ? 1.0 : 0.45
                    enabled: root.borderGroupEnabled

                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 1
                        color: Theme.v_stroke
                    }

                    ColumnLayout {
                        id: borderGroupCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.leftMargin: 12
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            Text { text: "Notch border colour"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.Normal; Layout.fillWidth: true }
                            SettingsColorField {
                                label: "Notch border colour"
                                value: root.settings.notchBorderColor || ""
                                fallback: root.borderFallback
                                disabled: !root.borderGroupEnabled
                                recentColors: root.recentColors
                                anchorRoot: root.anchorRoot
                                onChangeColor: function(hex) { root.patchSetting({ notchBorderColor: hex }); }
                                onRecentAdded: function(hex) { root.recentAdded(hex); }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            Text { text: "Border opacity"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.Normal; Layout.fillWidth: true }
                            SettingsRange {
                                Layout.preferredWidth: 160
                                minimumValue: 0
                                maximumValue: 100
                                stepSize: 1
                                value: Math.round(Number(root.settings.notchBorderOpacity !== undefined ? root.settings.notchBorderOpacity : 0.1) * 100)
                                unit: "%"
                                controlEnabled: root.borderGroupEnabled
                                onCommitted: function(val, isFinal) { if (isFinal) root.patchSetting({ notchBorderOpacity: val / 100 }); }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            Text { text: "Border thickness"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.Normal; Layout.fillWidth: true }
                            SettingsRange {
                                Layout.preferredWidth: 160
                                minimumValue: 0
                                maximumValue: 4
                                stepSize: 0.1
                                value: Number(root.settings.notchBorderWidth !== undefined ? root.settings.notchBorderWidth : 0.8)
                                unit: "px"
                                controlEnabled: root.borderGroupEnabled
                                onCommitted: function(val, isFinal) { if (isFinal) root.patchSetting({ notchBorderWidth: val }); }
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: companionCardComp

        // ── COMPANION CARD ROWS ──────────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text { text: "Companion"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.Normal }
                    Text { text: "A small face in the notch whose eyes follow your pointer"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                }
                SettingsSwitch {
                    checked: root.flagOn("companionEnabled")
                    onToggled: function(v) { root.patchSetting({ companionEnabled: v }); }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                Text { text: "Companion character"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.Normal }
                SettingsCompanionPicker {
                    value: (root.settings && root.settings.companionCharacter) ? root.settings.companionCharacter : "blob"
                    onPickCharacter: function(cid) { root.patchSetting({ companionCharacter: cid }); }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text { text: "Reactive companion"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.Normal }
                    Text { text: "The companion reacts to Hermes working, waiting and finishing"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                }
                SettingsSwitch {
                    checked: root.flagOn("companionReactive")
                    onToggled: function(v) { root.patchSetting({ companionReactive: v }); }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text { text: "Companion monitor"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.Normal }
                    Text { text: "Which notch shows the companion"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                }
                SettingsDropdown {
                    Layout.preferredWidth: 168
                    value: (root.settings && root.settings.companionMonitor) ? root.settings.companionMonitor : ""
                    options: root.companionMonitorOptions()
                    onSelected: function(val) { root.patchSetting({ companionMonitor: val }); }
                }
            }
        }
    }
}
