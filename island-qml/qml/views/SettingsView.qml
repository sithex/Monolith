pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import com.monolith.island 1.0
import "./settings"
import "../ThemeCache.js" as ThemeCache

Item {
    id: root

    property bool active: true
    property string currentTab: "general"
    property var recentColors: []
    property Item anchorRoot: root
    property var persistedState: null

    signal offsetPreviewChanged(var previewObj, var currentObj)

    SettingsIpc { id: ipc }
    SettingsModel { id: modelHelper }

    readonly property color cardFill: Theme.is_light && Theme.translucent
        ? Qt.rgba(Qt.color(Theme.text).r, Qt.color(Theme.text).g, Qt.color(Theme.text).b, 0.06)
        : Theme.v_fill
    readonly property color inputFill: Qt.rgba(Qt.color(Theme.background).r, Qt.color(Theme.background).g, Qt.color(Theme.background).b, 0.55)

    property var settings: ({})
    property string appearance: Theme.scheme_id
    property string query: ""
    property string errorText: ""
    property var outputs: null
    property var fonts: null
    property string fontError: ""
    property var notificationsList: []
    property string highlightRowId: ""
    property string pendingScrollRow: ""
    property int scrollAttempts: 0
    property real lastScrollContentH: -1
    property real lastScrollTargetH: -1
    property bool rulesOpen: false
    property bool deniedOpen: false
    property string deniedDraft: ""
    property bool importOpen: false
    property string importDraft: ""
    property string backupStatus: ""
    property string backupError: ""
    property string termCmdDraft: ""
    property string termCmdNotice: ""
    property string termCmdError: ""
    property string clipPatternsDraft: ""
    property string clipPatternsError: ""

    // Two-tap section reset guard state (600ms arm delay, 4000ms auto-expire)
    property bool resetArmed: false
    property bool resetReady: false
    property bool resetBusy: false

    readonly property var flagKeys: ({
        swipeNavigation: "swipeNavigation", stealth: "stealth", clickSounds: "clickSounds",
        autostart: "autostart", showInTaskbar: "showInTaskbar", showDate: "showDate",
        notificationsEnabled: "notificationsEnabled", dnd: "dnd",
        systemNotificationMirror: "systemNotificationMirror", silenceKdePopups: "silenceKdePopups",
        notificationSound: "notificationSound", approvalsInNotch: "approvalsInNotch",
        redactBodies: "redactBodies", gameModeAuto: "gameModeAuto", gameMode: "gameMode",
        gameModeDnd: "gameModeDnd", gameModeFreezeCompanion: "gameModeFreezeCompanion",
        gameModePausePollers: "gameModePausePollers", hermesThemeSync: "hermesThemeSync",
        translucent: "translucent", borderEnabled: "borderEnabled", reduceMotion: "reduceMotion",
        hardwareMonitor: "hardwareMonitor", clipboardHistory: "clipboardHistory",
        clipboardPersist: "clipboardPersist", weatherEnabled: "weatherEnabled",
        batteryAlerts: "batteryAlerts", lyricsEnabled: "lyricsEnabled",
        equalizerEnabled: "equalizerEnabled", terminalCursorBlink: "terminalCursorBlink"
    })

    readonly property var stepperKeys: ["terminalScrollback", "clipboardHistorySize", "equalizerBands"]

    function selectTab(tabId) {
        currentTab = tabId;
        query = "";
        pendingScrollRow = "";
        scrollSettleTimer.stop();
        disarmReset();
        loadAuxForTab(tabId);
        contentScroll.contentY = 0;
    }

    function findSettingItem(rootItem, rowId, cardId) {
        if (!rootItem) return null;
        const stack = [rootItem];
        let cardFallback = null;
        while (stack.length) {
            const it = stack.pop();
            if (!it) continue;
            if (it.rId === rowId) return it;
            if (it.modelData && it.modelData.id === cardId && it.item) {
                if (cardId === "layoutEditor") {
                    const kids = [];
                    const rawKids = it.item.children || [];
                    for (let k = 0; k < rawKids.length; ++k) {
                        if (rawKids[k] && rawKids[k].visible && rawKids[k].implicitHeight > 0)
                            kids.push(rawKids[k]);
                    }
                    if (rowId === "islandSize" && kids.length > 1) return kids[1];
                    if (kids.length > 0) return kids[0];
                }
                cardFallback = it.item;
            }
            const ch = it.children || [];
            for (let i = ch.length - 1; i >= 0; --i)
                stack.push(ch[i]);
        }
        return cardFallback;
    }

    function applyPendingScroll() {
        if (!pendingScrollRow) {
            scrollSettleTimer.stop();
            return;
        }
        const loc = modelHelper.settingLocation(pendingScrollRow);
        if (!loc || currentTab !== loc.card.tab) {
            pendingScrollRow = "";
            scrollSettleTimer.stop();
            return;
        }
        const target = findSettingItem(activeCardsHost, pendingScrollRow, loc.card.id);
        if (target && contentScroll.height > 0 && contentScroll.contentHeight > 0 && target.height > 0) {
            const pos = target.mapToItem(contentCol, 0, 0);
            const maxY = Math.max(0, contentScroll.contentHeight - contentScroll.height);
            const desired = Math.max(0, Math.min(maxY, pos.y - Math.max(0, (contentScroll.height - target.height) / 2)));
            contentScroll.contentY = desired;
            const layoutWaiting = loc.card.id === "layoutEditor" && (!target.parent || !target.parent.geometry || target.height < 280);
            if (!layoutWaiting
                    && Math.abs(contentScroll.contentHeight - lastScrollContentH) < 0.5
                    && Math.abs(target.height - lastScrollTargetH) < 0.5
                    && scrollAttempts >= 8) {
                pendingScrollRow = "";
                scrollSettleTimer.stop();
                return;
            }
            lastScrollContentH = contentScroll.contentHeight;
            lastScrollTargetH = target.height;
        }
        scrollAttempts += 1;
        if (scrollAttempts >= 24) {
            pendingScrollRow = "";
            scrollSettleTimer.stop();
        }
    }

    function scrollToSetting(rowId, highlight) {
        let loc = modelHelper.settingLocation(rowId);
        if (!loc) return;
        currentTab = loc.card.tab;
        query = "";
        disarmReset();
        loadAuxForTab(loc.card.tab);
        if (highlight) {
            highlightRowId = rowId;
            highlightClearTimer.restart();
        } else {
            highlightRowId = "";
            highlightClearTimer.stop();
        }
        pendingScrollRow = rowId;
        scrollAttempts = 0;
        lastScrollContentH = -1;
        lastScrollTargetH = -1;
        Qt.callLater(applyPendingScroll);
        scrollSettleTimer.restart();
    }

    function jumpToSetting(rowId) {
        scrollToSetting(rowId, String(Backend.test_mode || "") !== "p8-render");
    }

    function disarmReset() {
        resetArmed = false;
        resetReady = false;
        resetArmTimer.stop();
        resetExpireTimer.stop();
    }

    function armReset() {
        resetArmed = true;
        resetReady = false;
        resetArmTimer.restart();
        resetExpireTimer.restart();
    }

    function confirmSectionReset() {
        if (!resetArmed || !resetReady || resetBusy) return;
        resetBusy = true;
        disarmReset();
        ipc.invoke("settings_defaults", {}, function(ok, defaults) {
            if (!ok || !defaults) {
                root.resetBusy = false;
                root.errorText = typeof defaults === "string" ? defaults : "Failed to load defaults";
                return;
            }
            let patchObj = modelHelper.sectionResetPatch(root.currentTab, defaults);
            ipc.invoke("settings_patch", { patch: patchObj }, function(ok2, saved) {
                root.resetBusy = false;
                if (!ok2) {
                    root.errorText = typeof saved === "string" ? saved : "Failed to reset settings";
                    return;
                }
                if (saved) root.syncLocalFromSettings(saved);
                if (modelHelper.sectionResetsAppearance(root.currentTab) && root.appearance !== "skin") {
                    Theme.select_scheme("skin");
                    ipc.invoke("appearance_set", { appearance: "skin" }, function(_a, _b) {});
                }
            });
        });
    }

    function syncLocalFromSettings(next) {
        let prevTerm = settings && settings.terminalCommand ? settings.terminalCommand : "";
        let prevClip = settings && Array.isArray(settings.clipboardDenyPatterns) ? settings.clipboardDenyPatterns.join("\n") : "";
        settings = next || {};
        let nextTerm = settings.terminalCommand || "";
        if (termCmdDraft === prevTerm || termCmdDraft === "") termCmdDraft = nextTerm;
        let nextClip = Array.isArray(settings.clipboardDenyPatterns) ? settings.clipboardDenyPatterns.join("\n") : "";
        if (clipPatternsDraft === prevClip || clipPatternsDraft === "") clipPatternsDraft = nextClip;
    }

    function patchSetting(patchObj, onDone) {
        errorText = "";
        ipc.invoke("settings_patch", { patch: patchObj }, function(ok, data) {
            if (!ok) {
                root.errorText = typeof data === "string" ? data : "Failed to save setting";
                if (onDone) onDone(false, data);
                return;
            }
            if (data) root.syncLocalFromSettings(data);
            if (onDone) onDone(true, data);
        });
    }

    function loadAuxForTab(tabId) {
        if ((tabId === "notch" || tabId === "companion" || tabId === "advanced") && outputs === null) {
            ipc.invoke("display_outputs", {}, function(ok, data) {
                root.outputs = (ok && Array.isArray(data)) ? data : [];
            });
        }
        if (tabId === "terminal" && fonts === null) {
            ipc.invoke("font_families", {}, function(ok, data) {
                root.fonts = (ok && Array.isArray(data)) ? data : [];
            });
        }
        if (tabId === "notifications") {
            ipc.invoke("notifications_list", {}, function(ok, data) {
                if (ok && Array.isArray(data)) root.notificationsList = data;
            });
        }
    }

    function refreshAll() {
        ipc.invoke("settings_get", {}, function(ok, data) {
            if (ok && data) root.syncLocalFromSettings(data);
        });
        ipc.invoke("visual_get", {}, function(ok, data) {
            if (ok && data && data.appearance) root.appearance = data.appearance;
        });
        loadAuxForTab(currentTab);
    }

    function seenAppNames() {
        let out = [];
        let list = Array.isArray(notificationsList) ? notificationsList : [];
        for (let i = 0; i < list.length; ++i) {
            if (list[i] && list[i].appName) out.push(list[i].appName);
        }
        let denied = settings && Array.isArray(settings.notificationDeniedApps) ? settings.notificationDeniedApps : [];
        for (let j = 0; j < denied.length; ++j) out.push(denied[j]);
        return out;
    }

    function mutedRulesList() {
        let rules = settings && Array.isArray(settings.notificationAppRules) ? settings.notificationAppRules : [];
        let out = [];
        for (let i = 0; i < rules.length; ++i) {
            if (rules[i] && !rules[i].popup && !rules[i].sound) out.push(rules[i]);
        }
        return out;
    }

    function unmuteApp(appName) {
        let rules = settings && Array.isArray(settings.notificationAppRules) ? settings.notificationAppRules : [];
        let next = [];
        for (let i = 0; i < rules.length; ++i) {
            let r = rules[i];
            if (r.app === appName) {
                if (r.urgency !== "app" || (r.soundId && r.soundId !== "")) {
                    next.push({ app: r.app, popup: true, sound: true, soundId: r.soundId || "", urgency: r.urgency || "app" });
                }
            } else {
                next.push(r);
            }
        }
        patchSetting({ notificationAppRules: next });
    }

    function displayChoices() {
        let opts = [{ value: "", label: "Default display" }];
        let seen = { "": true };
        let outs = Array.isArray(outputs) ? outputs : [];
        for (let i = 0; i < outs.length; ++i) {
            if (!seen[outs[i]]) {
                seen[outs[i]] = true;
                opts.push({ value: outs[i], label: outs[i] });
            }
        }
        let saved = settings && settings.displayId ? settings.displayId : "";
        if (saved && !seen[saved]) opts.push({ value: saved, label: saved });
        return opts;
    }

    function addRecentColor(hex) {
        let n = String(hex || "").toUpperCase();
        if (!/^#[0-9A-F]{6}$/.test(n)) return;
        let next = [n];
        for (let i = 0; i < recentColors.length; ++i) {
            if (recentColors[i] !== n && next.length < 6) next.push(recentColors[i]);
        }
        recentColors = next;
    }

    Connections {
        target: Backend
        function onEvent(name, payloadJson) {
            if (name === "settings-changed") {
                try {
                    root.syncLocalFromSettings(JSON.parse(payloadJson));
                } catch (e) {}
            } else if (name === "visual-changed") {
                try {
                    let vis = JSON.parse(payloadJson);
                    if (vis && vis.appearance) root.appearance = vis.appearance;
                } catch (e2) {}
            }
        }
    }

    Timer {
        id: resetArmTimer
        interval: 600
        repeat: false
        onTriggered: root.resetReady = true
    }

    Timer {
        id: resetExpireTimer
        interval: 4000
        repeat: false
        onTriggered: {
            root.resetArmed = false;
            root.resetReady = false;
        }
    }

    Timer {
        id: highlightClearTimer
        interval: 1200
        repeat: false
        onTriggered: root.highlightRowId = ""
    }

    Timer {
        id: scrollSettleTimer
        interval: 25
        repeat: true
        onTriggered: root.applyPendingScroll()
    }

    Component.onCompleted: {
        if (persistedState) {
            if (persistedState.currentTab) currentTab = persistedState.currentTab;
            if (persistedState.query !== undefined) query = persistedState.query;
            if (Array.isArray(persistedState.recentColors) && persistedState.recentColors.length > 0)
                recentColors = persistedState.recentColors;
            if (persistedState.contentY > 0)
                Qt.callLater(() => { contentScroll.contentY = persistedState.contentY; });
        }
        if (active && ipc.bootstrapAllowed) refreshAll();
    }
    Component.onDestruction: {
        if (persistedState) {
            persistedState.currentTab = currentTab;
            persistedState.query = query;
            persistedState.recentColors = recentColors;
            persistedState.contentY = contentScroll.contentY;
        }
    }
    onActiveChanged: if (active && ipc.bootstrapAllowed) refreshAll()

    // Helper component to render a single Settings row
    component SettingsRowItem: Item {
        id: rowItem
        required property var rowSpec
        property bool rowDisabled: false
        property bool showDivider: false

        readonly property string rId: rowSpec.id
        readonly property bool isHighlighted: root.highlightRowId === rId
        readonly property string primaryKey: (rowSpec.keys && rowSpec.keys.length > 0) ? rowSpec.keys[0] : ""
        readonly property bool isFlag: root.flagKeys[rId] !== undefined
        readonly property var rangeTuple: primaryKey && modelHelper.ranges[primaryKey] ? modelHelper.ranges[primaryKey] : null
        readonly property bool isStepper: root.stepperKeys.indexOf(primaryKey) >= 0

        Layout.fillWidth: true
        opacity: rowDisabled ? 0.45 : 1.0
        enabled: !rowDisabled
        // surface.css:254–255: the divider is included in the 44px minimum.
        // Preserve fractional line boxes instead of summing rounded layout hints.
        implicitHeight: Math.max(44, naturalHeight + (showDivider ? 1 : 0))
        readonly property real naturalHeight: bodyEditorLoader.visible || !mainLine.visible
            ? innerCol.implicitHeight : Math.max(rowLabel.implicitHeight, inlineControlLoader.item?.implicitHeight ?? 0)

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
                            visible: Boolean(rowItem.rowSpec.hint) || rowItem.rId === "terminalFontFamily" && root.fontError !== ""
                            text: rowItem.rId === "terminalFontFamily" && root.fontError !== ""
                                ? root.fontError
                                : (rowItem.rowSpec.hint || "")
                            color: (rowItem.rId === "terminalFontFamily" && root.fontError !== "") ? Theme.error : Theme.text_secondary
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
                        active: rowItem.rId !== "scheme" && rowItem.rId !== "terminalCommand" && sourceComponent !== null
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
                            if (rowItem.rId === "hourFormat" || rowItem.rId === "weatherUnit" || rowItem.rId === "uiFont" || rowItem.rId === "terminalCursorStyle" || rowItem.rId === "displayBackend") return segmentedEditorComp;
                            if (rowItem.rId === "displayId") return displayDropdownComp;
                            if (rowItem.rId === "openShortcut" || rowItem.rId === "paletteShortcut") return shortcutEditorComp;
                            if (rowItem.rId === "terminalFontFamily") return fontEditorComp;
                            if (rowItem.rId === "notificationSoundId") return soundEditorComp;
                            if (rowItem.rId === "overrides") return clearOverridesComp;
                            if (rowItem.rId === "arrangeApps") return arrangeAppsComp;
                            if (rowItem.rId === "deniedApps") return deniedAppsBtnComp;
                            if (rowItem.rId === "appRules") return appRulesBtnComp;
                            if (rowItem.rId === "mutedApps" && root.mutedRulesList().length === 0) return mutedEmptyComp;
                            if (rowItem.rId === "clipboardDenyPatterns") return clipPatternsBodyComp;
                            if (rowItem.rId === "weatherLocation") return weatherLocationBodyComp;
                            return null;
                        }
                    }

                    Component {
                        id: flagEditorComp
                        // 1. Boolean flags
                        SettingsSwitch {
                            checked: rowItem.isFlag ? (root.settings[root.flagKeys[rowItem.rId]] === true) : false
                            controlEnabled: !rowItem.rowDisabled
                            onToggled: function(val) {
                                let p = {};
                                p[root.flagKeys[rowItem.rId]] = val;
                                root.patchSetting(p);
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
                            value: (rowItem.primaryKey && root.settings[rowItem.primaryKey] !== undefined)
                                ? Number(root.settings[rowItem.primaryKey])
                                : (rowItem.rangeTuple ? rowItem.rangeTuple[0] : 0)
                            onCommitted: function(val, isFinal) {
                                if (isFinal) {
                                    let p = {};
                                    p[rowItem.primaryKey] = val;
                                    root.patchSetting(p);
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
                            value: (rowItem.primaryKey && root.settings[rowItem.primaryKey] !== undefined)
                                ? Number(root.settings[rowItem.primaryKey])
                                : (rowItem.rangeTuple ? rowItem.rangeTuple[0] : 0)
                            onDrafted: function(v) {
                                if (rowItem.primaryKey === "offsetX" || rowItem.primaryKey === "offsetY") {
                                    if (v === null) {
                                        root.offsetPreviewChanged(null, null);
                                    } else {
                                        let cx = Number(root.settings.offsetX || 0);
                                        let cy = Number(root.settings.offsetY || 0);
                                        root.offsetPreviewChanged(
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
                                    root.patchSetting(p);
                                }
                            }
                        }
                    }

                    Component {
                        id: segmentedEditorComp
                        // 4. Segmented controls
                        SettingsSegmented {
                            // WebKit's pixel-snapped Noto Sans runs are 46px each;
                            // surface.css:259 and controls.css:7 add 20px + 2px.
                            optionWidth: rowItem.rId === "hourFormat" && Theme.font_family === "Noto Sans" ? 68 : 0
                            value: String((rowItem.primaryKey && root.settings[rowItem.primaryKey]) || "")
                            options: {
                                if (rowItem.rId === "hourFormat") return [{ value: "h12", label: "12 hour" }, { value: "h24", label: "24 hour" }];
                                if (rowItem.rId === "weatherUnit") return [{ value: "fahrenheit", label: "Fahrenheit" }, { value: "celsius", label: "Celsius" }];
                                if (rowItem.rId === "uiFont") return [{ value: "system", label: "System" }, { value: "openrunde", label: "OpenRunde" }];
                                if (rowItem.rId === "terminalCursorStyle") return [{ value: "block", label: "Block" }, { value: "bar", label: "Bar" }, { value: "underline", label: "Underline" }];
                                if (rowItem.rId === "displayBackend") return [{ value: "wayland", label: "Wayland" }, { value: "x11", label: "X11" }];
                                return [];
                            }
                            onSelected: function(v) {
                                let p = {};
                                p[rowItem.primaryKey] = v;
                                root.patchSetting(p);
                            }
                        }
                    }

                    Component {
                        id: displayDropdownComp
                        // 5. Display choice dropdown
                        SettingsDropdown {
                            value: (root.settings && root.settings.displayId) ? root.settings.displayId : ""
                            options: root.displayChoices()
                            onSelected: function(val) {
                                root.patchSetting({ displayId: val === "" ? null : val });
                            }
                        }
                    }

                    Component {
                        id: shortcutEditorComp
                        // 6. Shortcut recorders
                        SettingsShortcutRecorder {
                            label: rowItem.rowSpec.label
                            value: (rowItem.rId === "openShortcut" ? root.settings.openShortcut : root.settings.paletteShortcut) || ""
                            anchorRoot: root.anchorRoot
                            onSaveShortcut: function(sc) {
                                let p = {};
                                p[rowItem.rId] = sc;
                                root.patchSetting(p);
                            }
                        }
                    }

                    Component {
                        id: fontEditorComp
                        // 7. Terminal font picker
                        SettingsFontPicker {
                            label: rowItem.rowSpec.label
                            value: root.settings.terminalFontFamily || ""
                            fonts: root.fonts
                            errorText: root.fontError
                            anchorRoot: root.anchorRoot
                            onChangeFont: function(fam) {
                                root.fontError = "";
                                root.patchSetting({ terminalFontFamily: fam }, function(ok, msg) {
                                    if (!ok) root.fontError = typeof msg === "string" ? msg : "Invalid font family";
                                });
                            }
                        }
                    }

                    Component {
                        id: soundEditorComp
                        // 8. Sound picker
                        SettingsSoundPicker {
                            label: rowItem.rowSpec.label
                            value: root.settings.notificationSoundId || ""
                            emptyLabel: "Each app's own (default)"
                            anchorRoot: root.anchorRoot
                            onChangeSound: function(sid) { root.patchSetting({ notificationSoundId: sid }); }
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
                            onClicked: root.patchSetting({ accent: "", background: "", borderColor: "", panelClockColor: "" })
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
                            text: root.deniedOpen ? "Close" : "Edit"
                            inlineLink: true
                            variant: "quiet"
                            onClicked: {
                                if (!root.deniedOpen) {
                                    root.deniedDraft = Array.isArray(root.settings.notificationDeniedApps)
                                        ? root.settings.notificationDeniedApps.join("\n")
                                        : "";
                                }
                                root.deniedOpen = !root.deniedOpen;
                            }
                        }
                    }

                    Component {
                        id: appRulesBtnComp
                        SettingsButton {
                            text: root.rulesOpen ? "Close" : "Edit"
                            inlineLink: true
                            variant: "quiet"
                            onClicked: root.rulesOpen = !root.rulesOpen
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
                    active: sourceComponent !== null
                    visible: status === Loader.Ready
                    sourceComponent: {
                        if (rowItem.rId === "scheme") return schemePickerBodyComp;
                        if (rowItem.rId === "terminalCommand") return terminalCommandBodyComp;
                        if (rowItem.rId === "deniedApps" && root.deniedOpen) return deniedAppsBodyComp;
                        if (rowItem.rId === "mutedApps" && root.mutedRulesList().length > 0) return mutedAppsBodyComp;
                        if (rowItem.rId === "appRules" && root.rulesOpen) return appRulesBodyComp;
                        return null;
                    }
                }

                Component {
                    id: schemePickerBodyComp
                    // 10. Colour scheme picker
                    SchemePicker {
                        value: root.appearance
                        settings: root.settings
                        recentColors: root.recentColors
                        anchorRoot: root.anchorRoot
                        onPickScheme: function(id) { root.appearance = id; }
                        onPatchSetting: function(p) { root.patchSetting(p); }
                        onRecentAdded: function(h) { root.addRecentColor(h); }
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
                            color: root.inputFill
                            border.width: 1
                            border.color: termCmdInput.activeFocus ? Theme.accent : Theme.v_stroke_hi

                            TextInput {
                                id: termCmdInput
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                verticalAlignment: TextInput.AlignVCenter
                                maximumLength: 4096
                                text: root.termCmdDraft
                                color: Theme.text
                                font.family: Theme.mono_family
                                font.pixelSize: 12
                                onTextEdited: {
                                    root.termCmdDraft = text;
                                    root.termCmdError = "";
                                    root.termCmdNotice = "";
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
                                        root.termCmdDraft = modelData;
                                        root.termCmdError = "";
                                        root.termCmdNotice = "";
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
                                controlEnabled: !(root.termCmdDraft === (root.settings.terminalCommand || ""))
                                onClicked: {
                                    root.termCmdError = "";
                                    root.termCmdNotice = "";
                                    root.patchSetting({ terminalCommand: root.termCmdDraft }, function(ok, msg) {
                                        if (ok) root.termCmdNotice = "Saved. Applies to the next terminal session.";
                                        else root.termCmdError = typeof msg === "string" ? msg : "Failed to save command";
                                    });
                                }
                            }
                            SettingsButton {
                                text: "Reset to built-in"
                                height: 25.6
                                variant: "quiet"
                                controlEnabled: !((root.settings.terminalCommand || "") === "" && root.termCmdDraft === "")
                                onClicked: {
                                    root.termCmdDraft = "";
                                    root.patchSetting({ terminalCommand: "" }, function(ok, _m) {
                                        if (ok) root.termCmdNotice = "Reset to built-in launcher.";
                                    });
                                }
                            }
                            Text {
                                visible: root.termCmdNotice !== ""
                                text: root.termCmdNotice
                                color: Theme.text_secondary
                                font.family: Theme.font_family
                                font.pixelSize: 11
                            }
                        }

                        Text {
                            visible: root.termCmdError !== ""
                            text: root.termCmdError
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
                            color: root.inputFill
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
                                    text: root.deniedDraft
                                    color: Theme.text
                                    font.family: Theme.mono_family
                                    font.pixelSize: 11
                                    onTextChanged: root.deniedDraft = text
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
                                    let list = root.deniedDraft === "" ? [] : root.deniedDraft.split("\n").filter(function(l) { return l !== ""; });
                                    root.patchSetting({ notificationDeniedApps: list });
                                    root.deniedOpen = false;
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
                            model: root.mutedRulesList()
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
                                        onClicked: root.unmuteApp(mutedPill.modelData.app)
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
                        rules: Array.isArray(root.settings.notificationAppRules) ? root.settings.notificationAppRules : []
                        seenApps: root.seenAppNames()
                        globalSound: root.settings.notificationSoundId || ""
                        anchorRoot: root.anchorRoot
                        onSaveRules: function(nextRules) { root.patchSetting({ notificationAppRules: nextRules }); }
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
                                    text: root.clipPatternsDraft
                                    color: Theme.text
                                    font.family: Theme.mono_family
                                    font.pixelSize: 11
                                    onTextChanged: {
                                        root.clipPatternsDraft = text;
                                        root.clipPatternsError = "";
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                visible: root.clipPatternsError !== ""
                                text: root.clipPatternsError
                                color: Theme.error
                                font.family: Theme.font_family
                                font.pixelSize: 11
                                Layout.fillWidth: true
                            }
                            Item { visible: root.clipPatternsError === ""; Layout.fillWidth: true }
                            SettingsButton {
                                text: "Save patterns"
                                variant: "quiet"
                                implicitHeight: 25.6 // controls.css:5–10
                                controlEnabled: root.clipPatternsDraft !== (root.settings.clipboardDenyPatterns || []).join("\n")
                                onClicked: {
                                    let list = root.clipPatternsDraft === "" ? [] : root.clipPatternsDraft.split("\n");
                                    root.patchSetting({ clipboardDenyPatterns: list }, function(ok, msg) {
                                        if (!ok) root.clipPatternsError = typeof msg === "string" ? msg : "Invalid pattern";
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
                        value: root.settings.weatherLocation || null
                        onSavePlace: function(place) { root.patchSetting({ weatherLocation: place }); }
                    }
                }
            }
        }
    }

    // .app-pane: margin-inline -6px; padding: 4px 12px (inside ViewPager's 11px body inset -> 6px visual pane inset)
    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 6
        anchors.rightMargin: 6
        anchors.topMargin: 4
        anchors.bottomMargin: 4
        spacing: 12

        // Search input bar
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 36 // polish.css:142: 13px × 1.4 + 16px padding + snapped border
            radius: 10
            color: Theme.v_fill
            border.width: searchInput.activeFocus ? 1.5 : 0.5
            border.color: searchInput.activeFocus ? Theme.accent : Theme.v_stroke_hi

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 8
                spacing: 6

                TextInput {
                    id: searchInput
                    Layout.fillWidth: true
                    text: root.query
                    color: Theme.text
                    font.family: Theme.font_family
                    font.pixelSize: 13
                    verticalAlignment: TextInput.AlignVCenter
                    onTextEdited: root.query = text
                    Keys.onEscapePressed: function(event) {
                        if (root.query !== "") {
                            root.query = "";
                            event.accepted = true;
                        }
                    }

                    Text {
                        visible: searchInput.text === ""
                        text: "Search all settings"
                        color: Theme.text_secondary
                        font: searchInput.font
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                SettingsButton {
                    visible: root.query !== ""
                    text: "✕"
                    variant: "quiet"
                    onClicked: root.query = ""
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

        // surface.css:239–245: a single scrolling rail, not wrapped chips.
        Flickable {
            visible: root.width <= 420
            Layout.fillWidth: true
            Layout.preferredHeight: 34
            contentWidth: compactButtons.implicitWidth + 4
            contentHeight: height
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.HorizontalFlick
            clip: true

            Row {
                id: compactButtons
                x: 2; y: 2
                spacing: 4
                Repeater {
                    model: modelHelper.sections
                    Rectangle {
                        id: compactTab
                        required property var modelData
                        readonly property bool selected: root.currentTab === modelData.id && root.query.trim() === ""
                        readonly property color ink: selected ? Theme.accent : (compactArea.containsMouse ? Theme.text : Theme.text_secondary)
                        height: 30
                        width: compactRow.implicitWidth + 16
                        radius: 10
                        color: selected ? Qt.rgba(Qt.color(Theme.accent).r, Qt.color(Theme.accent).g, Qt.color(Theme.accent).b, 0.16)
                            : (compactArea.containsMouse ? Theme.v_hover : "transparent")

                        Rectangle {
                            visible: compactTab.selected
                            x: 9; y: parent.height - 2
                            width: parent.width - 18
                            height: 2; radius: 1
                            color: Theme.accent
                        }

                        Row {
                            id: compactRow
                            anchors.centerIn: parent
                            spacing: 4
                            SettingsSectionIcon {
                                section: compactTab.modelData.id
                                size: 16
                                tintColor: compactTab.ink
                                hovered: compactArea.containsMouse
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                text: compactTab.modelData.name
                                color: compactTab.ink
                                font.family: Theme.font_family
                                font.pixelSize: 11
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        MouseArea {
                            id: compactArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.selectTab(compactTab.modelData.id)
                        }
                    }
                }
            }
        }

        // Main two-column split: labeled rail + scrollable content
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 12

            // 150px fixed-width labeled section rail
            ColumnLayout {
                visible: root.width > 420
                Layout.preferredWidth: 150
                Layout.minimumWidth: 150
                Layout.maximumWidth: 150
                Layout.fillWidth: false
                Layout.alignment: Qt.AlignTop
                spacing: 4

                Repeater {
                    model: modelHelper.sections
                    Rectangle {
                        id: railBtn
                        required property var modelData
                        readonly property bool selected: root.currentTab === modelData.id && root.query.trim() === ""
                        Layout.fillWidth: true
                        height: 36
                        radius: 10
                        color: selected
                            ? Qt.rgba(Qt.color(Theme.accent).r, Qt.color(Theme.accent).g, Qt.color(Theme.accent).b, 0.16)
                            : (railArea.containsMouse ? Theme.v_hover : "transparent")
                        border.width: 0

                        Rectangle {
                            visible: railBtn.selected
                            x: -2
                            y: 9
                            width: 3
                            height: parent.height - 18
                            radius: 1.5
                            color: Theme.accent
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
                            spacing: 8

                            SettingsSectionIcon {
                                section: railBtn.modelData.id
                                size: 20
                                tintColor: railBtn.selected ? Theme.accent : (railArea.containsMouse ? Theme.text : Theme.text_secondary)
                                hovered: railArea.containsMouse
                            }

                            Text {
                                text: railBtn.modelData.name
                                color: railBtn.selected ? Theme.accent : (railArea.containsMouse ? Theme.text : Theme.text_secondary)
                                font.family: Theme.font_family
                                font.pixelSize: 13
                                font.weight: Font.Normal
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        MouseArea {
                            id: railArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.selectTab(railBtn.modelData.id)
                        }
                    }
                }
            }

            // Right scrollable content pane (.settings-content: margin-right -12px; padding: 2px 12px 12px 4px)
            Flickable {
                id: contentScroll
                Layout.fillWidth: true
                Layout.minimumWidth: 120
                Layout.preferredWidth: 420
                Layout.fillHeight: true
                Layout.rightMargin: -12
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                contentWidth: width
                contentHeight: contentCol.implicitHeight + 14

                ScrollBar.vertical: ScrollBar {
                    id: settingsVBar
                    policy: ScrollBar.AsNeeded
                    width: 6
                    anchors.right: contentScroll.right
                    anchors.rightMargin: 0
                    background: Item {}
                    contentItem: Rectangle {
                        implicitWidth: 4
                        radius: 2
                        color: Theme.v_stroke_hi
                        visible: contentScroll.contentHeight > contentScroll.height
                        opacity: settingsVBar.pressed ? 0.95 : (settingsVBar.hovered || settingsVBar.active ? 0.8 : 0.45)
                        Behavior on opacity {
                            enabled: !Theme.reduce_motion
                            NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                        }
                    }
                }

                ColumnLayout {
                    id: contentCol
                    x: 4
                    y: 2
                    width: Math.max(80, contentScroll.width - 16)
                    spacing: 14

                    readonly property bool searching: modelHelper.normalizeText(root.query) !== ""
                    readonly property var searchResults: searching ? modelHelper.searchRows(root.query) : []

                    // ── SEARCH RESULTS VIEW ──────────────────────────────
                    ColumnLayout {
                        visible: contentCol.searching
                        Layout.fillWidth: true
                        spacing: 10

                        Text {
                            visible: contentCol.searchResults.length === 0
                            text: "No settings match “" + root.query.trim() + "”"
                            color: Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 12
                        }

                        Repeater {
                            model: contentCol.searchResults
                            Rectangle {
                                id: resGroup
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: resCol.implicitHeight + 20
                                radius: 14
                                color: root.cardFill
                                border.width: 1
                                border.color: Theme.v_stroke

                                ColumnLayout {
                                    id: resCol
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 6

                                    Text {
                                        text: modelHelper.sectionName(resGroup.modelData.card.tab) + " · " + resGroup.modelData.card.title
                                        color: Theme.text_hint
                                        font.family: Theme.font_family
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }

                                    Repeater {
                                        model: resGroup.modelData.rows
                                        Rectangle {
                                            id: resRow
                                            required property var modelData
                                            Layout.fillWidth: true
                                            implicitHeight: rrCol.implicitHeight + 10
                                            radius: 8
                                            color: rrArea.containsMouse ? Theme.v_hover : "transparent"

                                            ColumnLayout {
                                                id: rrCol
                                                anchors.fill: parent
                                                anchors.margins: 6
                                                spacing: 2

                                                Text {
                                                    text: resRow.modelData.label
                                                    color: Theme.text
                                                    font.family: Theme.font_family
                                                    font.pixelSize: 12
                                                    font.weight: Font.Medium
                                                }
                                                Text {
                                                    visible: Boolean(resRow.modelData.hint)
                                                    text: resRow.modelData.hint || ""
                                                    color: Theme.text_secondary
                                                    font.family: Theme.font_family
                                                    font.pixelSize: 11
                                                    wrapMode: Text.WordWrap
                                                    Layout.fillWidth: true
                                                }
                                            }

                                            MouseArea {
                                                id: rrArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.jumpToSetting(resRow.modelData.id)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ── ACTIVE SECTION VIEW ──────────────────────────────
                    Column {
                        id: activeCardsHost
                        visible: !contentCol.searching
                        Layout.fillWidth: true
                        spacing: 14

                        // Section header + two-tap SectionReset
                        RowLayout {
                            width: activeCardsHost.width
                            height: 19.5
                            spacing: 12

                            Text {
                                text: modelHelper.sectionName(root.currentTab)
                                color: Theme.text
                                font.family: Theme.font_family
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                Layout.fillWidth: true
                            }

                            RowLayout {
                                // surface.css:214: don't let the Reset hitbox push down the first card.
                                Layout.topMargin: -8
                                Layout.bottomMargin: -8
                                Layout.alignment: Qt.AlignVCenter
                                visible: modelHelper.sectionKeys(root.currentTab).length > 0
                                spacing: 6

                                Text {
                                    visible: root.resetArmed
                                    text: "Reset all " + modelHelper.sectionName(root.currentTab) + " settings?"
                                    color: Theme.error
                                    font.family: Theme.font_family
                                    font.pixelSize: 11
                                }

                                SettingsButton {
                                    visible: root.resetArmed
                                    text: root.resetBusy ? "Resetting…" : "Confirm"
                                    variant: "danger"
                                    controlEnabled: !(root.resetBusy || !root.resetReady)
                                    onClicked: root.confirmSectionReset()
                                }

                                SettingsButton {
                                    visible: root.resetArmed
                                    text: "Cancel"
                                    variant: "quiet"
                                    onClicked: root.disarmReset()
                                }

                                SettingsButton {
                                    visible: !root.resetArmed
                                    text: "Reset section"
                                    variant: "quiet"
                                    controlEnabled: !root.resetBusy
                                    onClicked: root.armReset()
                                }
                            }
                        }

                        // Cards of the active section
                        Repeater {
                            model: modelHelper.cards.filter(function(c) { return c.tab === root.currentTab; })

                            Loader {
                                id: cardHolder
                                required property var modelData
                                width: activeCardsHost.width
                                sourceComponent: {
                                    if (cardHolder.modelData.id === "notch" || cardHolder.modelData.id === "companion") return notchCardComp;
                                    if (cardHolder.modelData.id === "layoutEditor") return layoutCardComp;
                                    return stdCardComp;
                                }

                                Component {
                                    id: notchCardComp
                                    SettingsNotchControls {
                                        cardId: cardHolder.modelData.id
                                        label: cardHolder.modelData.title
                                        showNote: cardHolder.modelData.id === "notch"
                                        settings: root.settings
                                        outputs: root.outputs
                                        recentColors: root.recentColors
                                        anchorRoot: root.anchorRoot
                                        highlightRowId: root.highlightRowId
                                        onPatchSetting: function(p) { root.patchSetting(p); }
                                        onRecentAdded: function(h) { root.addRecentColor(h); }
                                    }
                                }

                                Component {
                                    id: layoutCardComp
                                    LayoutEditor {
                                        anchorRoot: root.anchorRoot
                                    }
                                }

                                Component {
                                    id: stdCardComp
                                    Rectangle {
                                        id: stdCard
                                        implicitHeight: stdCol.implicitHeight + 10 // 4px padding + 1px snapped border per side (surface.css:252)
                                        radius: 16
                                        color: root.cardFill
                                        border.width: 0.5
                                        border.color: Theme.v_stroke

                                        Column {
                                            id: stdCol
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.topMargin: 5
                                            anchors.leftMargin: 15
                                            anchors.rightMargin: 15
                                            spacing: 0

                                            Item {
                                                visible: !modelHelper.titleRepeats(cardHolder.modelData)
                                                width: stdCol.width
                                                height: 10 + heading.height + 2

                                                Text {
                                                    id: heading
                                                    y: 10
                                                    height: 16.5
                                                    text: cardHolder.modelData.title
                                                    color: Theme.text_secondary
                                                    font.family: Theme.font_family
                                                    font.pixelSize: 11
                                                    font.weight: Font.DemiBold
                                                    font.capitalization: Font.AllUppercase
                                                    font.letterSpacing: 0.4
                                                }
                                            }

                                            // Backup card specialized content
                                            Column {
                                                id: backupColumn
                                                visible: cardHolder.modelData.id === "backup"
                                                width: stdCol.width
                                                spacing: 0

                                            RowLayout {
                                                width: backupColumn.width
                                                height: 44
                                                spacing: 12
                                                Column {
                                                    Layout.fillWidth: true
                                                    spacing: 0
                                                    Text { width: parent.width; text: "Export settings"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; lineHeightMode: Text.FixedHeight; lineHeight: 19.5 }
                                                    Text {
                                                        width: parent.width
                                                        wrapMode: Text.WordWrap
                                                        lineHeightMode: Text.FixedHeight
                                                        lineHeight: 14.3
                                                        text: root.backupStatus || "Copies your settings as JSON to the clipboard"
                                                        color: root.backupStatus ? Theme.primary : Theme.text_secondary
                                                        font.family: Theme.font_family
                                                        font.pixelSize: 11
                                                    }
                                                }
                                                SettingsButton {
                                                    text: "Copy JSON"
                                                    inlineLink: true
                                                    variant: "quiet"
                                                    onClicked: {
                                                        root.backupError = "";
                                                        root.backupStatus = "";
                                                        let jsonText = modelHelper.exportSettingsJson(root.settings, root.appearance);
                                                        ipc.invoke("terminal_copy", { text: jsonText }, function(ok, msg) {
                                                            if (ok) root.backupStatus = "Copied settings JSON to the clipboard";
                                                            else root.backupError = typeof msg === "string" ? msg : "Copy failed";
                                                        });
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                width: backupColumn.width
                                                height: 44
                                                spacing: 12
                                                Column {
                                                    Layout.fillWidth: true
                                                    spacing: 0
                                                    Text { width: parent.width; text: "Import settings"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; lineHeightMode: Text.FixedHeight; lineHeight: 19.5 }
                                                    Text { width: parent.width; wrapMode: Text.WordWrap; text: "Paste exported JSON; applied all at once or not at all"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 11; lineHeightMode: Text.FixedHeight; lineHeight: 14.3 }
                                                }
                                                SettingsButton {
                                                    text: root.importOpen ? "Close" : "Paste…"
                                                    inlineLink: true
                                                    variant: "quiet"
                                                    onClicked: {
                                                        root.importOpen = !root.importOpen;
                                                        root.backupError = "";
                                                    }
                                                }
                                            }

                                            ColumnLayout {
                                                visible: root.importOpen
                                                width: backupColumn.width
                                                spacing: 6

                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: 110
                                                    radius: 8
                                                    color: root.inputFill
                                                    border.width: 1
                                                    border.color: importEdit.activeFocus ? Theme.accent : Theme.v_stroke_hi

                                                    Flickable {
                                                        anchors.fill: parent
                                                        anchors.margins: 6
                                                        contentWidth: width
                                                        contentHeight: importEdit.contentHeight
                                                        clip: true

                                                        TextEdit {
                                                            id: importEdit
                                                            width: parent.width
                                                            height: Math.max(96, contentHeight)
                                                            text: root.importDraft
                                                            color: Theme.text
                                                            font.family: Theme.mono_family
                                                            font.pixelSize: 11
                                                            onTextChanged: {
                                                                root.importDraft = text;
                                                                root.backupError = "";
                                                            }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Text {
                                                        text: "Replaces the listed settings; apps and their layout are kept"
                                                        color: Theme.text_hint
                                                        font.family: Theme.font_family
                                                        font.pixelSize: 11
                                                        Layout.fillWidth: true
                                                    }
                                                    SettingsButton {
                                                        text: "Import"
                                                        variant: "primary"
                                                        controlEnabled: !(root.importDraft.trim() === "")
                                                        onClicked: {
                                                            root.backupError = "";
                                                            root.backupStatus = "";
                                                            try {
                                                                let cat = ThemeCache.schemes(Theme);
                                                                let ids = cat.map(function(c) { return c.id; });
                                                                let parsed = modelHelper.parseImportJson(root.importDraft, ids);
                                                                let patchCount = Object.keys(parsed.patch).length;
                                                                root.patchSetting(parsed.patch, function(ok, msg) {
                                                                    if (!ok) {
                                                                        root.backupError = typeof msg === "string" ? msg : "Import rejected";
                                                                        return;
                                                                    }
                                                                    if (parsed.appearance && parsed.appearance !== root.appearance) {
                                                                        Theme.select_scheme(parsed.appearance);
                                                                        ipc.invoke("appearance_set", { appearance: parsed.appearance }, function(_a, _b) {});
                                                                    }
                                                                    root.backupStatus = "Imported " + patchCount + " settings";
                                                                    root.importOpen = false;
                                                                    root.importDraft = "";
                                                                });
                                                            } catch (err) {
                                                                root.backupError = String(err.message || err);
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            Text {
                                                visible: root.backupError !== ""
                                                text: root.backupError
                                                color: Theme.error
                                                font.family: Theme.font_family
                                                font.pixelSize: 11
                                                wrapMode: Text.WordWrap
                                                Layout.fillWidth: true
                                            }
                                        }

                                        // Regular & grouped rows
                                        Loader {
                                            active: cardHolder.modelData.id !== "backup"
                                            visible: status === Loader.Ready
                                            width: stdCol.width
                                            sourceComponent: regularSegmentsComp
                                        }

                                        Component {
                                            id: regularSegmentsComp
                                            Column {
                                                id: segments
                                                spacing: 0

                                                Repeater {
                                                    model: modelHelper.cardSegments(cardHolder.modelData)

                                                    Loader {
                                                        id: segHolder
                                                        required property var modelData
                                                        required property int index
                                                        width: segments.width
                                                        sourceComponent: modelData.isGroup ? groupSegmentComp : singleRowSegmentComp

                                                        Component {
                                                            id: singleRowSegmentComp
                                                            SettingsRowItem {
                                                                showDivider: segHolder.index > 0
                                                                rowSpec: segHolder.modelData.row || { id: "", label: "", keys: [] }
                                                            }
                                                        }

                                                        Component {
                                                            id: groupSegmentComp
                                                            ColumnLayout {
                                                                spacing: 0

                                                                Rectangle {
                                                                    visible: segHolder.index > 0
                                                                    Layout.fillWidth: true
                                                                    Layout.preferredHeight: 1
                                                                    color: Theme.v_stroke
                                                                }

                                                                // Group parents
                                                                Repeater {
                                                                    model: segHolder.modelData.parents
                                                                    SettingsRowItem {
                                                                        required property var modelData
                                                                        required property int index
                                                                        showDivider: index > 0
                                                                        rowSpec: modelData
                                                                    }
                                                                }

                                                                // Group indented dependent rows
                                                                Item {
                                                                    id: grpCard
                                                                    Layout.fillWidth: true
                                                                    Layout.leftMargin: 12
                                                                    implicitHeight: grpChildrenCol.implicitHeight + 4
                                                                    readonly property bool grpActive: modelHelper.groupEnabled(segHolder.modelData.group.id, root.settings)

                                                                    Rectangle {
                                                                        anchors.left: parent.left
                                                                        anchors.top: parent.top
                                                                        anchors.bottom: parent.bottom
                                                                        width: 1
                                                                        color: Theme.v_stroke
                                                                    }

                                                                    ColumnLayout {
                                                                        id: grpChildrenCol
                                                                        anchors.left: parent.left
                                                                        anchors.right: parent.right
                                                                        anchors.top: parent.top
                                                                        anchors.leftMargin: 13 // 12px fieldset padding plus its 1px border
                                                                        spacing: 0

                                                                        Repeater {
                                                                            model: segHolder.modelData.children
                                                                            SettingsRowItem {
                                                                                required property var modelData
                                                                                required property int index
                                                                                showDivider: true
                                                                                rowSpec: modelData
                                                                                rowDisabled: !grpCard.grpActive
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
}
