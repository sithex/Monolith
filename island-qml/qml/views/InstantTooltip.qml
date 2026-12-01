pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Window
import com.monolith.island 1.0

// Instant tooltip (Tauri InstantTooltip.tsx + controls.css:62-67).
// Purely visual: no MouseArea, no delay timer, no fade. Paints in the window overlay
// above the island panel without clipping or altering the window input region.
Item {
    id: root
    property string text: ""
    property Item target: parent
    property bool shown: false
    property string side: "below" // "below" | "left" | "right"

    readonly property bool active: shown && text.length > 0 && target !== null && target.visible && Shell.mode !== "still" && overlayRoot !== null
    readonly property Item overlayRoot: {
        const ref = target || root;
        if (!ref)
            return null;
        return Controls.Overlay.overlay || (ref.Window.window ? ref.Window.window.contentItem : null);
    }

    visible: false
    width: 0
    height: 0

    function reposition() {
        const overlay = overlayRoot;
        if (!active || !overlay || !target)
            return;
        const gap = 6;
        const inset = 8;
        const boundsW = overlay.width;
        const boundsH = overlay.height;
        if (boundsW <= 2 * inset || boundsH <= 2 * inset)
            return;
        const p1 = target.mapToItem(overlay, 0, 0);
        const p2 = target.mapToItem(overlay, target.width, target.height);
        const btnLeft = Math.min(p1.x, p2.x);
        const btnTop = Math.min(p1.y, p2.y);
        const btnRight = Math.max(p1.x, p2.x);
        const btnBottom = Math.max(p1.y, p2.y);
        const btnW = btnRight - btnLeft;
        const btnH = btnBottom - btnTop;

        const maxW = boundsW - 2 * inset;
        tip.maxBubbleWidth = maxW;
        const w = Math.min(tip.implicitWidth, maxW);
        const h = tip.height;

        const clampX = x => Math.max(inset, Math.min(boundsW - w - inset, x));
        const clampY = y => Math.max(inset, Math.min(boundsH - h - inset, y));
        const centredY = clampY(btnTop + (btnH - h) / 2);

        if (side === "left" && btnLeft - gap - w >= inset) {
            tip.x = btnLeft - gap - w;
            tip.y = centredY;
            return;
        }
        if (side === "right" && btnRight + gap + w <= boundsW - inset) {
            tip.x = btnRight + gap;
            tip.y = centredY;
            return;
        }
        const below = btnBottom + gap;
        const above = btnTop - gap - h;
        const y = (below + h <= boundsH - inset || above < inset) ? clampY(below) : above;
        tip.x = clampX(btnLeft + (btnW - w) / 2);
        tip.y = y;
    }

    onActiveChanged: if (active) reposition()
    onTextChanged: if (active) reposition()
    onSideChanged: if (active) reposition()
    onTargetChanged: if (active) reposition()

    Rectangle {
        id: tip
        property real maxBubbleWidth: 320
        parent: root.active ? root.overlayRoot : root
        visible: root.active
        z: 10000
        implicitWidth: Math.ceil(label.implicitWidth) + 18
        implicitHeight: Math.ceil(label.implicitHeight) + 10
        width: Math.min(implicitWidth, maxBubbleWidth)
        height: implicitHeight
        radius: 6
        color: Theme.background
        border.width: 1
        border.color: Theme.v_stroke_hi

        onWidthChanged: if (root.active) root.reposition()
        onHeightChanged: if (root.active) root.reposition()

        Text {
            id: label
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 9
            anchors.rightMargin: 9
            anchors.topMargin: 5
            text: root.text
            color: Theme.text
            font.family: Theme.font_family
            font.pixelSize: 13
            lineHeight: 1.3
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            textFormat: Text.PlainText
        }
    }
}
