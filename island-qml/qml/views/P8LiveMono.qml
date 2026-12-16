import QtQuick
import QtQuick.Controls.Basic
import com.monolith.island 1.0

// Mono figure / label with tabular numbers. `tip` (hover) explains a missing value; `dim` = one step below muted.
P8Text {
    id: root
    property string tip: ""
    property bool dim: false
    font.family: Theme.mono_family
    font.pixelSize: 12
    font.features: ({ "tnum": 1 })
    color: dim ? Qt.alpha(Theme.text, .5) : (muted ? Theme.text_secondary : Theme.text)
    HoverHandler { id: hover; enabled: root.tip !== "" }
    ToolTip.visible: hover.hovered && root.tip !== ""
    ToolTip.text: root.tip
    ToolTip.delay: 400
}
