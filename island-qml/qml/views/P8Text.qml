import QtQuick
import com.monolith.island 1.0

Text {
    property bool muted: false
    property bool mono: false // numbers and model ids in the terminal face
    color: muted ? Theme.text_secondary : Theme.text
    font.family: mono ? Theme.mono_family : Theme.font_family
    font.pixelSize: 13
    textFormat: Text.PlainText
}
