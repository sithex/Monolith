pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views" as Views
import "../../views/settings" as Settings

Item {
    id: host
    width: 760
    height: 640

    Component {
        id: settingsPage
        Views.SettingsView {
            width: host.width
            height: 330
            active: false
        }
    }

    TestCase {
        name: "SettingsView"
        when: windowShown

        function cleanup() {
            Backend.invokeHook = null;
        }

        function findItem(item, predicate) {
            if (predicate(item))
                return item;
            for (const child of item.children) {
                const match = findItem(child, predicate);
                if (match)
                    return match;
            }
            return null;
        }

        function rowIn(view, rowId) {
            let row;
            tryVerify(() => {
                row = view.findSettingItem(view, rowId, "");
                return row !== null && row.visible && row.width > 0 && row.height > 0;
            });
            verify(row instanceof Settings.SettingsRowItem);
            return row;
        }

        function test_controlKinds_data() {
            return [
                { tag: "switch", tab: "general", row: "stealth", control: item => item instanceof Settings.SettingsSwitch },
                { tag: "range", tab: "general", row: "hoverDelay", control: item => item instanceof Settings.SettingsRange },
                { tag: "segmented", tab: "general", row: "hourFormat", control: item => item instanceof Settings.SettingsSegmented },
                { tag: "shortcut", tab: "general", row: "openShortcut", control: item => item instanceof Settings.SettingsShortcutRecorder },
                { tag: "scheme", tab: "appearance", row: "scheme", control: item => item instanceof Views.SchemePicker },
                { tag: "clear overrides", tab: "appearance", row: "overrides", control: item => item instanceof Settings.SettingsButton && item.text === "Clear overrides" },
                { tag: "sound", tab: "notifications", row: "notificationSoundId", control: item => item instanceof Settings.SettingsSoundPicker },
                { tag: "blocked apps editor", tab: "notifications", row: "deniedApps", control: item => item instanceof TextEdit, edit: true },
                { tag: "app rules editor", tab: "notifications", row: "appRules", control: item => item instanceof Settings.SettingsAppRulesEditor, edit: true },
                { tag: "empty muted apps", tab: "notifications", row: "mutedApps", control: item => item instanceof Text && item.text === "No muted apps" },
                { tag: "muted apps list", tab: "notifications", row: "mutedApps", control: item => item instanceof Settings.SettingsButton && item.text === "Unmute",
                    settings: { notificationAppRules: [{ app: "Fixture", popup: false, sound: false }] } },
                { tag: "arrange apps", tab: "apps", row: "arrangeApps", control: item => item instanceof Settings.SettingsButton && item.text === "Open Apps" },
                { tag: "clipboard patterns", tab: "apps", row: "clipboardDenyPatterns", control: item => item instanceof TextEdit, settings: { clipboardHistory: true } },
                { tag: "weather location", tab: "apps", row: "weatherLocation", control: item => item instanceof Settings.SettingsWeatherLocation, settings: { weatherEnabled: true } },
                { tag: "calendar", tab: "apps", row: "calendarConnection", control: item => item instanceof Settings.SettingsCalendarConnect },
                { tag: "terminal command", tab: "terminal", row: "terminalCommand", control: item => item instanceof TextInput },
                { tag: "font", tab: "terminal", row: "terminalFontFamily", control: item => item instanceof Settings.SettingsFontPicker },
                { tag: "stepper", tab: "terminal", row: "terminalScrollback", control: item => item instanceof Settings.SettingsStepper },
                { tag: "display dropdown", tab: "advanced", row: "displayId", control: item => item instanceof Settings.SettingsDropdown }
            ];
        }

        function test_controlKinds(data) {
            failOnWarning(/Binding loop detected for property "active"/);
            const view = createTemporaryObject(settingsPage, host, { currentTab: data.tab });
            verify(view);
            view.syncLocalFromSettings(data.settings || {});
            const row = rowIn(view, data.row);
            if (data.edit) {
                const edit = findItem(row, item => item instanceof Settings.SettingsButton && item.text === "Edit");
                verify(edit);
                edit.clicked();
            }
            tryVerify(() => {
                const control = findItem(row, data.control);
                return control !== null && control.visible && control.width > 0 && control.height > 0;
            });
            if (data.edit) {
                const close = findItem(row, item => item instanceof Settings.SettingsButton && item.text === "Close");
                verify(close);
                close.clicked();
                tryVerify(() => findItem(row, data.control) === null);
                compare(close.text, "Edit");
                close.clicked();
                tryVerify(() => findItem(row, data.control)?.visible === true);
            } else if (data.tag === "muted apps list") {
                view.syncLocalFromSettings({ notificationAppRules: [] });
                tryVerify(() => findItem(row, data.control) === null);
                view.syncLocalFromSettings(data.settings);
                tryVerify(() => findItem(row, data.control)?.visible === true);
            }
        }

        function test_pageTransitionEditor() {
            const patches = [];
            const saved = { animationSpeed: 175, pageTransition: "iris", pageTransitionSpeed: 100 };
            Backend.invokeHook = function(id, command, args) {
                if (command === "settings_patch") {
                    const patch = JSON.parse(args).patch;
                    patches.push(patch);
                    Object.assign(saved, patch);
                    Qt.callLater(() => Backend.result(id, true, JSON.stringify(saved)));
                }
            };
            const view = createTemporaryObject(settingsPage, host, { currentTab: "appearance" });
            verify(view);
            view.syncLocalFromSettings(saved);
            view.jumpToSetting("pageTransition");
            const row = rowIn(view, "pageTransition");
            const speedRow = rowIn(view, "pageTransitionSpeed");
            verify(waitForItemPolished(row));
            const editor = findItem(row, item => item instanceof Settings.SettingsDropdown);
            const range = findItem(speedRow, item => item instanceof Settings.SettingsRange);
            verify(editor && range);
            compare(editor.value, "iris");
            const labels = ["Iris", "Push", "Slide", "Fade", "Zoom", "Wipe", "Bands",
                "Stack", "Flow", "Chop", "Subtle", "None"];
            compare(editor.options.map(option => option.label), labels);
            compare(editor.options.map(option => option.value), labels.map(label => label.toLowerCase()));
            tryVerify(() => Math.abs(speedRow.mapToItem(row, 0, 0).y - row.height) < 0.05);
            compare(range.minimumValue, 10);
            compare(range.maximumValue, 200);
            compare(range.stepSize, 5);
            compare(range.unit, "%");
            compare(range.value, 100);

            editor.selected("flow");
            tryCompare(editor, "value", "flow");
            range.committed(200, true);
            tryCompare(range, "value", 200);
            compare(view.settings.animationSpeed, 175);
            editor.selected("none");
            tryCompare(editor, "value", "none");
            verify(speedRow.rowDisabled && !range.controlEnabled);
            editor.selected("iris");
            tryCompare(editor, "value", "iris");
            verify(!speedRow.rowDisabled && range.controlEnabled);
            compare(range.value, 200);
            compare(patches, [{ pageTransition: "flow" }, { pageTransitionSpeed: 200 },
                { pageTransition: "none" }, { pageTransition: "iris" }]);
        }

        function test_jumpToSetting_data() {
            return [{ tag: "wide", width: 760 }, { tag: "compact", width: 390 }];
        }

        function test_jumpToSetting(data) {
            const view = createTemporaryObject(settingsPage, host, { width: data.width, query: "popup duration" });
            verify(view);
            const pane = findItem(view, item => item instanceof Settings.SettingsContentPane);
            verify(pane);
            compare(pane.contentY, 0);
            view.armReset();
            view.jumpToSetting("toastTtlMs");
            compare(view.currentTab, "notifications");
            compare(view.query, "");
            compare(view.resetArmed, false);

            const row = rowIn(view, "toastTtlMs");
            compare(view.highlightRowId, "toastTtlMs");
            compare(row.isHighlighted, true);
            tryCompare(view, "pendingScrollRow", "");
            verify(pane.contentY > 0);
            const top = row.mapToItem(pane, 0, 0).y;
            verify(top >= 0 && top + row.height <= pane.height,
                   "The target row must fit inside the scrolled viewport");
            tryCompare(row, "isHighlighted", false);
        }

        function test_rowClickPatchesPage() {
            const patches = [];
            Backend.invokeHook = function(id, command, args) {
                if (command === "settings_patch") {
                    const patch = JSON.parse(args).patch;
                    patches.push(patch);
                    Qt.callLater(() => Backend.result(id, true, JSON.stringify(patch)));
                }
            };
            const view = createTemporaryObject(settingsPage, host, { settings: { stealth: false } });
            verify(view);
            const row = rowIn(view, "stealth");
            const toggle = findItem(row, item => item instanceof Settings.SettingsSwitch);
            verify(toggle);
            compare(toggle.checked, false);
            verify(waitForRendering(toggle));
            mouseClick(toggle);
            compare(patches, [{ stealth: true }]);
            tryCompare(toggle, "checked", true);
            compare(view.settings.stealth, true);
        }

        function test_sectionResetKeepsOtherSettings() {
            const patches = [];
            Backend.invokeHook = function(id, command, args) {
                if (command === "settings_defaults") {
                    Qt.callLater(() => Backend.result(id, true, JSON.stringify({ stealth: false, dnd: false })));
                } else if (command === "settings_patch") {
                    const patch = JSON.parse(args).patch;
                    patches.push(patch);
                    Qt.callLater(() => Backend.result(id, true, JSON.stringify({ stealth: patch.stealth, dnd: true })));
                }
            };
            const view = createTemporaryObject(settingsPage, host, { settings: { stealth: true, dnd: true } });
            verify(view);
            const reset = findItem(view, item => item instanceof Settings.SettingsButton && item.text === "Reset section");
            verify(reset);
            reset.clicked();
            tryCompare(view, "resetReady", true);
            const confirm = findItem(view, item => item instanceof Settings.SettingsButton && item.text === "Confirm");
            verify(confirm);
            confirm.clicked();
            tryCompare(view, "resetBusy", false);
            compare(patches, [{ stealth: false }]);
            compare(view.settings, { stealth: false, dnd: true });
        }
    }
}
