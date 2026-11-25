pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

ColumnLayout {
    id: root

    property var rules: []
    property var seenApps: []
    property string globalSound: ""
    property Item anchorRoot: null

    signal saveRules(var nextRules)

    spacing: 8

    property string appDraft: ""
    property string errorText: ""

    readonly property var urgencyOptions: [
        { value: "app", label: "As the app sends" },
        { value: "low", label: "Low" },
        { value: "normal", label: "Normal" },
        { value: "critical", label: "Critical" }
    ]

    function normalizeName(s) {
        return String(s || "").trim().toLowerCase();
    }

    function appNameError(name) {
        let trimmed = String(name || "").trim();
        if (!trimmed) return "Enter an app name";
        if (trimmed.length > 256) return "At most 256 characters";
        let norm = normalizeName(trimmed);
        let list = Array.isArray(rules) ? rules : [];
        for (let i = 0; i < list.length; ++i) {
            if (normalizeName(list[i].app) === norm) {
                return "A rule for \"" + list[i].app + "\" already exists";
            }
        }
        return "";
    }

    function matchingSuggestions() {
        let out = [];
        let seen = {};
        let list = Array.isArray(rules) ? rules : [];
        for (let i = 0; i < list.length; ++i) {
            seen[normalizeName(list[i].app)] = true;
        }
        let q = normalizeName(appDraft);
        let apps = Array.isArray(seenApps) ? seenApps : [];
        for (let j = 0; j < apps.length; ++j) {
            let a = String(apps[j] || "").trim();
            let na = normalizeName(a);
            if (!a || seen[na]) continue;
            seen[na] = true;
            if (!q || na.indexOf(q) >= 0) out.push(a);
            if (out.length >= 8) break;
        }
        return out;
    }

    function cloneRules() {
        let list = Array.isArray(rules) ? rules : [];
        let out = [];
        for (let i = 0; i < list.length; ++i) {
            let r = list[i];
            out.push({
                app: r.app,
                popup: r.popup !== false,
                sound: r.sound !== false,
                soundId: r.soundId || "",
                urgency: r.urgency || "app"
            });
        }
        return out;
    }

    function updateRuleField(appName, patchObj) {
        let next = cloneRules();
        for (let i = 0; i < next.length; ++i) {
            if (next[i].app === appName) {
                let keys = Object.keys(patchObj);
                for (let k = 0; k < keys.length; ++k) {
                    next[i][keys[k]] = patchObj[keys[k]];
                }
                break;
            }
        }
        root.errorText = "";
        root.saveRules(next);
    }

    function removeRuleFor(appName) {
        let next = [];
        let list = cloneRules();
        for (let i = 0; i < list.length; ++i) {
            if (list[i].app !== appName) next.push(list[i]);
        }
        root.errorText = "";
        root.saveRules(next);
    }

    function addRuleFor(appName) {
        let err = appNameError(appName);
        if (err) {
            root.errorText = err;
            return;
        }
        let next = cloneRules();
        next.push({
            app: String(appName).trim(),
            popup: true,
            sound: true,
            soundId: "",
            urgency: "app"
        });
        root.appDraft = "";
        root.errorText = "";
        root.saveRules(next);
    }

    Repeater {
        model: Array.isArray(root.rules) ? root.rules : []

        Rectangle {
            id: ruleCard
            required property var modelData
            Layout.fillWidth: true
            implicitHeight: ruleCol.implicitHeight + 14
            radius: 10
            color: Theme.v_fill
            border.width: 1
            border.color: Theme.v_stroke

            ColumnLayout {
                id: ruleCol
                anchors.fill: parent
                anchors.margins: 8
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        text: ruleCard.modelData.app
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Row {
                        spacing: 4
                        SettingsSwitch {
                            small: true
                            checked: ruleCard.modelData.popup !== false
                            onToggled: function(val) {
                                root.updateRuleField(ruleCard.modelData.app, { popup: val });
                            }
                        }
                        Text {
                            text: "Popup"
                            color: Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 11
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    Row {
                        spacing: 4
                        SettingsSwitch {
                            small: true
                            checked: ruleCard.modelData.sound !== false
                            onToggled: function(val) {
                                root.updateRuleField(ruleCard.modelData.app, { sound: val });
                            }
                        }
                        Text {
                            text: "Sound"
                            color: Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 11
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    SettingsButton {
                        text: "✕"
                        variant: "quiet"
                        onClicked: root.removeRuleFor(ruleCard.modelData.app)
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    SettingsSoundPicker {
                        Layout.fillWidth: true
                        value: ruleCard.modelData.soundId || ""
                        emptyLabel: "Same as global"
                        previewId: (ruleCard.modelData.soundId && ruleCard.modelData.soundId !== "")
                            ? ruleCard.modelData.soundId
                            : (root.globalSound || "message-new-instant")
                        disabled: ruleCard.modelData.sound === false
                        anchorRoot: root.anchorRoot
                        onChangeSound: function(sid) {
                            root.updateRuleField(ruleCard.modelData.app, { soundId: sid });
                        }
                    }

                    SettingsDropdown {
                        Layout.preferredWidth: 118
                        value: ruleCard.modelData.urgency || "app"
                        options: root.urgencyOptions
                        onSelected: function(urg) {
                            root.updateRuleField(ruleCard.modelData.app, { urgency: urg });
                        }
                    }
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 6

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 28
            radius: 8
            color: Qt.rgba(Qt.color(Theme.background).r, Qt.color(Theme.background).g, Qt.color(Theme.background).b, 0.55)
            border.width: 1
            border.color: appInput.activeFocus ? Theme.accent : Theme.v_stroke_hi

            TextInput {
                id: appInput
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                verticalAlignment: TextInput.AlignVCenter
                text: root.appDraft
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: 12
                onTextEdited: {
                    root.appDraft = text;
                    root.errorText = "";
                }
                Keys.onReturnPressed: root.addRuleFor(root.appDraft)

                Text {
                    visible: appInput.text === ""
                    text: root.seenApps.length > 0 ? "App name (pick or type)" : "App name, e.g. Discord"
                    color: Theme.text_hint
                    font: appInput.font
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }

        SettingsButton {
            text: "Add"
            variant: "primary"
            controlEnabled: !(root.appDraft.trim() === "" || root.appNameError(root.appDraft) !== "")
            onClicked: root.addRuleFor(root.appDraft)
        }
    }

    Flow {
        visible: root.matchingSuggestions().length > 0
        Layout.fillWidth: true
        spacing: 6

        Repeater {
            model: root.matchingSuggestions()
            SettingsButton {
                required property string modelData
                text: "+ " + modelData
                variant: "quiet"
                onClicked: root.addRuleFor(modelData)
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
