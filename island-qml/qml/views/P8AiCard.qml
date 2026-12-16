import QtQuick
import com.monolith.island 1.0

// Usage-page card: darker than the plain P8Card, 1 px hairline, 12 px radius, 16 px padding.
// Colours are Theme tokens with adjusted alpha.
P8Card {
    radius: 12
    pad: 16
    bodySpacing: 10
    color: Theme.is_light ? Qt.alpha(Theme.text, .035) : Qt.alpha(Theme.background, .38)
    border.width: 1
    border.color: Theme.is_light ? Qt.alpha(Theme.text, .12) : Qt.alpha(Theme.text, .09)
}
