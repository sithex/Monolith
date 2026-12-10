pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "./settings"
import "layout" as EditorParts
import "." as Views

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

        stageHost.preview.stageW = stW;
        stageHost.preview.stageH = stH;
        stageHost.preview.stageScale = sc;
        stageHost.preview.islandRect = isl;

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

            EditorParts.LayoutStage {
                id: stageHost
                view: root as Views.LayoutEditor
            }

            EditorParts.LayoutButtonChips {
                view: root as Views.LayoutEditor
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

            EditorParts.LayoutButtonInspector {
                view: root as Views.LayoutEditor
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

            EditorParts.LayoutPresetTiles {
                view: root as Views.LayoutEditor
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
                            if (root.frozenScale < 0) root.frozenScale = Math.max(0.15, stageHost.preview.stageScale);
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
                            if (root.frozenScale < 0) root.frozenScale = Math.max(0.15, stageHost.preview.stageScale);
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
