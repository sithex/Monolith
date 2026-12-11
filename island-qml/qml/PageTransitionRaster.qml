pragma ComponentBehavior: Bound
import QtQuick

ShaderEffect {
    id: root
    objectName: "pageTransitionRaster"
    required property Item page
    required property Item stage
    property var source
    readonly property rect pageRect: Qt.rect(page.x, page.y, page.width, page.height)
    readonly property vector2d stageSize: Qt.vector2d(Math.max(1, stage.width), Math.max(1, stage.height))
    readonly property real progress: stage.transitionProgress
    readonly property int mode: stage.revealMode
    readonly property int direction: stage.transitionDirection
    readonly property bool exiting: page === stage.outgoingPage

    fragmentShader: "page-reveal.frag.qsb"
}
