pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import com.monolith.island 1.0
import "notices" as N

Item {
    id: root
    property bool forceViewPager: false
    property var savedSettingsState: ({ currentTab: "general", query: "", contentY: 0, recentColors: [] })
    property var savedCalendarState: ({ contentY: 0 })
    property var savedQuickInfoState: ({ contentY: 0 })

    // P6 (lane B): shared latest-value state for the view pages
    ViewData {
        id: p6Data
    }
    Loader {
        id: p6TestLoader
        active: Backend.test_mode === "p6-render"
        sourceComponent: Component {
            P6Test {
                viewData: p6Data
                commandPalette: p6PaletteLoader.item
            }
        }
    }

    readonly property alias notices: noticeState
    N.NoticeController {
        id: noticeState
    }

    x: Shell.panel_x
    y: Shell.panel_y
    width: Shell.panel_w
    height: Shell.panel_h
    visible: !(Shell.panel_anchor && Shell.mode === "still" && Shell.arrived)
    opacity: Shell.hand_off_fade

    // Offscreen rounded rectangle mask used by MultiEffect during morph and open
    Item {
        id: surfaceMask
        width: root.width
        height: root.height
        visible: false
        layer.enabled: true
        layer.smooth: true

        Rectangle {
            anchors.fill: parent
            radius: Shell.radius
            color: "#ffffff"
        }
    }

    // Native notch silhouette while morphing near top panel
    Shape {
        id: notchSkin
        anchors.fill: parent
        visible: Shell.is_notching
        z: -1
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: {
                var p = Shell.notch_progress;
                var a = Qt.color(Theme.background);
                var b = Qt.color(Theme.panel_clock_color);
                return Qt.rgba(
                    a.r * (1.0 - p) + b.r * p,
                    a.g * (1.0 - p) + b.g * p,
                    a.b * (1.0 - p) + b.b * p,
                    1.0
                );
            }
            strokeColor: Theme.notch_border_enabled ? Theme.notch_border_color : "transparent"
            strokeWidth: Theme.notch_border_enabled ? Theme.notch_border_width : 0
            PathSvg {
                path: Shell.notch_path || ""
            }
        }
    }

    // Rounded-clipped body (MultiEffect guarantees pixel-exact corner clipping at all morph heights)
    Item {
        id: clippedBody
        anchors.fill: parent
        layer.enabled: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: surfaceMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 0.0
        }

        // Light glass follows the fixed 26–146 px smoothstep lip in Tauri's
        // surface.css. Do not stretch the transition down the whole view.
        Rectangle {
            id: lightBody
            width: parent.width
            height: Math.max(146, parent.height)
            visible: Theme.is_light && !Shell.is_notching
            readonly property color base: Qt.color(Theme.background)
            readonly property real cut: Theme.translucent && Shell.mode !== "still"
                ? Shell.glass_open * Theme.glass_strength : 0
            function shade(fraction: real): color {
                return Qt.rgba(base.r, base.g, base.b, 1 - fraction * cut);
            }
            gradient: Gradient {
                GradientStop { position: 0; color: lightBody.base }
                GradientStop { position: 26 / lightBody.height; color: lightBody.base }
                GradientStop { position: 38 / lightBody.height; color: lightBody.shade(0.028) }
                GradientStop { position: 50 / lightBody.height; color: lightBody.shade(0.104) }
                GradientStop { position: 62 / lightBody.height; color: lightBody.shade(0.216) }
                GradientStop { position: 74 / lightBody.height; color: lightBody.shade(0.352) }
                GradientStop { position: 86 / lightBody.height; color: lightBody.shade(0.5) }
                GradientStop { position: 98 / lightBody.height; color: lightBody.shade(0.648) }
                GradientStop { position: 110 / lightBody.height; color: lightBody.shade(0.784) }
                GradientStop { position: 122 / lightBody.height; color: lightBody.shade(0.896) }
                GradientStop { position: 134 / lightBody.height; color: lightBody.shade(0.972) }
                GradientStop { position: 146 / lightBody.height; color: lightBody.shade(1) }
            }
        }
        // Preserve the existing dark-skin rendering.
        Rectangle {
            anchors.fill: parent
            visible: !Theme.is_light && !Shell.is_notching
            color: "transparent"

            gradient: Gradient {
                GradientStop {
                    position: 0.0
                    color: Theme.background
                }
                GradientStop {
                    position: Math.min(0.95, 26.0 / Math.max(42.0, root.height))
                    color: Theme.background
                }
                GradientStop {
                    position: Math.min(0.98, 86.0 / Math.max(100.0, root.height))
                    color: {
                        var bg = Qt.color(Theme.background);
                        var cut = Theme.translucent && Shell.mode !== "still"
                            ? Shell.glass_open * Theme.glass_strength * 0.5
                            : 0.0;
                        return Qt.rgba(bg.r, bg.g, bg.b, Math.max(0.05, 1.0 - cut));
                    }
                }
                GradientStop {
                    position: 1.0
                    color: {
                        var bg = Qt.color(Theme.background);
                        var cut = Theme.translucent && Shell.mode !== "still"
                            ? Shell.glass_open * Theme.glass_strength
                            : 0.0;
                        return Qt.rgba(bg.r, bg.g, bg.b, Math.max(0.05, 1.0 - cut));
                    }
                }
            }
        }

        // Hairline border inside rounded clip
        Rectangle {
            anchors.fill: parent
            radius: Shell.radius
            visible: !Shell.is_notching && Theme.island_border !== "transparent"
            color: "transparent"
            border.width: 1
            border.color: Theme.island_border
        }

        // Pointer tracking (hover open / collapse / standalone click)
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton
            propagateComposedEvents: true
            onEntered: Shell.set_pointer_inside(true)
            onExited: Shell.set_pointer_inside(false)
            onClicked: function(mouse) {
                if (Shell.mode !== "large") {
                    Shell.pin_island();
                } else {
                    mouse.accepted = false;
                }
            }
        }

        // Content wrapper
        Item {
            id: contentWrap
            anchors.fill: parent

            Topline {
                id: topline
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
            }

            readonly property bool hoverNoticeActive: Boolean((p6Data.approval && (p6Data.approval.prompt || p6Data.approval.waitingUnknown)) || p6Data.shownPopups.length > 0)

            // P6 (lane B): approval notice / notification popup in the hover surface (lazy)
            Loader {
                id: hoverNoticeLoader
                active: (Shell.mode === "hover" && contentWrap.hoverNoticeActive) || Backend.test_mode === "p6-render"
                visible: Shell.mode === "hover" && contentWrap.hoverNoticeActive
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: topline.bottom
                anchors.margins: 12
                sourceComponent: Component {
                    HoverNotice {
                        viewData: p6Data
                    }
                }
            }

            Loader {
                active: Shell.mode === "hover" && noticeState.seeded && !contentWrap.hoverNoticeActive
                visible: active
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: topline.bottom
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                sourceComponent: Component {
                    N.PreviewNotice {
                        notices: noticeState
                    }
                }
            }
            Loader {
                anchors.fill: parent
                active: noticeState.errorText !== ""
                visible: active
                sourceComponent: Component {
                    N.ErrorNotice {
                        notices: noticeState
                    }
                }
            }

            // Hover preview card (placeholder until the first island state arrives)
            Item {
                visible: Shell.mode === "hover" && !noticeState.seeded && !contentWrap.hoverNoticeActive
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: topline.bottom
                anchors.bottom: parent.bottom
                anchors.margins: 16

                Column {
                    anchors.fill: parent
                    spacing: 10

                    Text {
                        text: "Monolith"
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 18
                        font.weight: Font.DemiBold
                    }
                    Text {
                        text: Shell.unread > 0
                            ? (Shell.unread + " unread notifications")
                            : "Click to open Hermes island"
                        color: Theme.text_secondary
                        font.family: Theme.font_family
                        font.pixelSize: 13
                    }
                }
            }

            // Large open ViewPager content (loaded on open/hover, unloaded after 4s idle closed)
            Loader {
                id: viewPagerLoader
                property bool lingering: false
                readonly property bool shouldLoad: Shell.mode !== "still" || root.forceViewPager || String(Backend.test_mode).indexOf("p5-") === 0
                active: shouldLoad || lingering
                visible: Shell.mode === "large"
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: topline.bottom
                anchors.bottom: parent.bottom
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                anchors.bottomMargin: 10
                Component.onCompleted: {
                    if (shouldLoad) lingering = true;
                }
                onShouldLoadChanged: {
                    if (shouldLoad) {
                        lingering = true;
                        pagerReleaseTimer.stop();
                    } else if (active) {
                        pagerReleaseTimer.restart();
                    }
                }
                Timer {
                    id: pagerReleaseTimer
                    interval: 4200
                    repeat: false
                    onTriggered: {
                        viewPagerLoader.lingering = false;
                        Shell.release_caches();
                    }
                }
                sourceComponent: Component {
                    ViewPager {
                        viewData: p6Data
                        p8Notices: noticeState
                        savedSettingsState: root.savedSettingsState
                        savedCalendarState: root.savedCalendarState
                        savedQuickInfoState: root.savedQuickInfoState
                    }
                }
            }

            Shortcut {
                sequence: "Ctrl+K"
                context: Qt.WindowShortcut
                enabled: Shell.mode === "large"
                onActivated: {
                    const pal = p6PaletteLoader.item as CommandPalette;
                    if (pal) {
                        if (pal.open) pal.close();
                        else pal.show();
                    } else {
                        Shell.report_palette_open(true);
                    }
                }
            }

            // P6 (lane B): command palette overlay (loaded on demand)
            Loader {
                id: p6PaletteLoader
                anchors.fill: parent
                property bool sticky: false
                readonly property bool shouldKeep: Shell.mode === "large" && (Shell.palette_open || sticky)
                active: shouldKeep || Backend.test_mode === "p6-render"
                onShouldKeepChanged: {
                    if (Shell.palette_open) {
                        sticky = true;
                        paletteReleaseTimer.stop();
                    } else if (sticky) {
                        paletteReleaseTimer.restart();
                    }
                }
                Connections {
                    target: Shell
                    function onPalette_openChanged() {
                        if (Shell.palette_open) {
                            p6PaletteLoader.sticky = true;
                            paletteReleaseTimer.stop();
                        } else if (p6PaletteLoader.sticky) {
                            paletteReleaseTimer.restart();
                        }
                    }
                }
                Timer {
                    id: paletteReleaseTimer
                    interval: 4000
                    repeat: false
                    onTriggered: p6PaletteLoader.sticky = false
                }
                sourceComponent: Component {
                    CommandPalette {
                        viewData: p6Data
                    }
                }
            }
        }
    }
}
