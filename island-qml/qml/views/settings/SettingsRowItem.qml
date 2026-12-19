pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import ".." as Views

Item {
    id: rowItem
    required property Views.SettingsView page
    required property var ranges
    required property var rowSpec
    property bool rowDisabled: false
    property bool showDivider: false

    readonly property string rId: rowSpec.id
    readonly property bool isHighlighted: rowItem.page.highlightRowId === rId
    readonly property string primaryKey: (rowSpec.keys && rowSpec.keys.length > 0) ? rowSpec.keys[0] : ""
    readonly property bool isFlag: rowItem.page.flagKeys[rId] !== undefined
    readonly property var rangeTuple: primaryKey && ranges[primaryKey] ? ranges[primaryKey] : null
    readonly property bool isStepper: rowItem.page.stepperKeys.indexOf(primaryKey) >= 0

    Layout.fillWidth: true
    opacity: rowDisabled ? 0.45 : 1.0
    enabled: !rowDisabled
    // surface.css:254–255: the divider is included in the 44px minimum.
    // Preserve fractional line boxes instead of summing rounded layout hints.
    implicitHeight: Math.max(44, naturalHeight + (showDivider ? 1 : 0))
    readonly property real naturalHeight: bodyEditorLoader.visible || !mainLine.visible
        ? innerCol.implicitHeight : Math.max(rowLabel.implicitHeight, (inlineControlLoader.item as Item)?.implicitHeight ?? 0)

    Rectangle {
        anchors.fill: parent
        radius: 8
        color: rowItem.isHighlighted ? Theme.v_fill_hi : "transparent"
        border.width: rowItem.isHighlighted ? 1 : 0
        border.color: rowItem.isHighlighted ? Theme.accent : "transparent"

        Rectangle {
            visible: rowItem.showDivider
            width: parent.width
            height: 1
            color: Theme.v_stroke
        }

        ColumnLayout {
            id: innerCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: rowItem.showDivider ? 0.5 : 0
            anchors.leftMargin: rowItem.isHighlighted ? 4 : 0
            anchors.rightMargin: rowItem.isHighlighted ? 4 : 0
            spacing: 6

            // Main row line
            RowLayout {
                id: mainLine
                visible: rowItem.rId !== "scheme" && rowItem.rId !== "terminalCommand"
                Layout.fillWidth: true
                spacing: 12

                Column {
                    id: rowLabel
                    Layout.fillWidth: true
                    spacing: 0 // surface.css:256–257

                    Text {
                        text: rowItem.rowSpec.label
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 13
                        font.weight: Font.Normal
                        // Keep WebKit-like small-font rasterization at fractional
                        // row offsets without rounding the layout or changing ink.
                        renderType: Text.NativeRendering
                        font.hintingPreference: Font.PreferFullHinting
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 19.5
                        width: rowLabel.width
                        wrapMode: Text.WordWrap
                    }

                    Text {
                        visible: Boolean(rowItem.rowSpec.hint) || rowItem.rId === "terminalFontFamily" && rowItem.page.fontError !== ""
                        text: rowItem.rId === "terminalFontFamily" && rowItem.page.fontError !== ""
                            ? rowItem.page.fontError
                            : (rowItem.rowSpec.hint || "")
                        color: (rowItem.rId === "terminalFontFamily" && rowItem.page.fontError !== "") ? Theme.error : Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 11
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 14.3
                        width: rowLabel.width
                        wrapMode: Text.WordWrap
                    }
                }

                // Inline control loaded on demand for this row's widget type
                Loader {
                    id: inlineControlLoader
                    active: rowItem.rId !== "scheme" && rowItem.rId !== "terminalCommand"
                    visible: status === Loader.Ready
                    Layout.minimumWidth: 0
                    Layout.maximumWidth: Math.max(0, innerCol.width - mainLine.spacing)
                    Layout.preferredWidth: {
                        if (rowItem.rangeTuple && !rowItem.isStepper) {
                            const trackWidth = Math.min(220, Math.max(50, innerCol.width * 0.46));
                            return trackWidth + 12 + 63;
                        }
                        if (rowItem.rId === "displayId") return 220;
                        if (rowItem.rId === "openShortcut" || rowItem.rId === "paletteShortcut") return 220;
                        if (rowItem.rId === "terminalFontFamily") return 220;
                        if (rowItem.rId === "notificationSoundId") return 256; // settings-controls.css:63
                        if (rowItem.rId === "clipboardDenyPatterns") return 280;
                        if (rowItem.rId === "weatherLocation") return 320;
                        return -1;
                    }
                    sourceComponent: {
                        if (rowItem.isFlag) return flagEditorComp;
                        if (rowItem.rangeTuple && rowItem.isStepper) return stepperEditorComp;
                        if (rowItem.rangeTuple) return rangeEditorComp;
                        if (rowItem.rId === "hourFormat" || rowItem.rId === "weatherUnit" || rowItem.rId === "uiFont"
                            || rowItem.rId === "terminalCursorStyle") return segmentedEditorComp;
                        if (rowItem.rId === "pageTransition") return pageTransitionDropdownComp;
                        if (rowItem.rId === "displayId") return displayDropdownComp;
                        if (rowItem.rId === "openShortcut" || rowItem.rId === "paletteShortcut") return shortcutEditorComp;
                        if (rowItem.rId === "terminalFontFamily") return fontEditorComp;
                        if (rowItem.rId === "notificationSoundId") return soundEditorComp;
                        if (rowItem.rId === "overrides") return clearOverridesComp;
                        if (rowItem.rId === "arrangeApps") return arrangeAppsComp;
                        if (rowItem.rId === "deniedApps") return deniedAppsBtnComp;
                        if (rowItem.rId === "appRules") return appRulesBtnComp;
                        if (rowItem.rId === "mutedApps" && rowItem.page.mutedRulesList().length === 0) return mutedEmptyComp;
                        if (rowItem.rId === "clipboardDenyPatterns") return clipPatternsBodyComp;
                        if (rowItem.rId === "weatherLocation") return weatherLocationBodyComp;
                        return null;
                    }
                }

                Component {
                    id: flagEditorComp
                    // 1. Boolean flags
                    SettingsSwitch {
                        checked: rowItem.isFlag ? (rowItem.page.settings[rowItem.page.flagKeys[rowItem.rId]] === true) : false
                        controlEnabled: !rowItem.rowDisabled
                        // The Click sounds switch previews the tick when turned on and stays
                        // silent when turned off.
                        clickSound: rowItem.rId !== "clickSounds"
                        onToggled: function(val) {
                            if (rowItem.rId === "clickSounds" && val)
                                Shell.play_click(true);
                            let p = {};
                            p[rowItem.page.flagKeys[rowItem.rId]] = val;
                            rowItem.page.patchSetting(p);
                        }
                    }
                }

                Component {
                    id: stepperEditorComp
                    // 2. Steppers
                    SettingsStepper {
                        minimumValue: rowItem.rangeTuple ? rowItem.rangeTuple[0] : 0
                        maximumValue: rowItem.rangeTuple ? rowItem.rangeTuple[1] : 100
                        stepSize: rowItem.rangeTuple ? rowItem.rangeTuple[2] : 1
                        unit: rowItem.rangeTuple ? rowItem.rangeTuple[3] : ""
                        controlEnabled: !rowItem.rowDisabled
                        value: (rowItem.primaryKey && rowItem.page.settings[rowItem.primaryKey] !== undefined)
                            ? Number(rowItem.page.settings[rowItem.primaryKey])
                            : (rowItem.rangeTuple ? rowItem.rangeTuple[0] : 0)
                        onCommitted: function(val, isFinal) {
                            if (isFinal) {
                                let p = {};
                                p[rowItem.primaryKey] = val;
                                rowItem.page.patchSetting(p);
                            }
                        }
                    }
                }

                Component {
                    id: rangeEditorComp
                    // 3. Ranges
                    SettingsRange {
                        minimumValue: rowItem.rangeTuple ? rowItem.rangeTuple[0] : 0
                        maximumValue: rowItem.rangeTuple ? rowItem.rangeTuple[1] : 100
                        stepSize: rowItem.rangeTuple ? rowItem.rangeTuple[2] : 1
                        unit: rowItem.rangeTuple ? rowItem.rangeTuple[3] : ""
                        live: rowItem.primaryKey !== "offsetX" && rowItem.primaryKey !== "offsetY"
                        controlEnabled: !rowItem.rowDisabled
                        value: (rowItem.primaryKey && rowItem.page.settings[rowItem.primaryKey] !== undefined)
                            ? Number(rowItem.page.settings[rowItem.primaryKey])
                            : (rowItem.rangeTuple ? rowItem.rangeTuple[0] : 0)
                        onDrafted: function(v) {
                            if (rowItem.primaryKey === "offsetX" || rowItem.primaryKey === "offsetY") {
                                if (v === null) {
                                    rowItem.page.offsetPreviewChanged(null, null);
                                } else {
                                    let cx = Number(rowItem.page.settings.offsetX || 0);
                                    let cy = Number(rowItem.page.settings.offsetY || 0);
                                    rowItem.page.offsetPreviewChanged(
                                        { x: rowItem.primaryKey === "offsetX" ? v : cx, y: rowItem.primaryKey === "offsetY" ? v : cy },
                                        { x: cx, y: cy }
                                    );
                                }
                            }
                        }
                        onCommitted: function(val, isFinal) {
                            if (isFinal) {
                                let p = {};
                                p[rowItem.primaryKey] = val;
                                rowItem.page.patchSetting(p);
                            }
                        }
                    }
                }

                Component {
                    id: segmentedEditorComp
                    // 4. Segmented controls
                    SettingsSegmented {
                        cssButtonMetrics: true
                        value: String((rowItem.primaryKey && rowItem.page.settings[rowItem.primaryKey]) || "")
                        options: {
                            if (rowItem.rId === "hourFormat") return [{ value: "h12", label: "12 hour" }, { value: "h24", label: "24 hour" }];
                            if (rowItem.rId === "weatherUnit") return [{ value: "fahrenheit", label: "Fahrenheit" }, { value: "celsius", label: "Celsius" }];
                            if (rowItem.rId === "uiFont") return [{ value: "system", label: "System" }, { value: "openrunde", label: "OpenRunde" }];
                            if (rowItem.rId === "terminalCursorStyle") return [{ value: "block", label: "Block" }, { value: "bar", label: "Bar" }, { value: "underline", label: "Underline" }];
                            return [];
                        }
                        onSelected: function(v) {
                            let p = {};
                            p[rowItem.primaryKey] = v;
                            rowItem.page.patchSetting(p);
                        }
                    }
                }

                Component {
                    id: pageTransitionDropdownComp
                    SettingsDropdown {
                        value: rowItem.page.settings.pageTransition || "iris"
                        keyboardNavigation: true
                        options: ["Iris", "Push", "Slide", "Fade", "Zoom", "Wipe",
                            "Bands", "Stack", "Flow", "Chop", "Subtle", "None"]
                            .map(label => ({ value: label.toLowerCase(), label: label }))
                        onSelected: function(value) {
                            rowItem.page.patchSetting({ pageTransition: value });
                        }
                    }
                }

                Component {
                    id: displayDropdownComp
                    // 5. Display choice dropdown
                    SettingsDropdown {
                        value: (rowItem.page.settings && rowItem.page.settings.displayId) ? rowItem.page.settings.displayId : ""
                        options: rowItem.page.displayChoices()
                        onSelected: function(val) {
                            rowItem.page.patchSetting({ displayId: val === "" ? null : val });
                        }
                    }
                }

                Component {
                    id: shortcutEditorComp
                    // 6. Shortcut recorders
                    SettingsShortcutRecorder {
                        label: rowItem.rowSpec.label
                        value: (rowItem.rId === "openShortcut" ? rowItem.page.settings.openShortcut : rowItem.page.settings.paletteShortcut) || ""
                        anchorRoot: rowItem.page.anchorRoot
                        onSaveShortcut: function(sc) {
                            let p = {};
                            p[rowItem.rId] = sc;
                            rowItem.page.patchSetting(p);
                        }
                    }
                }

                Component {
                    id: fontEditorComp
                    // 7. Terminal font picker
                    SettingsFontPicker {
                        label: rowItem.rowSpec.label
                        value: rowItem.page.settings.terminalFontFamily || ""
                        fonts: rowItem.page.fonts
                        errorText: rowItem.page.fontError
                        anchorRoot: rowItem.page.anchorRoot
                        onChangeFont: function(fam) {
                            rowItem.page.fontError = "";
                            rowItem.page.patchSetting({ terminalFontFamily: fam }, function(ok, msg) {
                                if (!ok) rowItem.page.fontError = typeof msg === "string" ? msg : "Invalid font family";
                            });
                        }
                    }
                }

                Component {
                    id: soundEditorComp
                    // 8. Sound picker
                    SettingsSoundPicker {
                        label: rowItem.rowSpec.label
                        value: rowItem.page.settings.notificationSoundId || ""
                        emptyLabel: "Each app's own (default)"
                        anchorRoot: rowItem.page.anchorRoot
                        onChangeSound: function(sid) { rowItem.page.patchSetting({ notificationSoundId: sid }); }
                    }
                }

                Component {
                    id: clearOverridesComp
                    // 9. Action links
                    SettingsButton {
                        text: "Clear overrides"
                        horizontalPadding: 10.5
                        inlineLink: true
                        variant: "quiet"
                        onClicked: rowItem.page.patchSetting({ accent: "", background: "", borderColor: "", panelClockColor: "" })
                    }
                }

                Component {
                    id: arrangeAppsComp
                    SettingsButton {
                        text: "Open Apps"
                        horizontalPadding: 11
                        inlineLink: true
                        variant: "quiet"
                        onClicked: Shell.select_view("launcher")
                    }
                }

                Component {
                    id: deniedAppsBtnComp
                    SettingsButton {
                        text: rowItem.page.deniedOpen ? "Close" : "Edit"
                        inlineLink: true
                        variant: "quiet"
                        onClicked: {
                            if (!rowItem.page.deniedOpen) {
                                rowItem.page.deniedDraft = Array.isArray(rowItem.page.settings.notificationDeniedApps)
                                    ? rowItem.page.settings.notificationDeniedApps.join("\n")
                                    : "";
                            }
                            rowItem.page.deniedOpen = !rowItem.page.deniedOpen;
                        }
                    }
                }

                Component {
                    id: appRulesBtnComp
                    SettingsButton {
                        text: rowItem.page.rulesOpen ? "Close" : "Edit"
                        inlineLink: true
                        variant: "quiet"
                        onClicked: rowItem.page.rulesOpen = !rowItem.page.rulesOpen
                    }
                }

                Component {
                    id: mutedEmptyComp
                    // Muted apps count / inline status
                    Text {
                        text: "No muted apps"
                        color: Theme.text_hint
                        font.family: Theme.font_family
                        font.pixelSize: 11
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 16.5
                    }
                }
            }

            // Multi-line or rich inline editors attached under the row line (loaded only for matching row):
            Loader {
                id: bodyEditorLoader
                Layout.fillWidth: true
                // A null source unloads the editor. Binding active to the source
                // re-enters the Loader when an editor opens or closes.
                visible: status === Loader.Ready
                sourceComponent: {
                    if (rowItem.rId === "scheme") return schemePickerBodyComp;
                    if (rowItem.rId === "terminalCommand") return terminalCommandBodyComp;
                    if (rowItem.rId === "deniedApps" && rowItem.page.deniedOpen) return deniedAppsBodyComp;
                    if (rowItem.rId === "mutedApps" && rowItem.page.mutedRulesList().length > 0) return mutedAppsBodyComp;
                    if (rowItem.rId === "appRules" && rowItem.page.rulesOpen) return appRulesBodyComp;
                    if (rowItem.rId === "calendarConnection") return calendarConnectionBodyComp;
                    return null;
                }
            }

            Component {
                id: schemePickerBodyComp
                // 10. Colour scheme picker
                Views.SchemePicker {
                    value: rowItem.page.appearance
                    settings: rowItem.page.settings
                    recentColors: rowItem.page.recentColors
                    anchorRoot: rowItem.page.anchorRoot
                    onPickScheme: function(id) { rowItem.page.appearance = id; }
                    onPatchSetting: function(p) { rowItem.page.patchSetting(p); }
                    onRecentAdded: function(h) { rowItem.page.addRecentColor(h); }
                }
            }

            Component {
                id: terminalCommandBodyComp
                // TerminalCommandSettings.tsx:28–50, polish.css:100–107.
                Column {
                    id: commandForm
                    spacing: 10

                    Text {
                        text: "Hermes launch command"
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 13
                        font.weight: Font.Normal
                        height: 19.5
                    }

                    Rectangle {
                        width: commandForm.width
                        height: 40.1875
                        radius: 10
                        color: rowItem.page.inputFill
                        border.width: 1
                        border.color: termCmdInput.activeFocus ? Theme.accent : Theme.v_stroke_hi

                        TextInput {
                            id: termCmdInput
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            verticalAlignment: TextInput.AlignVCenter
                            maximumLength: 4096
                            text: rowItem.page.termCmdDraft
                            color: Theme.text
                            font.family: Theme.mono_family
                            font.pixelSize: 12
                            onTextEdited: {
                                rowItem.page.termCmdDraft = text;
                                rowItem.page.termCmdError = "";
                                rowItem.page.termCmdNotice = "";
                            }

                            Text {
                                visible: termCmdInput.text === ""
                                text: "Built-in Hermes TUI launcher"
                                color: Theme.text_hint
                                font: termCmdInput.font
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                    }

                    Flow {
                        width: commandForm.width
                        spacing: 8
                        Repeater {
                            model: ["hermes", "hermes --tui", "hermes --cli", "hermes-local"]
                            SettingsButton {
                                required property string modelData
                                text: modelData
                                fontFamily: Theme.mono_family // polish.css:107
                                height: 25.6 // controls.css:6–8 (13px × 1.2 + 2 × 5px)
                                variant: "secondary"
                                onClicked: {
                                    rowItem.page.termCmdDraft = modelData;
                                    rowItem.page.termCmdError = "";
                                    rowItem.page.termCmdNotice = "";
                                }
                            }
                        }
                    }

                    Repeater {
                        model: [
                            "Leave blank for the built-in launcher. Plain hermes follows your Hermes interface setting; --tui and --cli override it. Flags are lowercase.",
                            "Runs an executable and quoted arguments, not a shell. Shell aliases, pipes and variable expansion are not supported. Use a full executable path if it is not found.",
                            "Saving does not end the current chat. The command is used after Hermes exits and you restart the terminal, or after the island restarts. A custom wrapper may omit your usual voice or startup customizations."
                        ]
                        Text {
                            required property string modelData
                            text: modelData
                            width: commandForm.width
                            color: Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 11
                            lineHeightMode: Text.FixedHeight
                            lineHeight: 16.5
                            wrapMode: Text.Wrap
                        }
                    }

                    Flow {
                        width: commandForm.width
                        spacing: 8
                        SettingsButton {
                            text: "Save command"
                            height: 25.6 // controls.css:6–8
                            variant: "primary"
                            controlEnabled: !(rowItem.page.termCmdDraft === (rowItem.page.settings.terminalCommand || ""))
                            onClicked: {
                                rowItem.page.termCmdError = "";
                                rowItem.page.termCmdNotice = "";
                                rowItem.page.patchSetting({ terminalCommand: rowItem.page.termCmdDraft }, function(ok, msg) {
                                    if (ok) rowItem.page.termCmdNotice = "Saved. Applies to the next terminal session.";
                                    else rowItem.page.termCmdError = typeof msg === "string" ? msg : "Failed to save command";
                                });
                            }
                        }
                        SettingsButton {
                            text: "Reset to built-in"
                            height: 25.6
                            variant: "quiet"
                            controlEnabled: !((rowItem.page.settings.terminalCommand || "") === "" && rowItem.page.termCmdDraft === "")
                            onClicked: {
                                rowItem.page.termCmdDraft = "";
                                rowItem.page.patchSetting({ terminalCommand: "" }, function(ok, _m) {
                                    if (ok) rowItem.page.termCmdNotice = "Reset to built-in launcher.";
                                });
                            }
                        }
                        Text {
                            visible: rowItem.page.termCmdNotice !== ""
                            text: rowItem.page.termCmdNotice
                            color: Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 11
                        }
                    }

                    Text {
                        visible: rowItem.page.termCmdError !== ""
                        text: rowItem.page.termCmdError
                        color: Theme.error
                        font.family: Theme.font_family
                        font.pixelSize: 11
                    }
                }
            }

            Component {
                id: deniedAppsBodyComp
                // 12. Denied notification apps inline editor
                ColumnLayout {
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 82
                        radius: 8
                        color: rowItem.page.inputFill
                        border.width: 1
                        border.color: deniedArea.activeFocus ? Theme.accent : Theme.v_stroke_hi

                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 6
                            contentWidth: width
                            contentHeight: deniedArea.contentHeight
                            clip: true

                            TextEdit {
                                id: deniedArea
                                width: parent.width
                                height: Math.max(70, contentHeight)
                                text: rowItem.page.deniedDraft
                                color: Theme.text
                                font.family: Theme.mono_family
                                font.pixelSize: 11
                                onTextChanged: rowItem.page.deniedDraft = text
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "Exact names, one per line"; color: Theme.text_hint; font.family: Theme.font_family; font.pixelSize: 11; Layout.fillWidth: true }
                        SettingsButton {
                            text: "Save"
                            variant: "primary"
                            onClicked: {
                                let list = rowItem.page.deniedDraft === "" ? [] : rowItem.page.deniedDraft.split("\n").filter(function(l) { return l !== ""; });
                                rowItem.page.patchSetting({ notificationDeniedApps: list });
                                rowItem.page.deniedOpen = false;
                            }
                        }
                    }
                }
            }

            Component {
                id: mutedAppsBodyComp
                // 13. Muted apps quick-unmute list
                Flow {
                    spacing: 6

                    Repeater {
                        model: rowItem.page.mutedRulesList()
                        Rectangle {
                            id: mutedPill
                            required property var modelData
                            height: 26
                            width: mutedRow.implicitWidth + 14
                            radius: 13
                            color: Theme.v_fill
                            border.width: 1
                            border.color: Theme.v_stroke

                            Row {
                                id: mutedRow
                                anchors.centerIn: parent
                                spacing: 6
                                Text {
                                    text: mutedPill.modelData.app
                                    color: Theme.text
                                    font.family: Theme.font_family
                                    font.pixelSize: 11
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                SettingsButton {
                                    text: "Unmute"
                                    variant: "quiet"
                                    onClicked: rowItem.page.unmuteApp(mutedPill.modelData.app)
                                }
                            }
                        }
                    }
                }
            }

            Component {
                id: appRulesBodyComp
                // 14. Per-app notification rules editor
                SettingsAppRulesEditor {
                    rules: Array.isArray(rowItem.page.settings.notificationAppRules) ? rowItem.page.settings.notificationAppRules : []
                    seenApps: rowItem.page.seenAppNames()
                    globalSound: rowItem.page.settings.notificationSoundId || ""
                    anchorRoot: rowItem.page.anchorRoot
                    onSaveRules: function(nextRules) { rowItem.page.patchSetting({ notificationAppRules: nextRules }); }
                }
            }

            Component {
                id: clipPatternsBodyComp
                // WidgetControls.tsx:14–20; surface.css:226–229.
                ColumnLayout {
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 57 // three textarea rows plus the snapped border
                        radius: 10
                        color: Theme.v_fill
                        border.width: 1
                        border.color: clipEdit.activeFocus ? Theme.accent : Theme.v_stroke_hi

                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 6
                            contentWidth: width
                            contentHeight: clipEdit.contentHeight
                            clip: true

                            TextEdit {
                                id: clipEdit
                                width: parent.width
                                height: Math.max(54, contentHeight)
                                text: rowItem.page.clipPatternsDraft
                                color: Theme.text
                                font.family: Theme.mono_family
                                font.pixelSize: 11
                                onTextChanged: {
                                    rowItem.page.clipPatternsDraft = text;
                                    rowItem.page.clipPatternsError = "";
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            visible: rowItem.page.clipPatternsError !== ""
                            text: rowItem.page.clipPatternsError
                            color: Theme.error
                            font.family: Theme.font_family
                            font.pixelSize: 11
                            Layout.fillWidth: true
                        }
                        Item { visible: rowItem.page.clipPatternsError === ""; Layout.fillWidth: true }
                        SettingsButton {
                            text: "Save patterns"
                            variant: "quiet"
                            implicitHeight: 25.6 // controls.css:5–10
                            controlEnabled: rowItem.page.clipPatternsDraft !== (rowItem.page.settings.clipboardDenyPatterns || []).join("\n")
                            onClicked: {
                                let list = rowItem.page.clipPatternsDraft === "" ? [] : rowItem.page.clipPatternsDraft.split("\n");
                                rowItem.page.patchSetting({ clipboardDenyPatterns: list }, function(ok, msg) {
                                    if (!ok) rowItem.page.clipPatternsError = typeof msg === "string" ? msg : "Invalid pattern";
                                });
                            }
                        }
                    }
                }
            }

            Component {
                id: weatherLocationBodyComp
                // 16. Weather location picker
                SettingsWeatherLocation {
                    value: rowItem.page.settings.weatherLocation || null
                    onSavePlace: function(place) { rowItem.page.patchSetting({ weatherLocation: place }); }
                }
            }

            Component {
                id: calendarConnectionBodyComp
                // 17. Optional Calendar subscription connect/disconnect
                SettingsCalendarConnect {
                    setupSkipped: rowItem.page.settings.calendarSetupSkipped === true
                    onSubscriptionUpdated: function(connected) {
                        if (connected && rowItem.page.settings.calendarSetupSkipped === true) {
                            rowItem.page.patchSetting({ calendarSetupSkipped: false });
                        }
                    }
                }
            }
        }
    }
}
