pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import com.monolith.island 1.0

Item {
    id: rail
    objectName: "settingsSectionRail"

    required property SettingsModel settingsModel
    required property string selectedTab
    required property string activeCard
    required property bool searching
    required property bool pageActive

    property string expandedTab: selectedTab
    property Item hoveredRow: null
    property Item selectedRow: null
    property bool ready: false
    readonly property int duration: Math.round(200 / Math.max(0.5, Math.min(2, Theme.animation_speed / 100)))
    readonly property bool animated: pageActive && visible && !Theme.reduce_motion

    signal sectionClicked(string tab)
    signal cardClicked(string rowId)

    Layout.minimumWidth: 150
    Layout.preferredWidth: 150
    Layout.maximumWidth: 150
    Layout.fillHeight: true
    Layout.alignment: Qt.AlignTop

    Component.onCompleted: {
        ready = true;
        // Rows register before the highlights exist, so sync once here too.
        selectionHighlight.glideTo(selectedRow);
    }
    onSelectedRowChanged: selectionHighlight.glideTo(selectedRow)
    onHoveredRowChanged: if (hoveredRow) hoverHighlight.glideTo(hoveredRow)
    onPageActiveChanged: {
        if (!ready) return;
        if (!pageActive) {
            expandedTab = selectedTab;
            hoveredRow = null;
        }
    }

    component RailAnimation: NumberAnimation {
        duration: rail.duration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
    }

    // The left inset of the viewport preserves the existing 2 px bar overhang.
    Flickable {
        id: viewport
        objectName: "settingsRailViewport"
        x: -2
        width: rail.width + 2
        height: rail.height
        contentWidth: width
        contentHeight: rows.height
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        onContentHeightChanged: {
            const bottom = Math.max(0, contentHeight - height);
            if (contentY > bottom)
                contentY = bottom;
        }

        HoverHandler {
            onHoveredChanged: if (!hovered) rail.hoveredRow = null
        }

        // Animate the move to another row, and follow its actual position while
        // the accordion or the viewport moves underneath it.
        component Highlight: Rectangle {
            id: highlight
            property Item row: null
            property rect startRect
            property real progress: 1
            readonly property rect destination: row
                ? Qt.rect(row.railX, row.railY, row.width, row.height) : startRect

            function glideTo(nextRow) {
                if (row === nextRow)
                    return;
                const start = Qt.rect(x - rows.x, y, width, height);
                glide.stop();
                startRect = start;
                if (nextRow && row && rail.animated) {
                    row = nextRow;
                    progress = 0;
                    glide.start();
                } else {
                    row = nextRow;
                    progress = 1;
                }
            }

            x: rows.x + startRect.x + (destination.x - startRect.x) * progress
            y: startRect.y + (destination.y - startRect.y) * progress
            width: startRect.width + (destination.width - startRect.width) * progress
            height: startRect.height + (destination.height - startRect.height) * progress
            radius: 10

            RailAnimation on progress {
                id: glide
                running: false
                from: 0
                to: 1
            }
            Connections {
                target: rail
                function onAnimatedChanged() {
                    if (!rail.animated && glide.running)
                        glide.complete();
                }
            }
        }

        Column {
            id: rows
            x: 2
            width: rail.width
            spacing: 4

            Highlight {
                objectName: "settingsRailHover"
                // Keep both moving fills outside the positioner's layout.
                parent: viewport.contentItem
                z: -2
                color: Theme.v_hover
                opacity: rail.hoveredRow && (rail.searching || rail.hoveredRow !== rail.selectedRow) ? 1 : 0
                Behavior on opacity { enabled: rail.animated; RailAnimation {} }
                id: hoverHighlight
            }

            Highlight {
                id: selectionHighlight
                objectName: "settingsRailSelection"
                parent: viewport.contentItem
                z: -1
                visible: !rail.searching && !!row
                color: Qt.rgba(Qt.color(Theme.accent).r, Qt.color(Theme.accent).g, Qt.color(Theme.accent).b, 0.16)

                Rectangle {
                    x: -2
                    y: 9
                    width: 3
                    height: parent.height - 18
                    radius: 1.5
                    color: Theme.accent
                }
            }

            Repeater {
                model: rail.settingsModel.sections

                Column {
                    id: section
                    required property var modelData
                    readonly property string tab: modelData.id
                    readonly property var cards: rail.settingsModel.cards.filter(card => card.tab === tab)
                    readonly property bool expandable: cards.length > 1
                    readonly property bool expanded: expandable && rail.expandedTab === tab
                    property real expansion: 0
                    objectName: "settingsRailSection-" + tab

                    Component.onCompleted: expansion = expanded ? 1 : 0
                    onExpandedChanged: {
                        const end = expanded ? 1 : 0;
                        fold.stop();
                        if (rail.ready && rail.pageActive && rail.animated && expansion !== end) {
                            fold.to = end;
                            fold.start();
                        } else {
                            expansion = end;
                        }
                    }

                    RailAnimation on expansion {
                        id: fold
                        running: false
                    }
                    Connections {
                        target: rail
                        function onAnimatedChanged() {
                            if (!rail.animated && fold.running)
                                fold.complete();
                        }
                    }
                    width: rows.width

                    Item {
                        id: sectionRow
                        readonly property real railX: 0
                        readonly property real railY: section.y
                        readonly property bool selected: rail.selectedTab === section.tab
                        readonly property color ink: selected && !rail.searching ? Theme.accent
                            : (sectionHover.hovered ? Theme.text : Theme.text_secondary)
                        objectName: "settingsRailRow-" + section.tab
                        height: 36
                        width: section.width

                        onSelectedChanged: if (selected) rail.selectedRow = sectionRow
                        Component.onCompleted: if (selected) rail.selectedRow = sectionRow

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
                            spacing: 8

                            SettingsSectionIcon {
                                section: section.tab
                                size: 20
                                tintColor: sectionRow.ink
                                hovered: sectionHover.hovered
                            }

                            Text {
                                text: section.modelData.name
                                color: sectionRow.ink
                                font.family: Theme.font_family
                                font.pixelSize: 13
                                font.weight: Font.Normal
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Loader {
                                active: section.expandable
                                visible: active
                                Layout.preferredWidth: 12
                                Layout.preferredHeight: 12
                                sourceComponent: Shape {
                                    rotation: section.expansion * 90
                                    ShapePath {
                                        fillColor: "transparent"
                                        strokeColor: sectionRow.ink
                                        strokeWidth: 1.25
                                        capStyle: ShapePath.RoundCap
                                        joinStyle: ShapePath.RoundJoin
                                        startX: 4.5; startY: 2.5
                                        PathLine { x: 8; y: 6 }
                                        PathLine { x: 4.5; y: 9.5 }
                                    }
                                }
                            }
                        }

                        HoverHandler {
                            id: sectionHover
                            onHoveredChanged: if (hovered) rail.hoveredRow = sectionRow
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: rail.sectionClicked(section.tab)
                        }

                        Loader {
                            active: section.expandable
                            anchors.right: parent.right
                            width: 28
                            height: parent.height
                            sourceComponent: MouseArea {
                                objectName: "settingsRailChevron-" + section.tab
                                cursorShape: Qt.PointingHandCursor
                                onClicked: rail.expandedTab = section.expanded ? "" : section.tab
                            }
                        }
                    }

                    Item {
                        id: submenu
                        objectName: "settingsRailSubmenu-" + section.tab
                        width: section.width
                        height: section.expansion * (section.cards.length * 24 + 4)
                        visible: height > 0
                        enabled: section.expanded
                        clip: true
                        onEnabledChanged: {
                            if (!enabled && rail.hoveredRow?.parent === submenuRows)
                                rail.hoveredRow = null;
                        }

                        Rectangle {
                            x: 30
                            width: 1
                            height: Math.max(0, submenu.height - 4)
                            color: Theme.v_stroke
                        }

                        Column {
                            id: submenuRows
                            x: 34
                            width: section.width - x

                            Repeater {
                                model: section.expandable ? section.cards : []

                                Item {
                                    id: subRow
                                    required property var modelData
                                    readonly property real railX: submenuRows.x
                                    readonly property real railY: section.y + submenu.y + y
                                    readonly property bool activeCard: modelData.id === rail.activeCard && !rail.searching
                                    objectName: "settingsRailCard-" + modelData.id
                                    width: parent.width
                                    height: 24

                                    Text {
                                        objectName: "settingsRailCardLabel"
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 8
                                        verticalAlignment: Text.AlignVCenter
                                        text: subRow.modelData.title
                                        color: subRow.activeCard ? Theme.accent : Theme.text_secondary
                                        font.family: Theme.font_family
                                        font.pixelSize: 12
                                        elide: Text.ElideRight
                                    }
                                    HoverHandler {
                                        onHoveredChanged: if (hovered) rail.hoveredRow = subRow
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: rail.cardClicked(subRow.modelData.rows[0].id)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
