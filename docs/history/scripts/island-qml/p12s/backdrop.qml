import QtQuick
import QtQuick.Window

Window {
    id: win
    width: 1280
    height: 800
    visible: true
    visibility: Window.FullScreen
    color: "#2c2e3d"
    title: "p12s-backdrop"

    // Non-uniform pattern covering the whole background behind the island so any blur/alpha/damage bug stands out cleanly
    Grid {
        anchors.fill: parent
        columns: 32
        rows: 20
        Repeater {
            model: 640
            Rectangle {
                required property int index
                width: 40
                height: 40
                readonly property int row: Math.floor(index / 32)
                readonly property int col: index % 32
                color: ((row + col) % 2 === 0) ? "#2c2e3d" : "#44517a"
            }
        }
    }
    // High-contrast diagonal stripe bar right where the bottom edge & shadow fall
    Rectangle {
        x: 200; y: 550; width: 880; height: 220
        color: "#88c0d0"
        opacity: 0.45
    }
}
