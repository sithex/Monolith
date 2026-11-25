import QtQuick
import com.monolith.island 1.0

// fs-sm text (11px) used by every Live/Usage row; `hint` = --ui-text-hint, `tabular` = tabular-nums.
P8Text {
    property bool hint: false
    font.pixelSize: 11
    color: hint ? Theme.text_hint : Theme.text
    font.features: ({ "tnum": 1 })
}
