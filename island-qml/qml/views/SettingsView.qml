pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "./settings"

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
        redactBodies: "redactBodies", gameModeAuto: "gameModeAuto", gameMode: "gameMode", fullscreenEdgeOpen: "fullscreenEdgeOpen",
        gameModeDnd: "gameModeDnd", gameModeFreezeCompanion: "gameModeFreezeCompanion",
        gameModePausePollers: "gameModePausePollers", hermesThemeSync: "hermesThemeSync",
        translucent: "translucent", borderEnabled: "borderEnabled", reduceMotion: "reduceMotion",
        hardwareMonitor: "hardwareMonitor", clipboardHistory: "clipboardHistory",
        clipboardPersist: "clipboardPersist", weatherEnabled: "weatherEnabled",
        batteryAlerts: "batteryAlerts", lyricsEnabled: "lyricsEnabled",
        equalizerEnabled: "equalizerEnabled", terminalCursorBlink: "terminalCursorBlink",
        calendarSetupSkipped: "calendarSetupSkipped"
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
        const target = findSettingItem(contentScroll.sectionCards, pendingScrollRow, loc.card.id);
        if (target && contentScroll.height > 0 && contentScroll.contentHeight > 0 && target.height > 0) {
            const pos = target.mapToItem(contentScroll.contentLayout, 0, 0);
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

    function sideEntranceSections() {
        const chrome = [searchBar, searchError, compactRail, wideRail];
        const section = contentScroll.sectionCards;
        if (!section.visible)
            return [chrome.concat([contentScroll])];
        const groups = section.children.filter(child => child.visible).map(child => [child]);
        // Search, rail and the section heading arrive with the first card.
        return [chrome.concat(groups[0] || [], groups[1] || []), ...groups.slice(2)];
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
            id: searchBar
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
            id: searchError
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
            id: compactRail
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
                id: wideRail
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
            SettingsContentPane {
                id: contentScroll
                page: root
                settingsModel: modelHelper
                settingsIpc: ipc
            }
        }
    }
}
