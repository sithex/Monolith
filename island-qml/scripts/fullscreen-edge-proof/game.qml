import QtQuick
import QtQuick.Window

// Stand-in for a fullscreen game: a plain fullscreen window that logs focus changes.
Window {
    visible: true
    visibility: Window.FullScreen
    title: "fsedge-game"
    color: "#203040"
    onActiveChanged: console.log("GAME_ACTIVE", active)
    Component.onCompleted: console.log("GAME_READY")
    Rectangle { anchors.centerIn: parent; width: 300; height: 120; color: "#c04040" }
}
