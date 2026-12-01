pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

// NotchControls.tsx:37–60. Only the selected card body is instantiated.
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

    color: Theme.is_light && Theme.translucent ? Qt.alpha(Theme.text, 0.06) : Theme.v_fill
    radius: 16
    border.width: 0.5
    border.color: Theme.v_stroke
    implicitHeight: body.implicitHeight + 10

    SettingsModel { id: modelHelper }

    readonly property bool isNotchCard: cardId === "notch"
    readonly property var savedMonitors: Array.isArray(settings.notchMonitors) ? settings.notchMonitors : []
    readonly property var knownOutputs: Array.isArray(outputs) ? outputs : []
    readonly property var monitorChoicesList: modelHelper.monitorChoices(savedMonitors, knownOutputs)
    readonly property var companionOptions: {
        const names = new Set(knownOutputs);
        if (settings.companionMonitor) names.add(settings.companionMonitor);
        return [{ value: "", label: "Every notch" }, ...Array.from(names, name => ({ value: name, label: name }))];
    }

    function patchValue(key, val) {
        const change = {};
        change[key] = val;
        patchSetting(change);
    }

    // surface.css:254–257: the 1px divider sits inside the 44px minimum.
    component ControlRow: Item {
        id: row
        required property string rId
        property bool divided: true
        property bool dimmed: false
        property var rowData: modelHelper.settingLocation(rId)?.row
        property string hint: rowData?.hint ?? ""
        default property alias controls: line.data
        readonly property Item geometryLabel: rowLabel
        readonly property var geometryControls: line.children.filter(child => child !== rowLabel)
        width: parent.width
        height: Math.max(44, Math.max(rowLabel.implicitHeight, line.implicitHeight) + (divided ? 1 : 0))

        Rectangle {
            anchors.fill: parent
            radius: 8
            visible: root.highlightRowId === row.rId
            color: Theme.v_fill_hi
            border.color: Theme.accent
        }
        Rectangle {
            visible: row.divided
            width: parent.width
            height: 1
            color: Theme.v_stroke
        }
        RowLayout {
            id: line
            anchors.fill: parent
            anchors.topMargin: row.divided ? 1 : 0
            opacity: row.dimmed ? 0.4 : 1
            enabled: !row.dimmed
            spacing: 12

            Column {
                id: rowLabel
                Layout.fillWidth: true
                Text {
                    width: rowLabel.width
                    text: row.rowData?.label ?? ""
                    color: Theme.text
                    font.family: Theme.font_family
                    font.pixelSize: 13
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 19.5
                    wrapMode: Text.WordWrap
                }
                Text {
                    width: rowLabel.width
                    visible: text !== ""
                    text: row.hint
                    color: Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 11
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 14.3
                    wrapMode: Text.WordWrap
                }
            }
        }
    }

    component Flag: ControlRow {
        id: flag
        required property string key
        SettingsSwitch {
            objectName: "switch-track"
            checked: flag.key === "showNotchOnEveryMonitor" ? root.settings[flag.key] === true : root.settings[flag.key] !== false
            onToggled: v => root.patchValue(flag.key, v)
        }
    }

    // settings-controls.css:9–14: 25px indentation and 4px bottom margin.
    component DependentRows: Item {
        id: group
        default property alias rows: childrenColumn.data
        width: parent.width
        height: childrenColumn.implicitHeight + 4
        Rectangle {
            x: 12
            height: childrenColumn.height
            width: 1
            color: Theme.v_stroke
        }
        Column {
            id: childrenColumn
            x: 25
            width: Math.max(0, group.width - x)
        }
    }

    component RangeSetting: ControlRow {
        id: rangeRow
        required property string key
        required property real fallback
        property real factor: 1
        readonly property var bounds: modelHelper.ranges[key]
        SettingsRange {
            Layout.preferredWidth: 75 + Math.min(220, rangeRow.width * 0.46)
            value: Math.round(Number(root.settings[rangeRow.key] ?? rangeRow.fallback) * rangeRow.factor / stepSize) * stepSize
            minimumValue: rangeRow.bounds[0]
            maximumValue: rangeRow.bounds[1]
            stepSize: rangeRow.bounds[2]
            unit: rangeRow.bounds[3]
            onCommitted: (val, final) => { if (final) root.patchValue(rangeRow.key, val / rangeRow.factor); }
        }
    }

    component ColorSetting: ControlRow {
        id: colorRow
        required property string key
        required property string fallback
        RowLayout {
            objectName: "notch-color-control"
            spacing: 10
            SettingsColorField {
                label: colorRow.rowData?.label ?? ""
                value: root.settings[colorRow.key] || ""
                fallback: colorRow.fallback
                allowClear: false
                swatchWidth: 36
                swatchHeight: 26
                recentColors: root.recentColors
                anchorRoot: root.anchorRoot
                onChangeColor: hex => root.patchValue(colorRow.key, hex)
                onRecentAdded: hex => root.recentAdded(hex)
            }
            SettingsButton {
                text: root.settings[colorRow.key] || "Follow skin"
                fontFamily: Theme.mono_family
                fontPixelSize: 11
                horizontalPadding: 14
                implicitHeight: 23
                inlineLink: true
                variant: "quiet"
                onClicked: root.patchValue(colorRow.key, "")
            }
        }
    }

    Loader {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: 15
        anchors.rightMargin: 15
        anchors.topMargin: 5
        sourceComponent: root.isNotchCard ? notchCard : companionCard
    }

    Component {
        id: notchCard
        Column {
            // The section header already says Notch. SettingsView.tsx supplies
            // no repeated card h3 here; the note has the pane's paragraph margins.
            Item {
                visible: root.showNote
                width: parent.width
                Text {
                    id: note
                    y: 6
                    width: parent.width
                    text: "Taskbar notch only. The open island keeps its own appearance."
                    font.family: Theme.font_family
                    font.pixelSize: 13
                    color: Theme.text_hint
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 19.5
                    wrapMode: Text.WordWrap
                }
                // The reference note occupies 27px total including its margins.
                height: Math.max(27, note.implicitHeight + 7.5)
            }
            Flag { rId: "everyMonitor"; key: "showNotchOnEveryMonitor"; divided: false }
            ControlRow {
                id: monitors
                rId: "notchMonitors"
                hint: (root.savedMonitors.length ? root.savedMonitors.length + " selected" : "All monitors") + (root.outputs === null ? " · detecting…" : "")
                Flow {
                    objectName: "settings-checklist"
                    layoutDirection: Qt.RightToLeft
                    Layout.preferredWidth: Math.min(implicitWidth, monitors.width * 0.6)
                    spacing: 12
                    Repeater {
                        model: root.monitorChoicesList
                        Row {
                            id: choice
                            required property var modelData
                            height: 20
                            spacing: 4
                            SettingsSwitch {
                                small: true
                                anchors.verticalCenter: parent.verticalCenter
                                checked: choice.modelData.checked
                                onToggled: next => root.patchValue("notchMonitors", modelHelper.toggleMonitor(root.savedMonitors, root.knownOutputs, choice.modelData.name, next))
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: choice.modelData.name
                                color: choice.modelData.connected ? Theme.text : Theme.text_secondary
                                font.family: Theme.mono_family
                                font.pixelSize: 13
                                // switch.css:48 uses WebKit's hinted 13px mono text.
                                font.hintingPreference: Font.PreferFullHinting
                            }
                        }
                    }
                    Text {
                        visible: !root.monitorChoicesList.length
                        text: root.outputs === null ? "Detecting monitors…" : "No monitors reported"
                        color: Theme.text_hint
                        font.family: Theme.font_family
                        font.pixelSize: 13
                        height: 19.5
                    }
                }
            }
            Flag { rId: "waitingPulse"; key: "notchWaitingPulse" }
            Flag { rId: "hoverPeek"; key: "notchHoverPeek" }
            Flag { rId: "copyProgress"; key: "notchCopyProgress" }
            Rectangle { width: parent.width; height: 1; color: Theme.v_stroke }
            Flag { rId: "shelfEnabled"; key: "shelfEnabled"; divided: false }
            DependentRows {
                id: shelfRows
                readonly property bool off: !modelHelper.groupEnabled("shelf", root.settings)
                ControlRow {
                    rId: "shelfMaxItems"
                    dimmed: shelfRows.off
                    SettingsStepper {
                        objectName: "number-stepper"
                        minimumValue: 1
                        maximumValue: 50
                        value: root.settings.shelfMaxItems ?? 12
                        onCommitted: (val, final) => { if (final) root.patchValue("shelfMaxItems", val); }
                    }
                }
                Flag { rId: "shelfRemoveAfterDrag"; key: "shelfRemoveAfterDrag"; dimmed: shelfRows.off }
            }
            ColorSetting { rId: "notchColor"; key: "panelClockColor"; fallback: root.settings.background || Theme.surface }
            RangeSetting { rId: "notchWidth"; key: "notchWidth"; fallback: 144 }
            Rectangle { width: parent.width; height: 1; color: Theme.v_stroke }
            Flag { rId: "notchBorder"; key: "notchBorderEnabled"; divided: false }
            DependentRows {
                id: borderRows
                readonly property bool off: !modelHelper.groupEnabled("notchBorder", root.settings)
                ColorSetting { rId: "notchBorderColor"; key: "notchBorderColor"; fallback: root.settings.accent || Theme.accent; dimmed: borderRows.off }
                RangeSetting { rId: "notchBorderOpacity"; key: "notchBorderOpacity"; fallback: 0.1; factor: 100; dimmed: borderRows.off }
                RangeSetting { rId: "notchBorderWidth"; key: "notchBorderWidth"; fallback: 0.8; dimmed: borderRows.off }
            }
        }
    }

    Component {
        id: companionCard
        Column {
            Flag { rId: "companion"; key: "companionEnabled"; divided: false }
            Item {
                readonly property string rId: "companionCharacter"
                readonly property Item geometryLabel: characterLabel
                readonly property list<Item> geometryControls: [picker]
                width: parent.width
                height: 52.5 + picker.implicitHeight
                Rectangle { width: parent.width; height: 1; color: Theme.v_stroke }
                Text {
                    id: characterLabel
                    y: 11
                    width: parent.width
                    height: 19.5
                    text: "Companion character"
                    font.family: Theme.font_family
                    font.pixelSize: 13
                    color: Theme.text
                }
                SettingsCompanionPicker {
                    id: picker
                    objectName: "companion-picker"
                    y: 42.5
                    width: parent.width
                    value: root.settings.companionCharacter || "blob"
                    onPickCharacter: cid => root.patchValue("companionCharacter", cid)
                }
            }
            Flag { rId: "companionReactive"; key: "companionReactive" }
            ControlRow {
                rId: "companionMonitor"
                SettingsDropdown {
                    objectName: "dropdown"
                    Layout.preferredWidth: 220
                    value: root.settings.companionMonitor || ""
                    options: root.companionOptions
                    onSelected: val => root.patchValue("companionMonitor", val)
                }
            }
        }
    }
}
