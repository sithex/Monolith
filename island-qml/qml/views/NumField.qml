pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// .ac-number: right-aligned numeric input committing on Enter / blur, clamped to min..max.
Row {
    id: root
    property real value: 0
    property real min: 0
    property real max: 100
    property string suffix
    signal commit(real value)
    spacing: 6
    function apply() {
        const n = Number(input.text);
        if (input.text.trim() === "" || !isFinite(n)) {
            input.text = String(root.value);
            return;
        }
        const next = Math.max(min, Math.min(max, n));
        input.text = String(next);
        if (next !== value)
            root.commit(next);
    }
    Rectangle {
        width: 84
        height: 28
        radius: 10
        color: Theme.v_fill
        border.width: 0.5
        border.color: input.activeFocus ? Theme.accent : Theme.v_stroke
        TextInput {
            id: input
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            horizontalAlignment: TextInput.AlignRight
            verticalAlignment: TextInput.AlignVCenter
            text: String(root.value)
            color: Theme.text
            selectionColor: Theme.accent
            font.family: Theme.font_family
            font.pixelSize: 12
            clip: true
            inputMethodHints: Qt.ImhFormattedNumbersOnly
            onAccepted: {
                root.apply();
                focus = false;
            }
            onActiveFocusChanged: if (!activeFocus)
                root.apply()
        }
        Connections {
            target: root
            function onValueChanged() {
                if (!input.activeFocus)
                    input.text = String(root.value);
            }
        }
    }
    Text {
        visible: root.suffix !== ""
        anchors.verticalCenter: parent.verticalCenter
        text: root.suffix
        color: Theme.text_hint
        font.family: Theme.font_family
        font.pixelSize: 12
    }
}
