pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import com.monolith.island 1.0

Item {
    id: root

    property string label: ""
    property string value: ""
    property string fallback: "#769bff"
    property bool allowClear: true
    property real swatchWidth: 34
    property real swatchHeight: 22
    property bool disabled: false
    property var presets: []
    property var recentColors: []
    property Item anchorRoot: null

    signal changeColor(string hex)
    signal recentAdded(string hex)

    implicitWidth: row.implicitWidth
    implicitHeight: row.implicitHeight

    readonly property string effectiveHex: normalizeHex(value) || normalizeHex(fallback) || "#769bff"
    readonly property bool isInherited: normalizeHex(value) === ""

    function normalizeHex(raw) {
        let s = String(raw || "").trim().toUpperCase();
        if (/^#[0-9A-F]{6}$/.test(s)) return s;
        if (/^[0-9A-F]{6}$/.test(s)) return "#" + s;
        if (/^#[0-9A-F]{3}$/.test(s)) {
            return "#" + s[1] + s[1] + s[2] + s[2] + s[3] + s[3];
        }
        return "";
    }

    function hsvToHex(h, s, v) {
        let hue = ((h % 360) + 360) % 360;
        let sat = Math.max(0, Math.min(1, s));
        let val = Math.max(0, Math.min(1, v));
        let c = val * sat;
        let x = c * (1 - Math.abs((hue / 60) % 2 - 1));
        let m = val - c;
        let r1 = 0, g1 = 0, b1 = 0;
        if (hue < 60) { r1 = c; g1 = x; }
        else if (hue < 120) { r1 = x; g1 = c; }
        else if (hue < 180) { g1 = c; b1 = x; }
        else if (hue < 240) { g1 = x; b1 = c; }
        else if (hue < 300) { r1 = x; b1 = c; }
        else { r1 = c; b1 = x; }
        let toHex = function(n) {
            let clamped = Math.max(0, Math.min(255, Math.round((n + m) * 255)));
            let s2 = clamped.toString(16).toUpperCase();
            return s2.length === 1 ? "0" + s2 : s2;
        };
        return "#" + toHex(r1) + toHex(g1) + toHex(b1);
    }

    function hexToHsv(hex) {
        let h6 = normalizeHex(hex) || "#769BFF";
        let r = parseInt(h6.slice(1, 3), 16) / 255;
        let g = parseInt(h6.slice(3, 5), 16) / 255;
        let b = parseInt(h6.slice(5, 7), 16) / 255;
        let max = Math.max(r, g, b);
        let min = Math.min(r, g, b);
        let d = max - min;
        let hue = 0;
        if (d > 0) {
            if (max === r) hue = 60 * (((g - b) / d) % 6);
            else if (max === g) hue = 60 * (((b - r) / d) + 2);
            else hue = 60 * (((r - g) / d) + 4);
        }
        if (hue < 0) hue += 360;
        return {
            h: hue,
            s: max === 0 ? 0 : d / max,
            v: max,
            r: Math.round(r * 255),
            g: Math.round(g * 255),
            b: Math.round(b * 255)
        };
    }

    readonly property var appleGridColors: [
        "#FFFFFF", "#EBEBEB", "#D6D6D6", "#C2C2C2", "#ADADAD", "#999999", "#858585", "#707070", "#5C5C5C", "#474747", "#333333", "#000000",
        "#003366", "#336699", "#3366CC", "#003399", "#000099", "#0000CC", "#000066", "#333366", "#663399", "#660099", "#330066", "#330033",
        "#006699", "#0099CC", "#0066CC", "#0033CC", "#0000FF", "#3333FF", "#333399", "#6633CC", "#9933CC", "#9900CC", "#6600CC", "#660066",
        "#0099CC", "#00CCFF", "#0099FF", "#0066FF", "#3366FF", "#6666FF", "#6666CC", "#9966CC", "#CC66FF", "#CC33FF", "#9900FF", "#990099",
        "#33CCCC", "#66FFFF", "#33CCFF", "#3399FF", "#6699FF", "#9999FF", "#9999CC", "#CC99FF", "#FF99FF", "#FF66FF", "#CC00FF", "#CC00CC",
        "#66CCCC", "#99FFFF", "#66CCFF", "#6699FF", "#99CCFF", "#CCCCFF", "#CC99CC", "#FFCCFF", "#FF99FF", "#FF66FF", "#FF33FF", "#FF00FF",
        "#99CCCC", "#CCFFFF", "#99CCFF", "#9999FF", "#CCCCFF", "#FFFFFF", "#FFCCFF", "#FF99FF", "#FF66FF", "#FF00FF", "#CC00CC", "#990099",
        "#CCFFCC", "#FFFFCC", "#FFFF99", "#FFFF66", "#FFFF33", "#FFFF00", "#FFCC00", "#FF9900", "#FF6600", "#FF3300", "#FF0000", "#CC0000",
        "#99FF99", "#CCFF99", "#CCCC66", "#CCCC33", "#CCCC00", "#CC9900", "#CC6600", "#CC3300", "#CC0000", "#990000", "#660000", "#330000",
        "#66FF66", "#99FF66", "#99CC66", "#99CC33", "#999900", "#996600", "#993300", "#990000", "#660000", "#330000", "#000000", "#000000",
        "#33FF33", "#66FF33", "#66CC33", "#669933", "#666600", "#663300", "#660000", "#330000", "#000000", "#000000", "#000000", "#000000",
        "#00FF00", "#33FF00", "#33CC00", "#339900", "#336600", "#333300", "#330000", "#000000", "#000000", "#000000", "#000000", "#000000"
    ]

    readonly property var gridColors: pickerPopup.visible ? appleGridColors : []

    property real dockedAnchorY: 200
    property string dockedSide: "right"

    function computeDock() {
        const panelW = 280;
        const gap = 14;
        const margin = 8;
        const ov = pickerPopup.parent;
        const vw = ov ? ov.width : (Shell.viewport_w || 1180);
        const vh = ov ? ov.height : (Shell.viewport_h || 800);
        const w = Math.max(1, Math.min(panelW, vw - 2 * margin));
        const h = Math.max(1, Math.min(420, Math.max(240, pickerPopup.implicitHeight || 396), vh - 2 * margin));
        const clampX = function(vx) { return Math.max(margin, Math.min(vx, vw - w - margin)); };
        const clampY = function(vy) { return Math.max(margin, Math.min(vy, vh - h - margin)); };

        const islX = Number(Shell.panel_x || 0);
        const islY = Number(Shell.panel_y || 0);
        const islW = Number(Shell.panel_w || 0);
        const islH = Number(Shell.panel_h || 0);
        if (islW <= 0 || islH <= 0) {
            return { x: clampX(vw - w - margin), y: margin, width: w, side: "inside" };
        }
        let left = islX;
        let right = islX + islW;
        const islRight = right;
        const islBottom = islY + islH;
        try {
            const btns = JSON.parse(Shell.side_buttons_json || "[]");
            for (let i = 0; i < btns.length; ++i) {
                const b = btns[i];
                if (!b || Number(b.y) >= islBottom) continue;
                const bx = Number(b.x || 0);
                const bw = Number(b.width || 0);
                if (bx >= islRight - 1) right = Math.max(right, bx + bw);
                if (bx + bw <= left + 1) left = Math.min(left, bx);
            }
        } catch (e) {}

        const ay = dockedAnchorY;
        const y = clampY(Math.max(islY, Math.min(ay - 70, islBottom - h)));
        if (right + gap + w <= vw - margin) {
            return { x: right + gap, y: y, width: w, side: "right" };
        }
        if (left - gap - w >= margin) {
            return { x: left - gap - w, y: y, width: w, side: "left" };
        }
        return { x: clampX(islRight - w - 12), y: y, width: w, side: "inside" };
    }

    function openPicker() {
        if (disabled) return;
        const ov = Overlay.overlay;
        if (ov) {
            let pt = swatchBtn.mapToItem(ov, swatchBtn.width / 2, swatchBtn.height / 2);
            dockedAnchorY = pt.y;
        }
        let hsv = hexToHsv(effectiveHex);
        pickerPopup.tabIndex = 0;
        pickerPopup.hue = hsv.h;
        pickerPopup.sat = hsv.s;
        pickerPopup.val = hsv.v;
        pickerPopup.hexDraft = effectiveHex;
        pickerPopup.open();
    }

    Connections {
        target: Shell
        function onModeChanged() {
            if (Shell.mode !== "large" && pickerPopup.visible) pickerPopup.close();
        }
    }

    Row {
        id: row
        spacing: 6

        Rectangle {
            id: swatchBtn
            width: root.swatchWidth
            height: root.swatchHeight
            radius: 7
            color: root.effectiveHex
            opacity: root.disabled ? 0.45 : (root.isInherited ? 0.76 : 1.0)
            border.width: root.isInherited ? 1.5 : 1
            border.color: swatchArea.containsMouse ? Theme.primary : Theme.border

            Rectangle {
                visible: root.isInherited
                anchors.centerIn: parent
                width: parent.width - 6
                height: 1.5
                rotation: -20
                color: Qt.rgba(1, 1, 1, 0.45)
            }

            MouseArea {
                id: swatchArea
                anchors.fill: parent
                hoverEnabled: true
                enabled: !root.disabled
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: pickerPopup.visible ? pickerPopup.close() : root.openPicker()
            }
        }

        SettingsButton {
            visible: root.allowClear && !root.isInherited
            text: "Reset"
            variant: "quiet"
            controlEnabled: !root.disabled
            onClicked: root.changeColor("")
        }
    }

    Popup {
        id: pickerPopup
        modal: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        padding: 12
        parent: Overlay.overlay
        readonly property var dockPos: root.computeDock()
        width: dockPos.width
        x: dockPos.x
        y: dockPos.y

        property int tabIndex: 0
        property real hue: 220
        property real sat: 0.65
        property real val: 0.9
        property string hexDraft: "#769BFF"

        readonly property string liveHex: root.hsvToHex(hue, sat, val)

        // The docked picker sits beside the island, outside its input region: report it as an
        // island extension so clicks reach it instead of the desktop (Tauri geometry.ts).
        readonly property string extensionId: "colour-picker:" + root.label
        function reportExtension() {
            Shell.report_extension(extensionId, visible, x, y, width, height);
        }
        onVisibleChanged: reportExtension()
        onXChanged: if (visible) reportExtension()
        onYChanged: if (visible) reportExtension()
        onWidthChanged: if (visible) reportExtension()
        onHeightChanged: if (visible) reportExtension()
        Component.onDestruction: Shell.report_extension(extensionId, false, 0, 0, 0, 0)

        function commitHex(hex) {
            let n = root.normalizeHex(hex);
            if (!n) return;
            let hsv = root.hexToHsv(n);
            hue = hsv.h;
            sat = hsv.s;
            val = hsv.v;
            hexDraft = n;
            root.changeColor(n);
            root.recentAdded(n);
        }

        onClosed: {
            let n = root.normalizeHex(hexDraft);
            if (n && n === liveHex) root.recentAdded(n);
        }

        background: Rectangle {
            color: Theme.raised
            radius: 14
            border.width: 1
            border.color: Theme.border
        }

        contentItem: Loader {
            id: popupBodyLoader
            active: pickerPopup.visible
            sourceComponent: popupBodyComp
        }

        Component {
            id: popupBodyComp

            ColumnLayout {
                spacing: 10

            // Top bar: label + Follow skin + Done
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                    text: root.label
                    color: Theme.text
                    font.family: Theme.font_family
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                SettingsButton {
                    visible: root.allowClear
                    text: "Follow skin"
                    variant: "quiet"
                    onClicked: {
                        root.changeColor("");
                        pickerPopup.close();
                    }
                }

                SettingsButton {
                    text: "Done"
                    variant: "quiet"
                    onClicked: pickerPopup.close()
                }
            }

            // Segmented tabs: Grid / Spectrum / Sliders
            RowLayout {
                Layout.fillWidth: true
                spacing: 2

                Repeater {
                    model: ["Grid", "Spectrum", "Sliders"]
                    Rectangle {
                        id: tabBtn
                        required property string modelData
                        required property int index
                        Layout.fillWidth: true
                        Layout.preferredHeight: 26
                        radius: 7
                        color: pickerPopup.tabIndex === tabBtn.index ? Theme.surface : Theme.v_fill_soft
                        border.width: pickerPopup.tabIndex === tabBtn.index ? 1 : 0
                        border.color: Theme.border

                        Text {
                            anchors.centerIn: parent
                            text: tabBtn.modelData
                            color: pickerPopup.tabIndex === tabBtn.index ? Theme.text : Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: pickerPopup.tabIndex = tabBtn.index
                        }
                    }
                }
            }

            // Tab 0: Grid 12x12
            Grid {
                visible: pickerPopup.tabIndex === 0
                Layout.fillWidth: true
                columns: 12
                spacing: 2

                Repeater {
                    model: root.gridColors
                    Rectangle {
                        id: gridCell
                        required property string modelData
                        readonly property bool picked: root.effectiveHex === modelData
                        width: 17
                        height: 14
                        radius: 2
                        color: modelData
                        border.width: picked ? 2 : 0
                        border.color: "#ffffff"

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: pickerPopup.commitHex(gridCell.modelData)
                        }
                    }
                }
            }

            // Tab 1: Spectrum (SV field + Hue bar)
            ColumnLayout {
                visible: pickerPopup.tabIndex === 1
                Layout.fillWidth: true
                spacing: 8

                Item {
                    id: svField
                    Layout.fillWidth: true
                    Layout.preferredHeight: 124
                    readonly property real radius: 8

                    Rectangle {
                        id: svMask
                        visible: false
                        width: svField.width
                        height: svField.height
                        radius: svField.radius
                        layer.enabled: true
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: svField.radius
                        color: root.hsvToHex(pickerPopup.hue, 1, 1)
                        layer.enabled: true
                        layer.effect: MultiEffect {
                            maskEnabled: true
                            maskSource: svMask
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 0.2
                        }

                        Rectangle {
                            anchors.fill: parent
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: "#ffffffff" }
                                GradientStop { position: 1.0; color: "#00ffffff" }
                            }
                        }

                        Rectangle {
                            anchors.fill: parent
                            gradient: Gradient {
                                orientation: Gradient.Vertical
                                GradientStop { position: 0.0; color: "#00000000" }
                                GradientStop { position: 1.0; color: "#ff000000" }
                            }
                        }
                    }

                    Rectangle {
                        x: Math.max(0, Math.min(svField.width - width, pickerPopup.sat * svField.width - width / 2))
                        y: Math.max(0, Math.min(svField.height - height, (1 - pickerPopup.val) * svField.height - height / 2))
                        width: 12
                        height: 12
                        radius: 6
                        color: "transparent"
                        border.width: 2
                        border.color: "#ffffff"
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.CrossCursor
                        function updateFromMouse(mx, my) {
                            pickerPopup.sat = Math.max(0, Math.min(1, mx / Math.max(1, svField.width)));
                            pickerPopup.val = Math.max(0, Math.min(1, 1 - my / Math.max(1, svField.height)));
                            let nh = pickerPopup.liveHex;
                            pickerPopup.hexDraft = nh;
                            root.changeColor(nh);
                        }
                        onPressed: function(mouse) { updateFromMouse(mouse.x, mouse.y); }
                        onPositionChanged: function(mouse) { if (pressed) updateFromMouse(mouse.x, mouse.y); }
                        onReleased: root.recentAdded(pickerPopup.liveHex)
                    }
                }

                Rectangle {
                    id: hueBar
                    Layout.fillWidth: true
                    Layout.preferredHeight: 14
                    radius: 7
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.00; color: "#ff0000" }
                        GradientStop { position: 0.17; color: "#ffff00" }
                        GradientStop { position: 0.33; color: "#00ff00" }
                        GradientStop { position: 0.50; color: "#00ffff" }
                        GradientStop { position: 0.67; color: "#0000ff" }
                        GradientStop { position: 0.83; color: "#ff00ff" }
                        GradientStop { position: 1.00; color: "#ff0000" }
                    }

                    Rectangle {
                        x: Math.max(0, Math.min(hueBar.width - width, (pickerPopup.hue / 360) * hueBar.width - width / 2))
                        anchors.verticalCenter: parent.verticalCenter
                        width: 10
                        height: 16
                        radius: 5
                        color: "transparent"
                        border.width: 2
                        border.color: "#ffffff"
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        function updateHue(mx) {
                            pickerPopup.hue = Math.max(0, Math.min(359, Math.round((mx / Math.max(1, hueBar.width)) * 360)));
                            let nh = pickerPopup.liveHex;
                            pickerPopup.hexDraft = nh;
                            root.changeColor(nh);
                        }
                        onPressed: function(mouse) { updateHue(mouse.x); }
                        onPositionChanged: function(mouse) { if (pressed) updateHue(mouse.x); }
                        onReleased: root.recentAdded(pickerPopup.liveHex)
                    }
                }
            }

            // Tab 2: RGB Sliders + Hex input
            ColumnLayout {
                visible: pickerPopup.tabIndex === 2
                Layout.fillWidth: true
                spacing: 8

                readonly property var rgbObj: root.hexToHsv(pickerPopup.liveHex)

                function applyRgb(r, g, b) {
                    let toH = function(n) {
                        let h2 = Math.max(0, Math.min(255, Math.round(n))).toString(16).toUpperCase();
                        return h2.length === 1 ? "0" + h2 : h2;
                    };
                    pickerPopup.commitHex("#" + toH(r) + toH(g) + toH(b));
                }

                SettingsRange {
                    Layout.fillWidth: true
                    minimumValue: 0
                    maximumValue: 255
                    stepSize: 1
                    value: parent.rgbObj.r
                    unit: " R"
                    onCommitted: function(val, isFinal) { if (isFinal) parent.applyRgb(val, parent.rgbObj.g, parent.rgbObj.b); }
                }

                SettingsRange {
                    Layout.fillWidth: true
                    minimumValue: 0
                    maximumValue: 255
                    stepSize: 1
                    value: parent.rgbObj.g
                    unit: " G"
                    onCommitted: function(val, isFinal) { if (isFinal) parent.applyRgb(parent.rgbObj.r, val, parent.rgbObj.b); }
                }

                SettingsRange {
                    Layout.fillWidth: true
                    minimumValue: 0
                    maximumValue: 255
                    stepSize: 1
                    value: parent.rgbObj.b
                    unit: " B"
                    onCommitted: function(val, isFinal) { if (isFinal) parent.applyRgb(parent.rgbObj.r, parent.rgbObj.g, val); }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        text: "Hex"
                        color: Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 11
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 26
                        radius: 6
                        color: Theme.surface
                        border.width: 1
                        border.color: hexInput.activeFocus ? Theme.primary : Theme.border

                        TextInput {
                            id: hexInput
                            anchors.fill: parent
                            anchors.margins: 6
                            verticalAlignment: TextInput.AlignVCenter
                            text: pickerPopup.hexDraft
                            color: Theme.text
                            font.family: Theme.mono_family
                            font.pixelSize: 11
                            onTextEdited: {
                                pickerPopup.hexDraft = text;
                                let n = root.normalizeHex(text);
                                if (n) {
                                    let hsv = root.hexToHsv(n);
                                    pickerPopup.hue = hsv.h;
                                    pickerPopup.sat = hsv.s;
                                    pickerPopup.val = hsv.v;
                                    root.changeColor(n);
                                }
                            }
                        }
                    }
                }
            }

            // Recent / Theme presets footer
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                visible: root.presets.length > 0 || root.recentColors.length > 0

                Rectangle {
                    Layout.preferredWidth: 24
                    Layout.preferredHeight: 24
                    radius: 6
                    color: root.effectiveHex
                    border.width: 1
                    border.color: Theme.border
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 4

                    Repeater {
                        model: root.recentColors.length > 0 ? root.recentColors.slice(0, 6) : root.presets.slice(0, 6)
                        Rectangle {
                            id: recentSwatch
                            required property string modelData
                            width: 18
                            height: 18
                            radius: 5
                            color: modelData
                            border.width: root.effectiveHex === root.normalizeHex(modelData) ? 2 : 1
                            border.color: root.effectiveHex === root.normalizeHex(modelData) ? "#ffffff" : Theme.border

                            MouseArea {
                                id: swatchMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: pickerPopup.commitHex(recentSwatch.modelData)
                            }

                            InstantTooltip {
                                target: recentSwatch
                                text: recentSwatch.modelData
                                shown: swatchMouse.containsMouse && !swatchMouse.pressed
                            }
                        }
                    }
                }
            }
        }
        }
    }
}
