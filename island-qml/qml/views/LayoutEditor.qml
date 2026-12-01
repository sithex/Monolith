pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "./settings"

ColumnLayout {
    id: root

    property Item anchorRoot: null

    // Two sibling settings-card sections, not rows inside one card.
    spacing: 14
    Layout.fillWidth: true
    readonly property real trackWidth: Math.min(220, sideCol.width * 0.46)

    component CardHeading: Text {
        color: Theme.text_secondary
        font.family: Theme.font_family
        font.pixelSize: 11
        font.weight: Font.DemiBold
        font.capitalization: Font.AllUppercase
        font.letterSpacing: 0.4
        verticalAlignment: Text.AlignVCenter
        Layout.fillWidth: true
        Layout.topMargin: 10
        Layout.preferredHeight: 16.5
    }

    component RangeRow: Item {
        id: rangeRow
        default property alias controls: controlsLayout.data
        property bool divided: false
        Layout.fillWidth: true
        Layout.preferredHeight: 44
        Rectangle {
            visible: rangeRow.divided
            color: Theme.v_stroke
            width: parent.width
            height: 1
        }
        RowLayout {
            id: controlsLayout
            anchors.fill: parent
            anchors.topMargin: rangeRow.divided ? 1 : 0
            spacing: 12
        }
    }

    component RangeLabel: Text {
        Layout.fillWidth: true
        font.family: Theme.font_family
        font.pixelSize: 13
        color: Theme.text
        wrapMode: Text.WordWrap
    }

    SettingsIpc { id: ipc }

    property var layout: ({
        preset: { type: "spacious" },
        buttons: [],
        buttonDiameter: 38,
        gap: 8
    })
    property var geometry: null
    property string selectedId: ""
    property string errorText: ""
    property var draftSize: null
    property bool unchangedSizing: false
    property real frozenScale: -1
    property real frozenStageH: -1
    property int geomSeq: 0

    readonly property var presetSizes: ({
        compact: { width: 360, maxHeight: 420 },
        spacious: { width: 520, maxHeight: 640 },
        bigger: { width: 760, maxHeight: 700 }
    })

    readonly property var actionOptions: [
        { key: "appGrid", action: { type: "appGrid" }, label: "Apps", icon: "grid", group: "Apps" },
        { key: "open:terminal", action: { type: "openApp", view: "terminal" }, label: "Hermes", icon: "terminal", group: "Apps" },
        { key: "settings", action: { type: "settings" }, label: "Settings", icon: "settings", group: "Apps" },
        { key: "volume", action: { type: "volume" }, label: "Mixer", icon: "volume", group: "Apps" },
        { key: "nowPlaying", action: { type: "nowPlaying" }, label: "Music", icon: "music", group: "Apps" },
        { key: "timer", action: { type: "timer" }, label: "Timer", icon: "timer", group: "Apps" },
        { key: "open:calendar", action: { type: "openApp", view: "calendar" }, label: "Calendar", icon: "calendar", group: "Apps" },
        { key: "open:ai", action: { type: "openApp", view: "ai" }, label: "AI Chat", icon: "spark", group: "Apps" },
        { key: "open:monitor", action: { type: "openApp", view: "monitor" }, label: "Monitor", icon: "activity", group: "Apps" },
        { key: "open:notifications", action: { type: "openApp", view: "notifications" }, label: "Alerts", icon: "bell", group: "Apps" },
        { key: "open:clipboard", action: { type: "openApp", view: "clipboard" }, label: "Clipboard", icon: "clipboard", group: "Apps" },
        { key: "open:scratchpad", action: { type: "openApp", view: "scratchpad" }, label: "Notes", icon: "note", group: "Apps" },
        { key: "open:downloads", action: { type: "openApp", view: "downloads" }, label: "Shelf", icon: "folder", group: "Apps" },
        { key: "open:brightness", action: { type: "openApp", view: "brightness" }, label: "Display", icon: "sun", group: "Apps" },
        { key: "open:updates", action: { type: "openApp", view: "updates" }, label: "Updates", icon: "download", group: "Apps" },
        { key: "open:quickInfo", action: { type: "openApp", view: "quickInfo" }, label: "Weather", icon: "cloud", group: "Apps" },
        { key: "playPause", action: { type: "playPause" }, label: "Play / pause", icon: "play", group: "Quick actions" },
        { key: "nextTrack", action: { type: "nextTrack" }, label: "Next track", icon: "next", group: "Quick actions" },
        { key: "previousTrack", action: { type: "previousTrack" }, label: "Previous track", icon: "prev", group: "Quick actions" },
        { key: "toggleDnd", action: { type: "toggleDnd" }, label: "Do Not Disturb", icon: "moon", group: "Quick actions" },
        { key: "micMute", action: { type: "micMute" }, label: "Mute microphone", icon: "mic", group: "Quick actions" },
        { key: "cyclePowerProfile", action: { type: "cyclePowerProfile" }, label: "Cycle power profile", icon: "power", group: "Quick actions" },
        { key: "keepAwake", action: { type: "keepAwake" }, label: "Caffeine", icon: "coffee", group: "Quick actions" },
        { key: "screenshot", action: { type: "screenshot" }, label: "Screenshot", icon: "camera", group: "Quick actions" },
        { key: "pickColour", action: { type: "pickColour" }, label: "Colour picker", icon: "picker", group: "Quick actions" },
        { key: "commandPalette", action: { type: "commandPalette" }, label: "Command palette", icon: "spark", group: "Quick actions" },
        { key: "toggleAutoclicker", action: { type: "toggleAutoclicker" }, label: "Start / stop autoclicker", icon: "cursor", group: "Quick actions" },
        { key: "toggleGameMode", action: { type: "toggleGameMode" }, label: "Game mode", icon: "gamepad", group: "Quick actions" },
        { key: "collapse", action: { type: "collapse" }, label: "Minimize island", icon: "minimize", group: "Quick actions" }
    ]

    function savedSize() {
        let p = layout && layout.preset ? layout.preset : { type: "spacious" };
        if (p.type === "custom") return { width: p.width || 520, maxHeight: p.maxHeight || 640 };
        return presetSizes[p.type] || presetSizes.spacious;
    }

    function snap(v, lo, hi) {
        return Math.max(lo, Math.min(hi, Math.round(v / 10) * 10));
    }

    function actionKeyFor(act) {
        if (!act) return "appGrid";
        if (act.type === "launchDesktop") return "desktop:" + act.desktopId;
        if (act.type === "openApp") return "open:" + act.view;
        return act.type;
    }

    function actionLabelFor(act) {
        if (!act) return "Button";
        if (act.type === "launchDesktop") return "Launch desktop app";
        let k = actionKeyFor(act);
        for (let i = 0; i < actionOptions.length; ++i) {
            if (actionOptions[i].key === k) return actionOptions[i].label;
        }
        return "Button";
    }

    function actionIconFor(act) {
        let k = actionKeyFor(act);
        for (let i = 0; i < actionOptions.length; ++i) {
            if (actionOptions[i].key === k) return actionOptions[i].icon;
        }
        return "spark";
    }

    function selectedButton() {
        let btns = (layout && Array.isArray(layout.buttons)) ? layout.buttons : [];
        for (let i = 0; i < btns.length; ++i) {
            if (btns[i].id === selectedId) return btns[i];
        }
        return null;
    }

    function buttonsOnSide(side) {
        let btns = (layout && Array.isArray(layout.buttons)) ? layout.buttons : [];
        let out = [];
        for (let i = 0; i < btns.length; ++i) {
            if (btns[i].side === side) out.push(btns[i]);
        }
        out.sort(function(a, b) { return a.slot - b.slot; });
        return out;
    }

    function applySnapshot(data) {
        if (!data) return;
        root.layout = data.layout ? data.layout : data;
        if (data.unchangedSizing !== undefined) {
            root.unchangedSizing = Boolean(data.unchangedSizing);
        }
        refreshGeometry();
    }

    function sendOp(op, onDone) {
        ipc.invoke("layout_command", { op: op }, function(ok, data) {
            if (!ok) {
                root.errorText = typeof data === "string" ? data : "Layout command failed";
                return;
            }
            root.errorText = "";
            root.applySnapshot(data);
            if (onDone) onDone();
        });
    }

    function refreshGeometry() {
        let s = draftSize || savedSize();
        let d = Number((layout && layout.buttonDiameter) || 38);
        let g = Number((layout && layout.gap) || 8);
        let W = Math.min(s.width, Math.max(260, (Shell.viewport_w || 1280) - 64));
        let H = Math.min(s.maxHeight, Math.max(200, (Shell.viewport_h || 800) - 64));
        let colH = Math.max(H, 5 * d + 4 * g);
        let rowW = 7 * d + 6 * g;
        let pad = 18;
        let strip = 30;
        let contentW = Math.max(W + 2 * (g + d), rowW) + 2 * pad;
        let hostW = Math.max(260, stageHost.width);
        let liveScale = Math.min(1, (hostW - 4) / contentW, 500 / (colH + g + d + 2 * pad + strip));
        let sc = root.frozenScale > 0 ? root.frozenScale : liveScale;
        let stW = Math.max(contentW, (hostW - 4) / Math.max(0.15, sc));
        let stH = H + g + d + 2 * pad + strip + Math.max(0, colH - H);
        let isl = { x: Math.round(stW / 2 - W / 2), y: strip + pad / 2, width: Math.round(W), height: Math.round(H) };

        stageBox.stageW = stW;
        stageBox.stageH = stH;
        stageBox.stageScale = sc;
        stageBox.islandRect = isl;

        if (!ipc.bootstrapAllowed) return;
        const seq = ++root.geomSeq;
        ipc.invoke("layout_geometry", {
            query: {
                island: isl,
                viewportWidth: Math.ceil(stW),
                viewportHeight: Math.ceil(stH),
                includeEmpty: true
            }
        }, function(ok, data) {
            if (seq === root.geomSeq && ok && data) root.geometry = data;
        });
    }

    function loadLayout() {
        if (!ipc.bootstrapAllowed) return;
        ipc.invoke("layout_get", {}, function(ok, data) {
            if (ok && data) {
                root.applySnapshot(data);
            }
        });
    }

    Component.onCompleted: if (ipc.bootstrapAllowed) loadLayout()
    onDraftSizeChanged: refreshGeometry()

    // ── CARD 1: SIDE BUTTONS ─────────────────────────────────────────────
    Rectangle {
        objectName: "sideButtonsCard"
        Layout.fillWidth: true
        readonly property alias geometryParts: sideCol.children
        implicitHeight: sideCol.implicitHeight + 10
        radius: 16
        color: Theme.is_light && Theme.translucent
            ? Qt.rgba(Qt.color(Theme.text).r, Qt.color(Theme.text).g, Qt.color(Theme.text).b, 0.06)
            : Theme.v_fill
        border.width: 1
        border.color: Theme.v_stroke

        ColumnLayout {
            id: sideCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 15
            anchors.rightMargin: 15
            anchors.topMargin: 5
            spacing: 0

            CardHeading { text: "Side buttons" }

            // LayoutEditor.tsx:104–105; polish.css:16–17.
            Rectangle {
                id: stageHost
                objectName: "le-host"
                Layout.fillWidth: true
                Layout.topMargin: 6
                Layout.preferredHeight: root.frozenStageH > 0 ? root.frozenStageH : Math.ceil(stageBox.stageH * stageBox.stageScale)
                radius: 16
                color: Qt.rgba(0, 0, 0, 0.25)
                border.width: 0.5
                border.color: Theme.v_stroke_hi
                clip: true

                onWidthChanged: root.refreshGeometry()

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
                        model: (root.geometry && Array.isArray(root.geometry.emptySlots)) ? root.geometry.emptySlots : []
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
                                    root.sendOp({
                                        type: "add",
                                        button: {
                                            id: bid,
                                            side: slotRect.modelData.side,
                                            slot: slotRect.modelData.slot,
                                            action: { type: "appGrid" },
                                            label: null
                                        }
                                    }, function() {
                                        root.selectedId = bid;
                                    });
                                }
                            }
                        }
                    }

                    // Placed buttons
                    Repeater {
                        model: (root.geometry && Array.isArray(root.geometry.buttons)) ? root.geometry.buttons : []
                        Rectangle {
                            id: btnRect
                            required property var modelData
                            readonly property var btnModel: {
                                let btns = (root.layout && Array.isArray(root.layout.buttons)) ? root.layout.buttons : [];
                                for (let i = 0; i < btns.length; ++i) {
                                    if (btns[i].id === modelData.id) return btns[i];
                                }
                                return null;
                            }
                            readonly property bool chosen: root.selectedId === modelData.id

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
                                name: btnRect.btnModel ? root.actionIconFor(btnRect.btnModel.action) : "spark"
                                size: Math.max(14, Math.round(parent.width * 0.54))
                                tintColor: btnRect.chosen ? Theme.background : Theme.text
                            }

                            MouseArea {
                                id: btnMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.selectedId = (root.selectedId === btnRect.modelData.id) ? "" : btnRect.modelData.id;
                                }
                            }

                            InstantTooltip {
                                target: btnRect
                                text: btnRect.btnModel ? (btnRect.btnModel.label || root.actionLabelFor(btnRect.btnModel.action)) : ""
                                shown: btnMouse.containsMouse && !btnMouse.pressed
                            }
                        }
                    }
                }

                // Corner resize handle
                Rectangle {
                    id: resizeHandle
                    visible: Boolean(root.geometry)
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
                            let finalSize = root.draftSize;
                            root.frozenScale = -1;
                            root.frozenStageH = -1;
                            root.draftSize = null;
                            if (!finalSize) {
                                root.refreshGeometry();
                                return;
                            }
                            let saved = root.savedSize();
                            if (finalSize.width !== saved.width || finalSize.maxHeight !== saved.maxHeight || !root.layout.preset || root.layout.preset.type !== "custom") {
                                root.sendOp({
                                    type: "preset",
                                    preset: { type: "custom", width: finalSize.width, maxHeight: finalSize.maxHeight }
                                });
                            }
                        }

                        onPressed: function(mouse) {
                            let pt = resizeArea.mapToItem(stageHost, mouse.x, mouse.y);
                            startHostX = pt.x;
                            startHostY = pt.y;
                            startSize = root.savedSize();
                            root.frozenScale = Math.max(0.15, stageBox.stageScale);
                            root.frozenStageH = stageHost.height;
                            resizing = true;
                        }
                        onPositionChanged: function(mouse) {
                            if (!resizing) return;
                            let pt = resizeArea.mapToItem(stageHost, mouse.x, mouse.y);
                            let sc = root.frozenScale > 0 ? root.frozenScale : Math.max(0.15, stageBox.stageScale);
                            let dw = 2 * (pt.x - startHostX) / sc;
                            let dh = (pt.y - startHostY) / sc;
                            root.draftSize = {
                                width: root.snap(startSize.width + dw, 300, 1800),
                                maxHeight: root.snap(startSize.maxHeight + dh, 240, 1280)
                            };
                        }
                        onReleased: commitResize()
                        onCanceled: commitResize()
                    }

                    InstantTooltip {
                        target: resizeHandle
                        text: "Drag to resize"
                        shown: resizeArea.containsMouse && !resizeArea.pressed && !resizeArea.resizing
                    }
                }

                // Live size pill during resize drag
                Rectangle {
                    visible: root.draftSize !== null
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
                        text: root.draftSize ? (root.draftSize.width + " × " + root.draftSize.maxHeight) : ""
                        color: Theme.text
                        font.family: Theme.mono_family
                        font.pixelSize: 11
                    }
                }
            }

            // polish.css:43–50: the side name and buttons share one wrapping flow.
            Column {
                id: chipGroups
                objectName: "le-chips"
                visible: root.layout && Array.isArray(root.layout.buttons) && root.layout.buttons.length > 0
                Layout.fillWidth: true
                Layout.leftMargin: 2
                Layout.rightMargin: 2
                Layout.topMargin: 10
                spacing: 6

                Repeater {
                    model: ["left", "right", "bottom"]
                    Flow {
                        id: sideChipGroup
                        required property string modelData
                        readonly property var sideBtns: root.buttonsOnSide(modelData)
                        visible: sideBtns.length > 0
                        width: chipGroups.width
                        spacing: 6

                        Text {
                            width: 52
                            height: 25.59375
                            verticalAlignment: Text.AlignVCenter
                            text: sideChipGroup.modelData.toUpperCase()
                            color: Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 11
                            font.letterSpacing: 0.66
                        }

                        Repeater {
                            model: sideChipGroup.sideBtns
                            Rectangle {
                                id: chipRect
                                required property var modelData
                                readonly property bool picked: root.selectedId === modelData.id
                                height: 25.59375 // 13px/1.2, 4px padding and 1px snapped border per edge
                                width: chipRow.implicitWidth + 20
                                radius: height / 2
                                color: chipMouse.containsMouse ? Theme.v_hover : Qt.rgba(1, 1, 1, 0.05)
                                border.width: picked ? 2 : 1
                                border.color: picked ? Theme.accent : Theme.v_stroke_hi

                                Row {
                                    id: chipRow
                                    anchors.left: parent.left
                                    anchors.leftMargin: 9
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 6
                                    IslandIcon {
                                        name: root.actionIconFor(chipRect.modelData.action)
                                        size: 14
                                        tintColor: Theme.accent
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    Text {
                                        text: chipRect.modelData.label || root.actionLabelFor(chipRect.modelData.action)
                                        color: Theme.text
                                        font.family: Theme.font_family
                                        font.pixelSize: 13
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }

                                MouseArea {
                                    id: chipMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.selectedId = (root.selectedId === chipRect.modelData.id) ? "" : chipRect.modelData.id
                                }
                            }
                        }
                    }
                }
            }

            Text {
                objectName: "muted le-hint"
                text: "Click + to add a button. Drag buttons around the island. Click a button to change it. Drag the corner handle to resize."
                color: Theme.text_hint
                font.family: Theme.font_family
                font.pixelSize: 11
                lineHeightMode: Text.FixedHeight
                lineHeight: 16.5
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                // Paragraph margins as computed in the Settings pane; adjacent
                // chip bottom margin collapses into the paragraph's top margin.
                Layout.topMargin: 12
                Layout.bottomMargin: 18
            }

            // Selected button inspector
            Rectangle {
                visible: root.selectedButton() !== null
                Layout.fillWidth: true
                implicitHeight: selCol.implicitHeight + 16
                radius: 10
                color: Theme.v_fill
                border.width: 1
                border.color: Theme.v_stroke

                ColumnLayout {
                    id: selCol
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            text: "Button action"
                            color: Theme.text
                            font.family: Theme.font_family
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            Layout.fillWidth: true
                        }

                        SettingsDropdown {
                            Layout.preferredWidth: 180
                            value: root.selectedButton() ? root.actionKeyFor(root.selectedButton().action) : "appGrid"
                            options: root.actionOptions.map(function(o) {
                                return { value: o.key, label: o.group === "Quick actions" ? ("⚡ " + o.label) : o.label };
                            })
                            onSelected: function(k) {
                                let btn = root.selectedButton();
                                if (!btn) return;
                                for (let i = 0; i < root.actionOptions.length; ++i) {
                                    if (root.actionOptions[i].key === k) {
                                        root.sendOp({ type: "edit", id: btn.id, action: root.actionOptions[i].action, label: null });
                                        return;
                                    }
                                }
                            }
                        }

                        SettingsButton {
                            text: "Remove"
                            variant: "danger"
                            onClicked: {
                                let btn = root.selectedButton();
                                if (!btn) return;
                                let bid = btn.id;
                                root.selectedId = "";
                                root.sendOp({ type: "remove", id: bid });
                            }
                        }
                    }

                    SettingsDesktopAppPicker {
                        Layout.fillWidth: true
                        anchorRoot: root.anchorRoot
                        onPickedApp: function(app) {
                            let btn = root.selectedButton();
                            if (!btn) return;
                            root.sendOp({
                                type: "edit",
                                id: btn.id,
                                action: { type: "launchDesktop", desktopId: app.id },
                                label: String(app.name || "").slice(0, 32)
                            });
                        }
                    }
                }
            }

            // Button diameter & spacing sliders
            RangeRow {
                objectName: "settings-row"
                RangeLabel { text: "Button size" }
                SettingsRange {
                    Layout.preferredWidth: root.trackWidth + 75
                    minimumValue: 28
                    maximumValue: 56
                    stepSize: 1
                    value: Math.round(Number((root.layout && root.layout.buttonDiameter) || 38))
                    unit: "px"
                    onCommitted: function(val, isFinal) {
                        if (isFinal) root.sendOp({ type: "diameter", diameter: val });
                    }
                }
            }

            RangeRow {
                objectName: "settings-row"
                divided: true
                RangeLabel { text: "Spacing" }
                SettingsRange {
                    Layout.preferredWidth: root.trackWidth + 75
                    minimumValue: 4
                    maximumValue: 24
                    stepSize: 1
                    value: Math.round(Number((root.layout && root.layout.gap) || 8))
                    unit: "px"
                    onCommitted: function(val, isFinal) {
                        if (isFinal) root.sendOp({ type: "gap", gap: val });
                    }
                }
            }

            Text {
                visible: root.errorText !== ""
                text: root.errorText
                color: Theme.error
                font.family: Theme.font_family
                font.pixelSize: 11
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }
    }

    // ── CARD 2: SIZE PRESETS & CUSTOM SLIDERS ────────────────────────────
    Rectangle {
        objectName: "islandSizeCard"
        Layout.fillWidth: true
        readonly property alias geometryParts: sizeCol.children
        implicitHeight: sizeCol.implicitHeight + 10
        radius: 16
        color: Theme.is_light && Theme.translucent
            ? Qt.rgba(Qt.color(Theme.text).r, Qt.color(Theme.text).g, Qt.color(Theme.text).b, 0.06)
            : Theme.v_fill
        border.width: 1
        border.color: Theme.v_stroke

        ColumnLayout {
            id: sizeCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 15
            anchors.rightMargin: 15
            anchors.topMargin: 5
            spacing: 0

            CardHeading { text: "Size" }

            Text {
                visible: root.unchangedSizing
                text: "Default sizes per app · pick a size to choose your own."
                font.family: Theme.font_family
                font.pixelSize: 11
                color: Theme.text_hint
                lineHeightMode: Text.FixedHeight
                lineHeight: 16.5
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                Layout.topMargin: 12
                Layout.bottomMargin: 12
            }

            GridLayout {
                objectName: "le-tiles"
                Layout.fillWidth: true
                // Qt's column layout rounds the preceding 16.5px line to 17.
                Layout.topMargin: 5.5
                Layout.bottomMargin: 7.5 // Compensate for Qt rounding in the next row placement.
                columns: 4
                uniformCellWidths: true
                columnSpacing: 8
                rowSpacing: 8

                Repeater {
                    model: [
                        { type: "compact", label: "Compact", icon: "compact", sub: "360 × 420" },
                        { type: "spacious", label: "Spacious", icon: "spacious", sub: "520 × 640" },
                        { type: "bigger", label: "Bigger", icon: "bigger", sub: "760 × 700" },
                        { type: "custom", label: "Custom", icon: "resize", sub: (root.layout.preset && root.layout.preset.type === "custom") ? (root.layout.preset.width + " × " + root.layout.preset.maxHeight) : "your own" }
                    ]

                    Rectangle {
                        id: presetTile
                        required property var modelData
                        readonly property bool picked: Boolean(!root.unchangedSizing && root.layout && root.layout.preset && root.layout.preset.type === modelData.type)
                        Layout.fillWidth: true
                        height: 82
                        radius: 16
                        color: picked ? Qt.alpha(Theme.accent, 0.12) : (tileMouse.containsMouse ? Theme.v_hover : Theme.v_fill)
                        border.width: picked ? 1.5 : 0.5
                        border.color: picked ? Theme.accent : Theme.v_stroke

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 4

                            IslandIcon {
                                Layout.alignment: Qt.AlignHCenter
                                name: presetTile.modelData.icon
                                size: 20
                                tintColor: presetTile.picked ? Theme.accent : Theme.text
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: presetTile.modelData.label
                                color: presetTile.picked ? Theme.accent : Theme.text
                                font.family: Theme.font_family
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: presetTile.modelData.sub
                                color: Theme.text_hint
                                font.family: Theme.mono_family
                                font.pixelSize: 11
                            }
                        }

                        MouseArea {
                            id: tileMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (presetTile.modelData.type === "custom") {
                                    let cur = root.savedSize();
                                    root.sendOp({
                                        type: "preset",
                                        preset: {
                                            type: "custom",
                                            width: root.snap(cur.width, 300, 1800),
                                            maxHeight: root.snap(cur.maxHeight, 240, 1280)
                                        }
                                    });
                                } else {
                                    root.sendOp({ type: "preset", preset: { type: presetTile.modelData.type } });
                                }
                            }
                        }
                    }
                }
            }

            RangeRow {
                objectName: "settings-row"
                RangeLabel { text: "Width" }
                SettingsRange {
                    Layout.preferredWidth: root.trackWidth + 75
                    minimumValue: 300
                    maximumValue: 1800
                    stepSize: 10
                    live: false
                    value: root.savedSize().width
                    unit: "px"
                    onDrafted: function(v) {
                        if (v === null) {
                            root.frozenScale = -1;
                            root.frozenStageH = -1;
                            root.draftSize = null;
                        } else {
                            if (root.frozenStageH < 0) root.frozenStageH = stageHost.height;
                            if (root.frozenScale < 0) root.frozenScale = Math.max(0.15, stageBox.stageScale);
                            let s = root.savedSize();
                            root.draftSize = { width: v, maxHeight: s.maxHeight };
                        }
                    }
                    onCommitted: function(val, isFinal) {
                        let s = root.savedSize();
                        if (isFinal && val !== s.width) {
                            root.sendOp({ type: "preset", preset: { type: "custom", width: val, maxHeight: s.maxHeight } });
                        }
                    }
                }
            }

            RangeRow {
                objectName: "settings-row"
                divided: true
                RangeLabel { text: "Maximum height" }
                SettingsRange {
                    Layout.preferredWidth: root.trackWidth + 75
                    minimumValue: 240
                    maximumValue: 1280
                    stepSize: 10
                    live: false
                    value: root.savedSize().maxHeight
                    unit: "px"
                    onDrafted: function(v) {
                        if (v === null) {
                            root.frozenScale = -1;
                            root.frozenStageH = -1;
                            root.draftSize = null;
                        } else {
                            if (root.frozenStageH < 0) root.frozenStageH = stageHost.height;
                            if (root.frozenScale < 0) root.frozenScale = Math.max(0.15, stageBox.stageScale);
                            let s = root.savedSize();
                            root.draftSize = { width: s.width, maxHeight: v };
                        }
                    }
                    onCommitted: function(val, isFinal) {
                        let s = root.savedSize();
                        if (isFinal && val !== s.maxHeight) {
                            root.sendOp({ type: "preset", preset: { type: "custom", width: s.width, maxHeight: val } });
                        }
                    }
                }
            }
        }
    }
}
