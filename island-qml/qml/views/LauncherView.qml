pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Launcher tile grid (Launcher.tsx): 100x86 tiles, 8px gaps, per-app glyph tint, Edit apps / Cancel / Done.
// Edit mode: drag a tile within the grid to reorder, onto Hidden to hide it (and back to show it);
// the hide/show badges and move-earlier/later arrows stay as the keyboard / no-drag fallback.
Item {
    id: root
    required property var viewData

    readonly property var tints: ({
        monitor: "#30d158", ai: "#bf5af2", agents: "#5e5ce6", settings: "#98989d",
        notifications: "#ff6961", clipboard: "#ac8e68", music: "#ff375f", timer: "#ff9f0a",
        calendar: "#ff453a", scratchpad: "#63e6e2", downloads: "#0a84ff", shelf: "#ac8e68",
        autoclicker: "#ff6482", updates: "#30b0c7", controls: "#98989d", mixer: "#da8fff",
        brightness: "#ffd60a", quickInfo: "#64d2ff"
    })
    readonly property var icons: ({
        terminal: "terminal", monitor: "monitor", ai: "spark", settings: "settings",
        notifications: "bell", clipboard: "clipboard", music: "music", timer: "timer",
        calendar: "calendar", scratchpad: "note", downloads: "download", controls: "controls",
        mixer: "volume", brightness: "sun", agents: "runs", updates: "download",
        quickInfo: "weather", shelf: "clipboard", autoclicker: "controls", launcher: "grid"
    })
    readonly property var labels: {
        try {
            return JSON.parse(Shell.view_labels_json || "{}");
        } catch (e) {
            return {};
        }
    }
    readonly property bool editing: !!viewData.launcher.editing
    readonly property var items: viewData.launcher.items || []
    readonly property var shown: items.filter(i => i.enabled)
    readonly property var hidden: items.filter(i => !i.enabled)

    function viewOf(item) {
        return item.view || item.id;
    }
    function nameOf(item) {
        const v = viewOf(item);
        return labels[v] || v;
    }
    function send(opObj) {
        viewData.op("launcher_command", opObj);
    }
    function columns(n, w) {
        const fit = Math.max(1, Math.floor((w + 8) / 108));
        return Math.max(1, Math.min(fit, n));
    }

    implicitHeight: col.implicitHeight + 8

    // Drag state: the tile being dragged, its ghost position (in root coordinates), and the zone under it.
    property var dragItem: null
    property string dragZone: ""
    property point dragPos
    property string dropZone: ""
    // The Tauri look in light tones: faint tile fill (text 3.5%), 8% border, glyph tints kept but
    // darkened so pale ones (yellow, cyan) stay readable on a light surface.
    readonly property color tileFill: Theme.is_light ? Qt.alpha(Theme.text, 0.035) : Theme.v_fill
    readonly property color tileBorder: Theme.is_light ? Qt.alpha(Theme.text, 0.08) : Theme.v_stroke
    function ink(view) {
        const t = tints[view];
        if (!t)
            return view === "terminal" ? Theme.accent : (Theme.is_light ? Qt.alpha(Theme.text, 0.85) : Qt.alpha("#ffffff", 0.85));
        return Theme.is_light ? Qt.darker(t, 1.45) : t;
    }
    function gridIndex(grid, p, n) {
        const cols = Math.max(1, Math.floor((grid.width + 8) / 108));
        const c = Math.max(0, Math.min(cols - 1, Math.floor(p.x / 108)));
        const r = Math.max(0, Math.floor(p.y / 94));
        return Math.max(0, Math.min(n - 1, r * cols + c));
    }
    function dragMove(tile, mx, my, zone) {
        dragItem = tile.item;
        dragZone = zone;
        dragPos = tile.mapToItem(root, mx, my);
        const h = hiddenArea.mapFromItem(root, dragPos.x, dragPos.y);
        const g = shownGrid.mapFromItem(root, dragPos.x, dragPos.y);
        const inHidden = hiddenArea.visible && h.x >= 0 && h.x <= hiddenArea.width && h.y >= -30 && h.y <= hiddenArea.height + 30;
        const inShown = g.y >= -20 && g.y <= shownGrid.height + 20 && g.x >= -20 && g.x <= shownGrid.width + 20;
        dropZone = inHidden ? "hidden" : (inShown ? "shown" : "");
    }
    function dragEnd() {
        const it = dragItem, from = dragZone, to = dropZone, p = dragPos;
        dragItem = null;
        dropZone = "";
        if (!it)
            return;
        if (to === "hidden" && from === "shown") {
            send({ type: "disable", id: it.id });
        } else if (to === "shown") {
            if (from === "hidden")
                send({ type: "enable", id: it.id });
            else
                send({ type: "move", id: it.id, to: gridIndex(shownGrid, shownGrid.mapFromItem(root, p.x, p.y), Math.max(1, shown.length)) });
        }
    }

    Column {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 4
        spacing: 10

        Row {
            visible: root.editing
            spacing: 6
            width: parent.width
            Text {
                text: "Drag to arrange · drop in Hidden to hide"
                color: Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: 13
                anchors.verticalCenter: parent.verticalCenter
            }
            PillButton {
                text: "Cancel"
                onClicked: root.send({ type: "cancel" })
            }
            PillButton {
                text: "Done"
                primary: true
                onClicked: root.send({ type: "commit" })
            }
        }

        Flow {
            id: shownGrid
            width: Math.min(parent.width, root.columns(root.shown.length + 1, parent.width) * 108 - 8)
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 8

            Repeater {
                model: root.shown
                delegate: AppTile {
                    required property var modelData
                    required property int index
                    item: modelData
                    zone: "shown"
                    position: index
                    count: root.shown.length
                }
            }
            Loader {
                active: !root.editing
                sourceComponent: AppTile {
                    item: ({ id: "quickInfo", view: "quickInfo", locked: false, known: true, enabled: true })
                    zone: "extra"
                }
            }
        }

        Column {
            visible: root.editing
            width: parent.width
            spacing: 8
            Text {
                text: "HIDDEN APPS"
                color: Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: 11
                font.weight: Font.DemiBold
                font.letterSpacing: 0.4
            }
            Rectangle {
                id: hiddenArea
                width: parent.width
                height: Math.max(40, hiddenGrid.height + 12)
                radius: 12
                color: root.dropZone === "hidden" ? Qt.alpha(Theme.text, 0.06) : (Theme.is_light ? Qt.alpha(Theme.text, 0.025) : "transparent")
                border.width: root.dropZone === "hidden" ? 1 : 0
                border.color: Qt.alpha(Theme.text, 0.35)
                Flow {
                    id: hiddenGrid
                    y: 6
                    width: Math.min(parent.width, root.columns(root.hidden.length, parent.width) * 108 - 8)
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 8
                    Repeater {
                        model: root.hidden
                        delegate: AppTile {
                            required property var modelData
                            item: modelData
                            zone: "hidden"
                        }
                    }
                }
            }
        }
    }

    // Ghost under the pointer while dragging.
    Rectangle {
        visible: root.dragItem !== null
        z: 10
        x: root.dragPos.x - 50
        y: root.dragPos.y - 43
        width: 100
        height: 86
        radius: 12
        color: Qt.alpha(Theme.background, 0.9)
        border.width: 1
        border.color: root.dropZone === "" ? Theme.v_stroke_hi : Theme.accent
        Column {
            anchors.centerIn: parent
            spacing: 10
            IslandIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: root.dragItem ? (root.icons[root.viewOf(root.dragItem)] || "grid") : "grid"
                size: 24
                tintColor: root.dragItem ? root.ink(root.viewOf(root.dragItem)) : Theme.text
            }
            Text {
                width: 92
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                text: root.dragItem ? root.nameOf(root.dragItem) : ""
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: 11
            }
        }
    }

    component PillButton: Rectangle {
        id: pill
        property string text
        property bool primary: false
        signal clicked
        width: pillText.implicitWidth + 24
        height: 26
        radius: 13
        color: primary ? Theme.accent : (pillMouse.containsMouse ? Theme.v_hover : Theme.v_fill_soft)
        border.width: 1
        border.color: Theme.v_stroke
        Text {
            id: pillText
            anchors.centerIn: parent
            text: pill.text
            color: pill.primary ? Theme.background : Theme.text
            font.family: Theme.font_family
            font.pixelSize: 12
        }
        MouseArea {
            id: pillMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pill.clicked()
        }
    }

    component AppTile: Item {
        id: tile
        property var item
        property string zone: "shown"
        property int position: 0
        property int count: 0
        readonly property string view: root.viewOf(item)
        readonly property bool disabled: !item.known || zone === "hidden"
        width: 100
        height: 86

        Rectangle {
            id: face
            anchors.fill: parent
            radius: 12
            color: tileMouse.containsMouse && !tile.disabled ? Theme.v_fill : root.tileFill
            border.width: 1
            border.color: root.tileBorder
            opacity: root.dragItem && root.dragItem.id === tile.item.id ? 0.3 : (tile.zone === "hidden" ? 0.55 : 1.0)

            Column {
                anchors.centerIn: parent
                spacing: 10
                IslandIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: root.icons[tile.view] || "grid"
                    size: 24
                    tintColor: root.ink(tile.view)
                }
                Text {
                    width: 92
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: root.nameOf(tile.item)
                    color: Theme.text
                    font.family: Theme.font_family
                    font.pixelSize: 11
                }
            }

            MouseArea {
                id: tileMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: tile.disabled ? Qt.ArrowCursor : Qt.PointingHandCursor
                property point origin
                property bool dragging: false
                onPressed: m => {
                    origin = Qt.point(m.x, m.y);
                    dragging = false;
                }
                onPositionChanged: m => {
                    if (!pressed || !root.editing || tile.item.locked || tile.zone === "extra")
                        return;
                    if (!dragging && Math.abs(m.x - origin.x) + Math.abs(m.y - origin.y) > 8)
                        dragging = true;
                    if (dragging)
                        root.dragMove(tile, m.x, m.y, tile.zone);
                }
                onReleased: {
                    if (dragging)
                        root.dragEnd();
                }
                onCanceled: {
                    dragging = false;
                    root.dragItem = null;
                    root.dropZone = "";
                }
                onClicked: {
                    if (root.editing || tile.disabled)
                        return;
                    Shell.select_view(tile.view);
                }
                onPressAndHold: {
                    if (!root.editing && tile.zone === "shown" && !tile.item.locked)
                        root.send({ type: "begin" });
                }
            }
        }

        // Edit-mode badge: hide (grey minus) / show (green plus)
        Rectangle {
            visible: root.editing && !tile.item.locked && tile.zone !== "extra"
            x: -6
            y: -6
            width: 22
            height: 22
            radius: 11
            color: tile.zone === "shown" ? "#e6787880" : "#30d158"
            Text {
                anchors.centerIn: parent
                text: tile.zone === "shown" ? "−" : "+"
                color: "#ffffff"
                font.pixelSize: 15
                font.weight: Font.Bold
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.send({ type: tile.zone === "shown" ? "disable" : "enable", id: tile.item.id })
            }
        }

        // Reorder arrows (keyboard-equivalent of drag)
        Row {
            visible: root.editing && tile.zone === "shown" && !tile.item.locked
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            anchors.margins: 4
            spacing: 2
            Repeater {
                model: [-1, 1]
                delegate: Rectangle {
                    required property int modelData
                    width: 18
                    height: 16
                    radius: 5
                    color: Theme.v_fill_hi
                    opacity: (modelData < 0 ? tile.position > 0 : tile.position < tile.count - 1) ? 1 : 0.3
                    Text {
                        anchors.centerIn: parent
                        text: parent.modelData < 0 ? "←" : "→"
                        color: Theme.text
                        font.pixelSize: 11
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            const to = tile.position + parent.modelData;
                            if (to >= 0 && to < tile.count)
                                root.send({ type: "move", id: tile.item.id, to: to });
                        }
                    }
                }
            }
        }
    }
}
