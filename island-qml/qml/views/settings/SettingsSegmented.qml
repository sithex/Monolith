pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

// Segmented control matching .segmented in surface.css
Rectangle {
    id: root

    property string value: ""
    property var options: [] // [{ value: string, label: string }]
    property bool controlEnabled: true
    property bool cssButtonMetrics: false // Settings: use CSS padding/border and hinted glyph advances

    signal selected(string nextValue)

    implicitWidth: row.implicitWidth + 4
    implicitHeight: 30
    radius: 10
    color: Theme.v_fill
    opacity: controlEnabled ? 1.0 : 0.4

    RowLayout {
        id: row
        anchors.fill: parent
        anchors.margins: 2
        spacing: 2

        Repeater {
            model: root.options

            delegate: Rectangle {
                id: segBtn
                required property var modelData
                readonly property bool isSelected: segBtn.modelData.value === root.value
                // surface.css:259 gives 10px horizontal padding per side;
                // controls.css:7 adds a 1px border. Use the glyph advance,
                // not Text.implicitWidth (which includes ink overhang).
                Layout.preferredWidth: root.cssButtonMetrics ? buttonText.advanceWidth + 22 : segText.implicitWidth + 20
                Layout.fillHeight: true
                radius: root.cssButtonMetrics ? 10 : 8
                color: isSelected ? Theme.v_fill_hi : (segMouse.containsMouse && root.controlEnabled ? Theme.v_hover : "transparent")

                Text {
                    id: segText
                    anchors.centerIn: parent
                    text: segBtn.modelData.label || ""
                    color: segBtn.isSelected ? Theme.text : Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 13
                    font.hintingPreference: root.cssButtonMetrics ? Font.PreferFullHinting : Font.PreferDefaultHinting
                }

                TextMetrics {
                    id: buttonText
                    text: segText.text
                    font: segText.font
                }

                MouseArea {
                    id: segMouse
                    anchors.fill: parent
                    enabled: root.controlEnabled
                    hoverEnabled: true
                    cursorShape: root.controlEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: {
                        if (segBtn.modelData.value !== root.value) {
                            root.selected(segBtn.modelData.value);
                        }
                    }
                }
            }
        }
    }
}
