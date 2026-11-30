pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

// NumberStepper matching island-tauri/ui/island/components/NumberStepper.tsx
RowLayout {
    id: root

    property real value: 0
    property real minimumValue: 0
    property real maximumValue: 100
    property real stepSize: 1
    property string unit: ""
    property bool controlEnabled: true

    signal committed(real val, bool isFinal)

    spacing: 4
    opacity: controlEnabled ? 1.0 : 0.4

    property string draftText: String(Math.round(value))
    property bool editing: false

    onValueChanged: {
        if (!editing) {
            draftText = String(Math.round(value));
        }
    }

    function clampAndCommit(raw, isFinal) {
        const n = Number(raw);
        if (!isFinite(n)) {
            draftText = String(Math.round(value));
            return;
        }
        const snapped = Math.max(minimumValue, Math.min(maximumValue, Math.round(n / stepSize) * stepSize));
        draftText = String(Math.round(snapped));
        committed(snapped, isFinal);
    }

    Rectangle {
        Layout.preferredWidth: 28
        Layout.preferredHeight: 28
        radius: 6
        color: decMouse.containsMouse && root.controlEnabled && root.value > root.minimumValue ? Theme.v_hover : Theme.v_fill_hi
        opacity: (root.value <= root.minimumValue) ? 0.4 : 1.0

        Text {
            anchors.centerIn: parent
            text: "\u2212"
            color: Theme.text
            font.family: Theme.font_family
            font.pixelSize: 15
        }

        MouseArea {
            id: decMouse
            anchors.fill: parent
            enabled: root.controlEnabled && root.value > root.minimumValue
            hoverEnabled: true
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.clampAndCommit(root.value - root.stepSize, true)
        }
    }

    Rectangle {
        // controls.css:54: 8ch of the 13px UI mono, border-box.
        Layout.preferredWidth: Math.round(monoMetrics.advanceWidth) * 8
        TextMetrics { id: monoMetrics; text: "0"; font.family: Theme.mono_family; font.pixelSize: 13 }
        Layout.preferredHeight: 28
        radius: 6
        color: Theme.v_fill
        border.width: 1
        border.color: numInput.activeFocus ? Theme.accent : Theme.v_stroke_hi

        TextInput {
            id: numInput
            anchors.fill: parent
            anchors.leftMargin: 6
            anchors.rightMargin: 6
            verticalAlignment: TextInput.AlignVCenter
            horizontalAlignment: TextInput.AlignRight
            enabled: root.controlEnabled
            color: Theme.text
            font.family: Theme.mono_family
            font.pixelSize: 13
            selectByMouse: true
            text: root.draftText
            validator: IntValidator {
                bottom: Math.round(root.minimumValue)
                top: Math.round(root.maximumValue)
            }
            onActiveFocusChanged: {
                root.editing = activeFocus;
                if (!activeFocus) {
                    root.clampAndCommit(text, true);
                }
            }
            onAccepted: {
                root.clampAndCommit(text, true);
                focus = false;
            }
        }
    }

    Rectangle {
        Layout.preferredWidth: 28
        Layout.preferredHeight: 28
        radius: 6
        color: incMouse.containsMouse && root.controlEnabled && root.value < root.maximumValue ? Theme.v_hover : Theme.v_fill_hi
        opacity: (root.value >= root.maximumValue) ? 0.4 : 1.0

        Text {
            anchors.centerIn: parent
            text: "+"
            color: Theme.text
            font.family: Theme.font_family
            font.pixelSize: 15
        }

        MouseArea {
            id: incMouse
            anchors.fill: parent
            enabled: root.controlEnabled && root.value < root.maximumValue
            hoverEnabled: true
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.clampAndCommit(root.value + root.stepSize, true)
        }
    }

    Text {
        visible: root.unit !== ""
        text: root.unit.trim()
        color: Theme.text_secondary
        font.family: Theme.font_family
        font.pixelSize: 13
        Layout.preferredWidth: 49 // 7ch of the 13px tabular UI font (controls.css:61)
    }
}
