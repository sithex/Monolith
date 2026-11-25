import QtQuick
import com.monolith.island 1.0

Text {
    property bool muted: false
    color: muted ? Theme.text_secondary : Theme.text
    font.family: Theme.font_family
    font.pixelSize: 13
    textFormat: Text.PlainText
}
