pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

Item {
    id: root

    property string label: "Shortcut"
    property string value: ""
    property Item anchorRoot: null

    signal saveShortcut(string shortcut)

    implicitWidth: 260
    // settings-controls.css:18 — 4px block padding on either side of the recorder.
    implicitHeight: col.implicitHeight + 8

    property bool recording: false
    property bool typing: false
    property bool busy: false
    property string draft: value
    property string errorText: ""

    onValueChanged: {
        if (!typing) draft = value;
    }

    function qtKeyToName(key, text) {
        if (key === Qt.Key_Escape) return "";
        if (key === Qt.Key_Tab || key === Qt.Key_Backtab) return "Tab";
        if (key === Qt.Key_Backspace) return "Backspace";
        if (key === Qt.Key_Return || key === Qt.Key_Enter) return "Return";
        if (key === Qt.Key_Insert) return "Insert";
        if (key === Qt.Key_Delete) return "Delete";
        if (key === Qt.Key_Pause) return "Pause";
        if (key === Qt.Key_Print) return "Print";
        if (key === Qt.Key_Home) return "Home";
        if (key === Qt.Key_End) return "End";
        if (key === Qt.Key_Left) return "Left";
        if (key === Qt.Key_Up) return "Up";
        if (key === Qt.Key_Right) return "Right";
        if (key === Qt.Key_Down) return "Down";
        if (key === Qt.Key_PageUp) return "PgUp";
        if (key === Qt.Key_PageDown) return "PgDown";
        if (key === Qt.Key_Space) return "Space";
        if (key === Qt.Key_Menu) return "Menu";
        if (key >= Qt.Key_F1 && key <= Qt.Key_F35) {
            return "F" + (key - Qt.Key_F1 + 1);
        }
        if (key >= Qt.Key_A && key <= Qt.Key_Z) {
            return String.fromCharCode(65 + (key - Qt.Key_A));
        }
        if (key >= Qt.Key_0 && key <= Qt.Key_9) {
            return String.fromCharCode(48 + (key - Qt.Key_0));
        }
        if (key === Qt.Key_QuoteLeft) return "`";
        if (key === Qt.Key_Minus) return "-";
        if (key === Qt.Key_Equal) return "=";
        if (key === Qt.Key_BracketLeft) return "[";
        if (key === Qt.Key_BracketRight) return "]";
        if (key === Qt.Key_Backslash) return "\\";
        if (key === Qt.Key_Semicolon) return ";";
        if (key === Qt.Key_Apostrophe) return "'";
        if (key === Qt.Key_Comma) return "";
        if (key === Qt.Key_Period) return ".";
        if (key === Qt.Key_Slash) return "/";
        if (text && /^[\x21-\x7e]$/.test(text) && text !== ",") {
            return text.toUpperCase();
        }
        return "";
    }

    function commit(nextVal) {
        let trimmed = String(nextVal || "").trim();
        let err = modelHelper.shortcutError(trimmed);
        if (err) {
            root.errorText = err;
            return;
        }
        root.errorText = "";
        root.busy = true;
        root.typing = false;
        root.recording = false;
        root.saveShortcut(trimmed);
        root.busy = false;
    }

    SettingsModel { id: modelHelper }

    ColumnLayout {
        id: col
        anchors.fill: parent
        anchors.topMargin: 4
        anchors.bottomMargin: 4
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Rectangle {
                id: captureBox
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                radius: 10
                focus: root.recording
                color: root.recording
                    ? Theme.v_fill_hi
                    : Qt.rgba(Qt.color(Theme.background).r, Qt.color(Theme.background).g, Qt.color(Theme.background).b, 0.55)
                border.width: 1
                border.color: root.recording ? Theme.accent : Theme.v_stroke_hi

                Text {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    text: root.recording ? "Press keys… (Esc cancels)" : (root.value !== "" ? root.value : "Not set")
                    color: root.recording ? Theme.accent : (root.value !== "" ? Theme.text : Theme.text_secondary)
                    font.family: root.value !== "" ? Theme.mono_family : Theme.font_family
                    font.pixelSize: 13
                }

                Keys.onPressed: function(event) {
                    if (!root.recording) return;
                    event.accepted = true;
                    if (event.key === Qt.Key_Escape) {
                        root.recording = false;
                        return;
                    }
                    if (event.key === Qt.Key_Control || event.key === Qt.Key_Shift ||
                        event.key === Qt.Key_Alt || event.key === Qt.Key_Meta ||
                        event.key === Qt.Key_Super_L || event.key === Qt.Key_Super_R) {
                        return;
                    }
                    let mods = [];
                    if (event.modifiers & Qt.MetaModifier) mods.push("Meta");
                    if (event.modifiers & Qt.ControlModifier) mods.push("Ctrl");
                    if (event.modifiers & Qt.AltModifier) mods.push("Alt");
                    if (event.modifiers & Qt.ShiftModifier) mods.push("Shift");
                    let k = root.qtKeyToName(event.key, event.text);
                    if (!k) {
                        root.errorText = "Unsupported key";
                        return;
                    }
                    if (mods.length === 0 && k.length === 1) {
                        root.errorText = "Add a modifier, e.g. Meta+" + k;
                        return;
                    }
                    let combo = mods.concat([k]).join("+");
                    root.draft = combo;
                    root.commit(combo);
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.typing = false;
                        root.recording = !root.recording;
                        if (root.recording) captureBox.forceActiveFocus();
                    }
                }
            }

            SettingsButton {
                visible: root.value !== ""
                text: "Clear"
                variant: "quiet"
                controlEnabled: !root.busy
                onClicked: root.commit("")
            }

            SettingsButton {
                text: root.typing ? "Close" : "Type it"
                variant: "quiet"
                controlEnabled: !root.busy
                onClicked: {
                    root.recording = false;
                    root.errorText = "";
                    if (!root.typing) root.draft = root.value;
                    root.typing = !root.typing;
                }
            }
        }

        RowLayout {
            visible: root.typing
            Layout.fillWidth: true
            spacing: 6

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                radius: 10
                color: Qt.rgba(Qt.color(Theme.background).r, Qt.color(Theme.background).g, Qt.color(Theme.background).b, 0.55)
                border.width: 1
                border.color: typeInput.activeFocus ? Theme.accent : Theme.v_stroke_hi

                TextInput {
                    id: typeInput
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    verticalAlignment: TextInput.AlignVCenter
                    text: root.draft
                    color: Theme.text
                    font.family: Theme.mono_family
                    font.pixelSize: 12
                    onTextEdited: {
                        root.draft = text;
                        root.errorText = modelHelper.shortcutError(text);
                    }
                    Keys.onReturnPressed: root.commit(root.draft)

                    Text {
                        visible: typeInput.text === ""
                        text: "e.g. Meta+` or Ctrl+Alt+Space"
                        color: Theme.text_hint
                        font: typeInput.font
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }

            SettingsButton {
                text: "Save"
                variant: "primary"
                controlEnabled: !(root.busy || modelHelper.shortcutError(root.draft) !== "")
                onClicked: root.commit(root.draft)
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
}
