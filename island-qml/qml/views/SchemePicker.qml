pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "./settings"
import "../ThemeCache.js" as ThemeCache

ColumnLayout {
    id: root

    property string value: Theme.scheme_id
    property var settings: ({})
    property var recentColors: []
    property Item anchorRoot: null
    property string pendingWipeScheme: ""

    signal pickScheme(string schemeId)
    signal patchSetting(var patchObj)
    signal recentAdded(string hex)

    // scheme-picker.css:3–13: grids and heading abut; the list alone has
    // 4px top and 8px bottom padding. The custom editor follows the list.
    spacing: 0
    Layout.fillWidth: true

    SettingsIpc { id: ipc }

    readonly property var catalog: ThemeCache.schemes(Theme)

    readonly property var monolithSchemes: catalog.filter(function(s) { return s.group !== "community"; })
    readonly property var communitySchemes: catalog.filter(function(s) { return s.group === "community"; })

    readonly property var greenDefaults: ({
        background: "#080d0a",
        surface: "#121c15",
        accent: "#80ff36",
        text: "#d8e2d7"
    })

    readonly property var customSeeds: ({
        accent: normalizeHexOr(settings && settings.customAccent, greenDefaults.accent),
        background: normalizeHexOr(settings && settings.customBackground, greenDefaults.background),
        text: normalizeHexOr(settings && settings.customText, greenDefaults.text)
    })

    function hexRgb(hex) {
        let h = normalizeHexOr(hex, "#000000").slice(1);
        return [parseInt(h.slice(0, 2), 16), parseInt(h.slice(2, 4), 16), parseInt(h.slice(4, 6), 16)];
    }

    function mixHex(a, b, amount) {
        let x = hexRgb(a);
        let y = hexRgb(b);
        let parts = [];
        for (let i = 0; i < 3; ++i) {
            let v = Math.round(x[i] + (y[i] - x[i]) * amount);
            let s = Math.max(0, Math.min(255, v)).toString(16);
            parts.push(s.length === 1 ? "0" + s : s);
        }
        return "#" + parts.join("");
    }

    function hexLuma(hex) {
        let c = hexRgb(hex);
        return (0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]) / 255.0;
    }

    readonly property var customPal: {
        let bg = customSeeds.background.toLowerCase();
        let ac = customSeeds.accent.toLowerCase();
        let light = hexLuma(bg) > 0.55;
        let autoTx = light
            ? mixHex("#16181a", ac, 0.06)
            : (bg === greenDefaults.background && ac === greenDefaults.accent ? greenDefaults.text : mixHex("#eceef1", ac, 0.06));
        let tx = normalizeHexOr(settings && settings.customText, autoTx).toLowerCase();
        return {
            background: bg,
            surface: mixHex(mixHex(bg, tx, light ? 0.05 : 0.065), ac, 0.035),
            accent: ac,
            text: tx
        };
    }

    function normalizeHexOr(val, fallback) {
        let s = String(val || "").trim();
        return /^#[0-9a-fA-F]{6}$/.test(s) ? s.toLowerCase() : fallback;
    }

    function dotsFor(scheme) {
        if (!scheme) return [greenDefaults.surface, greenDefaults.accent, greenDefaults.text];
        if (scheme.id === "custom") {
            return [customPal.surface, customPal.accent, customPal.text];
        }
        // QML Repeater wraps model arrays in QVariantList/QJSValue where Array.isArray() is false.
        let d = scheme.dots;
        if (d && d.length >= 3) {
            return [String(d[0]), String(d[1]), String(d[2])];
        }
        return [String(scheme.surface || "#222222"), String(scheme.accent || "#dddddd"), String(scheme.text || "#dddddd")];
    }

    function schemeLabel(scheme) {
        let id = String(scheme.id || "");
        let lbl = String(scheme.label || id);
        if (id.indexOf("catppuccin-") === 0 && lbl.indexOf("Catppuccin") !== 0) return "Catppuccin " + lbl;
        if (id.indexOf("gruvbox-") === 0 && lbl.indexOf("Gruvbox") !== 0) return "Gruvbox " + lbl;
        if (id.indexOf("tokyo-night") === 0 && lbl.indexOf("Tokyo") !== 0) return "Tokyo Night " + lbl;
        if (id.indexOf("rose-pine") === 0 && lbl.indexOf("Rosé") !== 0) return "Rosé Pine " + lbl;
        if (id.indexOf("solarized-") === 0 && lbl.indexOf("Solarized") !== 0) return "Solarized " + lbl;
        return lbl;
    }

    function applyPick(schemeId) {
        // Update live palette and push notch_scheme_set + optional hermes_theme_sync.
        Theme.select_scheme(schemeId);
        root.pickScheme(schemeId);
        ipc.invoke("appearance_set", { appearance: schemeId }, function(_ok, _data) {});
        // The notch scheme and Hermes skin sync live at the root (Main.qml notchSync/hermesSync),
        // as in Tauri's Island.tsx, so they also run at startup and after custom colour edits.
    }

    function syncAfterPick(schemeId) {
        if (!Theme.reduce_motion && Shell.mode === "large" && Shell.request_scheme_wipe(schemeId)) {
            root.pendingWipeScheme = schemeId;
            return;
        }
        root.pendingWipeScheme = "";
        applyPick(schemeId);
    }

    Connections {
        target: Shell
        function onScheme_wipe_ready(readyId) {
            if (root.pendingWipeScheme !== "" && root.pendingWipeScheme === readyId) {
                const id = root.pendingWipeScheme;
                root.pendingWipeScheme = "";
                root.applyPick(id);
            }
        }
    }

    Component.onDestruction: {
        if (pendingWipeScheme !== "") {
            const id = pendingWipeScheme;
            pendingWipeScheme = "";
            applyPick(id);
        }
    }

    component SchemeTile: Rectangle {
        id: tile
        required property var schemeObj
        readonly property bool picked: root.value === schemeObj.id
        readonly property var dotColors: root.dotsFor(schemeObj)

        Layout.fillWidth: true
        Layout.preferredHeight: 60
        radius: 10
        color: picked ? Theme.v_fill_hi : (tileArea.containsMouse ? Theme.v_fill_hi : Theme.v_fill)
        border.width: picked ? 1.5 : 0.5
        border.color: picked ? Theme.accent : Theme.v_stroke
        scale: tileArea.pressed && !Theme.reduce_motion ? 0.985 : 1

        ColumnLayout {
            anchors.centerIn: parent
            width: Math.max(0, parent.width - 18)
            spacing: 8

            Row {
                Layout.alignment: Qt.AlignHCenter
                spacing: -4
                Repeater {
                    model: tile.dotColors
                    Rectangle {
                        required property string modelData
                        width: 16
                        height: 16
                        radius: 8
                        color: modelData
                        border.width: 1.5
                        border.color: Theme.background
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: root.schemeLabel(tile.schemeObj)
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: 11
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
        }

        MouseArea {
            id: tileArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.syncAfterPick(tile.schemeObj.id)
        }

        InstantTooltip {
            target: tile
            text: {
                const name = root.schemeLabel(tile.schemeObj);
                const note = tile.schemeObj.id === "custom"
                    ? ("accent " + root.customPal.accent)
                    : String(tile.schemeObj.note || "");
                return note ? (name + " · " + note) : name;
            }
            shown: tileArea.containsMouse && !tileArea.pressed
        }
    }

    GridLayout {
        Layout.fillWidth: true
        Layout.topMargin: 4
        Layout.bottomMargin: root.communitySchemes.length ? 0 : 8
        columns: 4
        uniformCellWidths: true
        columnSpacing: 8
        rowSpacing: 8

        Repeater {
            model: root.monolithSchemes
            SchemeTile {
                required property var modelData
                schemeObj: modelData
            }
        }
    }

    Text {
        visible: root.communitySchemes.length > 0
        text: "COMMUNITY"
        color: Theme.text_secondary
        font.family: Theme.font_family
        font.pixelSize: 11
        font.weight: Font.DemiBold
        font.letterSpacing: 0.99
        Layout.leftMargin: 12
        Layout.topMargin: 12
        Layout.bottomMargin: 4
    }

    GridLayout {
        visible: root.communitySchemes.length > 0
        Layout.fillWidth: true
        Layout.bottomMargin: 8
        columns: 4
        uniformCellWidths: true
        columnSpacing: 8
        rowSpacing: 8

        Repeater {
            model: root.communitySchemes
            SchemeTile {
                required property var modelData
                schemeObj: modelData
            }
        }
    }

    // Custom 3-seed palette editor (.scheme-custom)
    RowLayout {
        visible: root.value === "custom"
        Layout.fillWidth: true
        Layout.topMargin: 8
        Layout.leftMargin: 4
        Layout.rightMargin: 4
        Layout.bottomMargin: 4
        spacing: 14

        Repeater {
            model: [
                { key: "customAccent", label: "Accent", val: root.customSeeds.accent },
                { key: "customBackground", label: "Background", val: root.customSeeds.background },
                { key: "customText", label: "Text", val: root.customSeeds.text }
            ]

            RowLayout {
                id: seedRow
                required property var modelData
                spacing: 8
                Layout.fillWidth: true

                SettingsColorField {
                    label: "Custom " + seedRow.modelData.label.toLowerCase() + " colour"
                    value: seedRow.modelData.val
                    fallback: seedRow.modelData.val
                    allowClear: false
                    recentColors: root.recentColors
                    anchorRoot: root.anchorRoot
                    onChangeColor: function(hex) {
                        let p = {};
                        p[seedRow.modelData.key] = hex;
                        root.patchSetting(p);
                    }
                    onRecentAdded: function(hex) { root.recentAdded(hex); }
                }

                ColumnLayout {
                    spacing: 1
                    Text {
                        text: seedRow.modelData.label
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 13
                    }
                    Text {
                        text: seedRow.modelData.val
                        color: Theme.text_hint
                        font.family: Theme.mono_family
                        font.pixelSize: 11
                    }
                }
            }
        }

        SettingsButton {
            text: "Reset"
            variant: "quiet"
            onClicked: {
                root.patchSetting({ customAccent: "", customBackground: "", customText: "" });
            }
        }
    }
}
