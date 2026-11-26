pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Shortcut recorder (shortcut-keys.ts chordFromKey): click, press a chord, get KDE/QKeySequence text
// (`Ctrl+Alt+K`, `F8`). Esc cancels, Backspace/Delete clears. Modifier order Meta, Ctrl, Alt, Shift;
// a shifted symbol is written without Shift; plain keys need Meta/Ctrl/Alt except F-keys, Print, Pause.
// Look (ShortcutRecorder.tsx, settings-controls.css:18-34, AutoclickerApp: content-sized, right aligned):
// a 30px mono key chip, then "Clear" (when set) and "Type it" links; the typed form swaps the chip for a field.
Item {
    id: root
    property string value
    property bool locked: false
    property bool recording: false
    property bool typing: false
    property string hint
    signal saved(string chord)

    implicitWidth: line.implicitWidth
    implicitHeight: 38
    activeFocusOnTab: true

    readonly property var named: ({ [Qt.Key_Space]: "Space", [Qt.Key_Return]: "Return", [Qt.Key_Enter]: "Return", [Qt.Key_Tab]: "Tab", [Qt.Key_Home]: "Home", [Qt.Key_End]: "End", [Qt.Key_PageUp]: "PgUp", [Qt.Key_PageDown]: "PgDown", [Qt.Key_Left]: "Left", [Qt.Key_Up]: "Up", [Qt.Key_Right]: "Right", [Qt.Key_Down]: "Down", [Qt.Key_Print]: "Print", [Qt.Key_Pause]: "Pause", [Qt.Key_Menu]: "Menu", [Qt.Key_Insert]: "Ins", [Qt.Key_Delete]: "Del", [Qt.Key_Backspace]: "Backspace" })
    readonly property var modifierKeys: [Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta, Qt.Key_Super_L, Qt.Key_Super_R, Qt.Key_AltGr, Qt.Key_CapsLock, Qt.Key_NumLock, Qt.Key_ScrollLock, Qt.Key_Hyper_L, Qt.Key_Hyper_R]

    // Pure: key event → { kind: modifier|cancel|clear|invalid|chord, text, reason }.
    function chordFrom(key, modifiers) {
        const meta = (modifiers & Qt.MetaModifier) !== 0, ctrl = (modifiers & Qt.ControlModifier) !== 0;
        const alt = (modifiers & Qt.AltModifier) !== 0, shift = (modifiers & Qt.ShiftModifier) !== 0;
        if (modifierKeys.indexOf(key) >= 0)
            return { kind: "modifier" };
        const anyMod = meta || ctrl || alt || shift;
        if (!anyMod && key === Qt.Key_Escape)
            return { kind: "cancel" };
        if (!anyMod && (key === Qt.Key_Backspace || key === Qt.Key_Delete))
            return { kind: "clear" };
        let name = named[key] || "";
        if (name === "" && key >= Qt.Key_F1 && key <= Qt.Key_F35)
            name = "F" + (key - Qt.Key_F1 + 1);
        if (name === "" && key >= 0x21 && key <= 0x7e)
            name = String.fromCharCode(key);
        if (name === "")
            return { kind: "invalid", reason: "That key can't be used in a KDE shortcut" };
        if (name === ",")
            return { kind: "invalid", reason: "Comma can't be bound (KDE uses it to separate shortcuts)" };
        const symbol = name.length === 1 && !/[A-Z0-9]/.test(name);
        const useShift = shift && !symbol;
        const plain = !meta && !ctrl && !alt;
        if (plain && !/^F\d+$/.test(name) && ["Print", "Pause", "Menu", "Ins"].indexOf(name) < 0)
            return { kind: "invalid", reason: "Add Meta, Ctrl or Alt (only F-keys, Print and Pause work alone)" };
        const parts = [];
        if (meta)
            parts.push("Meta");
        if (ctrl)
            parts.push("Ctrl");
        if (alt)
            parts.push("Alt");
        if (useShift)
            parts.push("Shift");
        parts.push(name);
        return { kind: "chord", text: parts.join("+") };
    }

    function commitTyped() {
        const t = field.text.trim();
        typing = false;
        if (t !== value)
            saved(t);
    }

    Row {
        id: line
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8
        // .shortcut-keys: 30px, padding 0 10px, .5px v-stroke-hi border, 55 % background, mono 13px
        Rectangle {
            visible: !root.typing
            width: Math.max(30, label.implicitWidth + 20)
            height: 30
            radius: 10
            color: chipArea.containsMouse ? Theme.v_fill_hi : Qt.alpha(Theme.background, 0.55)
            border.width: root.recording ? 1 : 0.5
            border.color: root.recording ? Theme.accent : Theme.v_stroke_hi
            Text {
                id: label
                anchors.verticalCenter: parent.verticalCenter
                x: 10
                text: root.recording ? (root.hint !== "" ? root.hint : "Press keys…") : (root.value !== "" ? root.value : "Not set")
                color: root.recording ? Theme.accent : (root.value !== "" ? Theme.text : Theme.text_secondary)
                font.family: root.value !== "" || root.recording ? Theme.mono_family : Theme.font_family
                font.pixelSize: 13
            }
            MouseArea {
                id: chipArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    root.hint = "";
                    root.recording = !root.recording;
                    root.forceActiveFocus();
                }
            }
        }
        Rectangle {
            visible: root.typing
            width: 160
            height: 30
            radius: 10
            color: Theme.v_fill
            border.width: 0.5
            border.color: Theme.accent
            TextInput {
                id: field
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                maximumLength: 64
                text: root.value
                color: Theme.text
                selectionColor: Theme.accent
                font.family: Theme.mono_family
                font.pixelSize: 13
                onVisibleChanged: if (visible)
                    forceActiveFocus()
                onAccepted: root.commitTyped()
                Keys.onEscapePressed: {
                    root.typing = false;
                    text = root.value;
                }
                onActiveFocusChanged: if (!activeFocus && root.typing)
                    root.commitTyped()
            }
        }
        // button.link: quiet, secondary ink, 13px/1.2, 4px 12px padding, 6px radius
        Repeater {
            model: [{ t: "Clear", show: !root.typing && root.value !== "" && !root.recording }, { t: root.typing ? "Done" : "Type it", show: !root.recording }]
            delegate: Rectangle {
                id: link
                required property var modelData
                visible: modelData.show
                y: (30 - height) / 2
                width: lt.implicitWidth + 24
                height: 25.6
                radius: 6
                color: la.containsMouse ? Theme.v_hover : "transparent"
                scale: la.pressed ? 0.97 : 1
                Text {
                    id: lt
                    anchors.centerIn: parent
                    text: link.modelData.t
                    color: la.containsMouse ? Theme.text : Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 13
                }
                MouseArea {
                    id: la
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (link.modelData.t === "Clear") {
                            root.saved("");
                        } else if (root.typing) {
                            root.commitTyped();
                        } else {
                            root.typing = true;
                            field.text = root.value;
                        }
                    }
                }
            }
        }
    }
    onActiveFocusChanged: if (!activeFocus) {
        recording = false;
        hint = "";
    }
    Keys.onPressed: e => {
        if (!recording)
            return;
        e.accepted = true;
        const c = chordFrom(e.key, e.modifiers);
        if (c.kind === "modifier")
            return;
        if (c.kind === "invalid") {
            hint = c.reason;
            return;
        }
        recording = false;
        hint = "";
        if (c.kind === "cancel")
            return;
        saved(c.kind === "clear" ? "" : c.text);
    }
}
