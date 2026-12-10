pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import ".." as Views

// Miniature island, side-button slots, and resize handle.
// LayoutEditor.tsx:104–105; polish.css:16–17.
Rectangle {
    id: stageHost
    required property Views.LayoutEditor view
    readonly property alias preview: stageBox
    objectName: "le-host"
    Layout.fillWidth: true
    Layout.topMargin: 6
    Layout.preferredHeight: stageHost.view.frozenStageH > 0 ? stageHost.view.frozenStageH : Math.ceil(stageBox.stageH * stageBox.stageScale)
    radius: 16
    color: Qt.rgba(0, 0, 0, 0.25)
    border.width: 0.5
    border.color: Theme.v_stroke_hi
    clip: true

    onWidthChanged: stageHost.view.refreshGeometry()

    Item {
        id: stageBox
        property real stageW: 560
        property real stageH: 380
        property real stageScale: 0.45
        property var islandRect: ({ x: 100, y: 39, width: 360, height: 280 })

        width: stageW
        height: stageH
        transformOrigin: Item.TopLeft
        scale: stageScale
        x: Math.max(0, (stageHost.width - stageW * stageScale) / 2)
        y: 0

        // Panel bar + Notch strip (.le-panel + .le-notch)
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 22
            color: Qt.alpha(Theme.text, 0.04)

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                width: 144
                height: 22
                color: "#000000"
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 18
                    radius: 9
                    color: "#000000"
                }
            }
        }

        // Miniature Island
        Rectangle {
            x: stageBox.islandRect.x
            y: stageBox.islandRect.y
            width: stageBox.islandRect.width
            height: stageBox.islandRect.height
            radius: Math.min(28, Math.round(height * 0.34))
            color: Theme.background
            border.width: 1
            border.color: Theme.v_stroke_hi

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    Layout.leftMargin: 18
                    Layout.rightMargin: 18
                    spacing: 10
                    Text { text: "12:43"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 14; font.weight: Font.DemiBold }
                    Text { text: "Hermes"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 13 }
                    Item { Layout.fillWidth: true }
                    Text { text: "\u2212"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 18 }
                }

                RowLayout {
                    Layout.leftMargin: 18
                    Layout.rightMargin: 18
                    Layout.topMargin: 4
                    Layout.bottomMargin: 10
                    spacing: 8
                    IslandIcon { name: "terminal"; size: 16; tintColor: Theme.accent }
                    Text { text: "Hermes"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 16; font.weight: Font.Bold }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.leftMargin: 14
                    Layout.rightMargin: 14
                    Layout.bottomMargin: 14
                    radius: 14
                    color: Qt.alpha(Theme.text, 0.035)

                    Column {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 6
                        Repeater {
                            model: ["hermes › what shall we build today?", "◆ reading SPEC.md …", "✓ 3 files changed"]
                            Text {
                                required property string modelData
                                required property int index
                                text: modelData
                                color: Theme.text_secondary
                                opacity: 1.0 - index * 0.12
                                font.family: Theme.mono_family
                                font.pixelSize: 13
                            }
                        }
                        Row {
                            spacing: 4
                            Text {
                                text: "hermes ›"
                                color: Theme.text_secondary
                                font.family: Theme.mono_family
                                font.pixelSize: 13
                            }
                            Rectangle {
                                width: 8
                                height: 15
                                anchors.verticalCenter: parent.verticalCenter
                                color: Theme.accent
                            }
                        }
                    }
                }
            }
        }

        // Empty slots (+)
        Repeater {
            model: (stageHost.view.geometry && Array.isArray(stageHost.view.geometry.emptySlots)) ? stageHost.view.geometry.emptySlots : []
            Rectangle {
                id: slotRect
                required property var modelData
                x: modelData.rect.x
                y: modelData.rect.y
                width: modelData.rect.width
                height: modelData.rect.height
                radius: width / 2
                transformOrigin: Item.Center
                scale: Math.max(1, 26 / Math.max(1, width * stageBox.stageScale))
                color: addArea.containsMouse ? Theme.v_hover : "transparent"
                border.width: 1.5
                border.color: Theme.accent

                Text {
                    anchors.centerIn: parent
                    text: "+"
                    color: Theme.accent
                    font.family: Theme.font_family
                    font.pixelSize: Math.max(14, Math.round(parent.height * 0.55))
                    font.weight: Font.Bold
                }

                MouseArea {
                    id: addArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        let bid = "button-" + Math.random().toString(16).slice(2, 10) + Date.now().toString(36);
                        stageHost.view.sendOp({
                            type: "add",
                            button: {
                                id: bid,
                                side: slotRect.modelData.side,
                                slot: slotRect.modelData.slot,
                                action: { type: "appGrid" },
                                label: null
                            }
                        }, function() {
                            stageHost.view.selectedId = bid;
                        });
                    }
                }
            }
        }

        // Placed buttons
        Repeater {
            model: (stageHost.view.geometry && Array.isArray(stageHost.view.geometry.buttons)) ? stageHost.view.geometry.buttons : []
            Rectangle {
                id: btnRect
                required property var modelData
                readonly property var btnModel: {
                    let btns = (stageHost.view.layout && Array.isArray(stageHost.view.layout.buttons)) ? stageHost.view.layout.buttons : [];
                    for (let i = 0; i < btns.length; ++i) {
                        if (btns[i].id === modelData.id) return btns[i];
                    }
                    return null;
                }
                readonly property bool chosen: stageHost.view.selectedId === modelData.id

                x: modelData.rect.x
                y: modelData.rect.y
                width: modelData.rect.width
                height: modelData.rect.height
                radius: width / 2
                transformOrigin: Item.Center
                scale: Math.max(1, 26 / Math.max(1, width * stageBox.stageScale))
                color: chosen ? Theme.accent : Theme.background
                border.width: chosen ? 2 : 0.75
                border.color: chosen ? Theme.accent : Theme.v_stroke_hi

                IslandIcon {
                    anchors.centerIn: parent
                    name: btnRect.btnModel ? stageHost.view.actionIconFor(btnRect.btnModel.action) : "spark"
                    size: Math.max(14, Math.round(parent.width * 0.54))
                    tintColor: btnRect.chosen ? Theme.background : Theme.text
                }

                MouseArea {
                    id: btnMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        stageHost.view.selectedId = (stageHost.view.selectedId === btnRect.modelData.id) ? "" : btnRect.modelData.id;
                    }
                }

                Views.InstantTooltip {
                    target: btnRect
                    text: btnRect.btnModel ? (btnRect.btnModel.label || stageHost.view.actionLabelFor(btnRect.btnModel.action)) : ""
                    shown: btnMouse.containsMouse && !btnMouse.pressed
                }
            }
        }
    }

    // Corner resize handle
    Rectangle {
        id: resizeHandle
        visible: Boolean(stageHost.view.geometry)
        width: 26
        height: 26
        radius: 13
        color: resizeArea.containsMouse || resizeArea.pressed ? Qt.alpha(Theme.accent, 0.32) : Qt.alpha(Theme.accent, 0.2)
        border.width: 1.5
        border.color: Theme.accent
        x: Math.max(4, Math.min(stageHost.width - width - 4, stageBox.x + (stageBox.islandRect.x + stageBox.islandRect.width) * stageBox.stageScale - width / 2))
        y: Math.max(4, Math.min(stageHost.height - height - 4, (stageBox.islandRect.y + stageBox.islandRect.height) * stageBox.stageScale - height / 2))

        IslandIcon {
            anchors.centerIn: parent
            name: "resize"
            size: 13
            tintColor: Theme.accent
        }

        MouseArea {
            id: resizeArea
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.SizeFDiagCursor
            property bool resizing: false
            property real startHostX: 0
            property real startHostY: 0
            property var startSize: ({ width: 520, maxHeight: 640 })

            function commitResize() {
                if (!resizing) return;
                resizing = false;
                let finalSize = stageHost.view.draftSize;
                stageHost.view.frozenScale = -1;
                stageHost.view.frozenStageH = -1;
                stageHost.view.draftSize = null;
                if (!finalSize) {
                    stageHost.view.refreshGeometry();
                    return;
                }
                let saved = stageHost.view.savedSize();
                if (finalSize.width !== saved.width || finalSize.maxHeight !== saved.maxHeight || !stageHost.view.layout.preset || stageHost.view.layout.preset.type !== "custom") {
                    stageHost.view.sendOp({
                        type: "preset",
                        preset: { type: "custom", width: finalSize.width, maxHeight: finalSize.maxHeight }
                    });
                }
            }

            onPressed: function(mouse) {
                let pt = resizeArea.mapToItem(stageHost, mouse.x, mouse.y);
                startHostX = pt.x;
                startHostY = pt.y;
                startSize = stageHost.view.savedSize();
                stageHost.view.frozenScale = Math.max(0.15, stageBox.stageScale);
                stageHost.view.frozenStageH = stageHost.height;
                resizing = true;
            }
            onPositionChanged: function(mouse) {
                if (!resizing) return;
                let pt = resizeArea.mapToItem(stageHost, mouse.x, mouse.y);
                let sc = stageHost.view.frozenScale > 0 ? stageHost.view.frozenScale : Math.max(0.15, stageBox.stageScale);
                let dw = 2 * (pt.x - startHostX) / sc;
                let dh = (pt.y - startHostY) / sc;
                stageHost.view.draftSize = {
                    width: stageHost.view.snap(startSize.width + dw, 300, 1800),
                    maxHeight: stageHost.view.snap(startSize.maxHeight + dh, 240, 1280)
                };
            }
            onReleased: commitResize()
            onCanceled: commitResize()
        }

        Views.InstantTooltip {
            target: resizeHandle
            text: "Drag to resize"
            shown: resizeArea.containsMouse && !resizeArea.pressed && !resizeArea.resizing
        }
    }

    // Live size pill during resize drag
    Rectangle {
        visible: stageHost.view.draftSize !== null
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: 10
        anchors.bottomMargin: 10
        width: badgeTxt.implicitWidth + 16
        height: 22
        radius: 11
        color: Theme.background
        border.width: 1
        border.color: Theme.accent

        Text {
            id: badgeTxt
            anchors.centerIn: parent
            text: stageHost.view.draftSize ? (stageHost.view.draftSize.width + " × " + stageHost.view.draftSize.maxHeight) : ""
            color: Theme.text
            font.family: Theme.mono_family
            font.pixelSize: 11
        }
    }
}
