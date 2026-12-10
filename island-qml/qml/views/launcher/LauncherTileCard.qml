pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0
import ".." as Views

// Tile card face (icon + label) shared by grid tiles and the lifted drag ghost.
Rectangle {
    id: card
    required property Views.LauncherView launcher

    function containsCard(p: point): bool {
        if (!contains(p))
            return false;
        const dx = Math.max(0, radius - Math.min(p.x, width - p.x));
        const dy = Math.max(0, radius - Math.min(p.y, height - p.y));
        return dx * dx + dy * dy <= radius * radius;
    }
    property var item
    property bool hot: false
    property bool hovered: false
    property bool disabledLook: false
    property bool ghost: false
    readonly property string view: item ? card.launcher.viewOf(item) : ""
    radius: 12
    color: ghost ? Qt.lighter(Theme.background, Theme.is_light ? 1 : 1.35)
        : (hot ? Theme.v_fill_hi : card.launcher.tileFill)
    border.width: 1
    border.color: ghost ? card.launcher.tileBorder : (hot ? (Theme.is_light ? Qt.alpha(Theme.text, 0.12) : Qt.rgba(1, 1, 1, 0.14)) : card.launcher.tileBorder)
    Column {
        anchors.centerIn: parent
        spacing: 10
        opacity: card.disabledLook ? .45 : 1
        IslandIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            name: card.launcher.icons[card.view] || "grid"
            size: 24
            tintColor: card.launcher.ink(card.view)
            hovered: card.hovered
        }
        Text {
            width: 92
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: card.item ? card.launcher.nameOf(card.item) : ""
            color: Theme.text
            font.family: Theme.font_family
            font.pixelSize: 11
            font.weight: Font.Medium
            lineHeightMode: Text.FixedHeight
            lineHeight: 13.2
        }
    }
}
