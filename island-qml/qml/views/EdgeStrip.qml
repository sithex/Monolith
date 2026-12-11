import QtQuick

// Invisible, input-only strip on the screen's top edge, centred on the notch. While armed (a fullscreen
// window has focus and the island is closed) a pointer that stays inside it for `dwellMs` emits `opened`.
// Nothing is painted and no timer runs unless the pointer is inside.
Item {
    id: root

    property bool armed: false
    property real stripX: 0
    property real stripW: 0
    property real stripH: 2
    property int dwellMs: 250
    readonly property bool hovered: hover.hovered
    signal opened

    visible: armed
    x: stripX
    y: 0
    width: stripW
    height: stripH

    HoverHandler {
        id: hover
        enabled: root.armed
    }

    Timer {
        interval: root.dwellMs
        repeat: false
        running: root.armed && hover.hovered
        onTriggered: root.opened()
    }
}
