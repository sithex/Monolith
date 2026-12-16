import QtQuick
import com.monolith.island 1.0

// TEMPORARY stand-in for Lane U's P8ProviderIcon (same API: provider, size). The controller swaps the one
// reference in P8LiveCards.qml; accepts 'claude' | 'codex' | 'antigravity' | 'openrouter' | 'other'.
Rectangle {
    id: root
    property string provider: "other"
    property real size: 12
    readonly property color brand: provider === "claude" ? "#d97757" : provider === "codex" ? "#7b93f0"
        : provider === "antigravity" ? "#6fc3a6" : provider === "openrouter" ? "#9a8cf0" : Qt.alpha(Theme.text, .6)
    implicitWidth: size
    implicitHeight: size
    width: size
    height: size
    radius: size / 2
    color: Qt.alpha(brand, .22)
    border.width: 1
    border.color: brand
    Rectangle { anchors.centerIn: parent; width: parent.width * .36; height: width; radius: width / 2; color: root.brand }
}
