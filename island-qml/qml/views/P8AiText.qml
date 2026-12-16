import QtQuick
import com.monolith.island 1.0

// Usage-page text: P8Text plus a `dim` tone (the concept's textMuted, one step below `muted`).
// `num` = tabular monospace figures for right-aligned numbers.
P8Text {
    property bool dim: false
    property bool num: false
    color: dim ? Qt.alpha(Theme.text, .5) : (muted ? Theme.text_secondary : Theme.text)
    mono: num
}
