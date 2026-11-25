pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "views" as P8
import com.monolith.island 1.0

Item {
    id: root
    property var p8Notices: null

    readonly property var schemes: {
        try {
            return JSON.parse(Theme.schemes_json || "[]");
        } catch (e) {
            return [];
        }
    }

    readonly property var allViews: [
        "terminal", "launcher", "settings", "monitor", "ai", "agents",
        "notifications", "clipboard", "music", "timer", "calendar",
        "scratchpad", "downloads", "brightness", "mixer", "updates",
        "quickInfo", "shelf", "controls", "autoclicker"
    ]

    readonly property var labelsMap: {
        try {
            return JSON.parse(Shell.view_labels_json || "{}");
        } catch (e) {
            return {};
        }
    }

    // IslandShell chrome: header (back/terminal icon + animated view title + spacer)
    ColumnLayout {
        anchors.fill: parent
        spacing: 8

        Item {
            id: titleRow
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            // Under the native notch the title row shares the top clock strip cleanly
            Layout.topMargin: Shell.has_native_pill ? -42 : 0
            z: 2

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Shell.has_native_pill ? 10 : 12
                anchors.rightMargin: Shell.has_native_pill ? 58 : 12
                spacing: 8

                MouseArea {
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 28
                    cursorShape: Shell.is_home ? Qt.ArrowCursor : Qt.PointingHandCursor
                    onClicked: {
                        if (!Shell.is_home) {
                            Shell.go_back();
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 8
                        color: parent.containsMouse && !Shell.is_home ? Theme.v_hover : "transparent"

                        IslandIcon {
                            anchors.centerIn: parent
                            name: Shell.is_home ? "terminal" : "back"
                            size: 16
                            tintColor: Theme.text
                        }
                    }
                }

                Text {
                    text: Shell.view_label
                    color: Theme.text
                    font.family: Theme.font_family
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    opacity: titleFade.textOpacity
                }

                Item {
                    id: titleFade
                    property real textOpacity: 1.0
                    Connections {
                        target: Shell
                        function onViewChanged() {
                            if (!Theme.reduce_motion) {
                                titleFade.textOpacity = 0.25;
                                titleRevealAnim.restart();
                            }
                        }
                    }
                    NumberAnimation {
                        id: titleRevealAnim
                        target: titleFade
                        property: "textOpacity"
                        to: 1.0
                        duration: 200
                        easing.type: Easing.OutCubic
                    }
                }

                Item { Layout.fillWidth: true }
            }
        }

        // Swipe / pager stage
        Item {
            id: stage
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            transform: Translate {
                x: Shell.stage_offset_x
            }

            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: function(event) {
                    Shell.handle_wheel_delta(event.pixelDelta.x !== 0 ? event.pixelDelta.x : event.angleDelta.x,
                                             event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y,
                                             Date.now());
                }
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                propagateComposedEvents: true
                onPressed: function(mouse) {
                    Shell.begin_drag(mouse.x, mouse.y, Date.now());
                    mouse.accepted = false;
                }
                onPositionChanged: function(mouse) {
                    if (pressed) {
                        Shell.update_drag(mouse.x, mouse.y, Date.now());
                    }
                }
                onReleased: function(mouse) {
                    Shell.end_drag(mouse.x, mouse.y, false);
                }
                onCanceled: function() {
                    Shell.end_drag(0, 0, true);
                }
            }

            P8.MonitorView {
                anchors.fill: parent
                visible: Shell.view === "monitor"
                active: visible && !Shell.game_mode && (Backend.test_mode === "" || Backend.test_mode === "p8-render")
            }

            P8.UpdatesView {
                anchors.fill: parent
                visible: Shell.view === "updates"
                active: visible && (Backend.test_mode === "" || Backend.test_mode === "p8-render")
            }

            P8.P8AiStats {
                anchors.fill: parent
                visible: Shell.view === "ai"
                active: visible && !Shell.game_mode && (Backend.test_mode === "" || Backend.test_mode === "p8-render")
                onFailure: message => root.p8Notices?.fail(message)
            }

            P8.P8AgentRuns {
                anchors.fill: parent
                visible: Shell.view === "agents"
                active: visible && Backend.test_mode === ""
            }

            // Content card skeleton for active view (real views arrive in P5-P10)
            Rectangle {
                id: paneCard
                anchors.fill: parent
                visible: !["monitor", "updates", "ai", "agents"].includes(Shell.view)
                radius: 16
                color: Theme.v_fill
                border.width: 1
                border.color: Theme.v_stroke

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Rectangle {
                            Layout.preferredWidth: 34
                            Layout.preferredHeight: 34
                            radius: 10
                            color: Theme.v_fill_hi
                            border.width: 1
                            border.color: Theme.v_stroke

                            IslandIcon {
                                anchors.centerIn: parent
                                name: Shell.view_icon || "spark"
                                size: 18
                                tintColor: Theme.accent
                            }
                        }

                        ColumnLayout {
                            spacing: 2
                            Text {
                                text: Shell.view_label
                                color: Theme.text
                                font.family: Theme.font_family
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                            }
                            Text {
                                text: Shell.view === "terminal"
                                    ? "Monolith QML Shell — Terminal arrives in Phase 5"
                                    : (Shell.view === "settings"
                                        ? ("Theme: " + Theme.scheme_label + " • Press Esc or − to minimize")
                                        : ("Shell pane: " + Shell.view + " • Swipe / ← → to switch views"))
                                color: Theme.text_secondary
                                font.family: Theme.font_family
                                font.pixelSize: 12
                            }
                        }

                        Item { Layout.fillWidth: true }
                    }

                    // Theme switcher preview on Settings view (exercises all 29 schemes live)
                    Flow {
                        visible: Shell.view === "settings"
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: root.schemes

                            delegate: Rectangle {
                                id: schemeChip
                                required property var modelData
                                width: schemeLabelText.implicitWidth + 24
                                height: 26
                                radius: 13
                                color: schemeChip.modelData.id === Theme.scheme_id ? Theme.v_fill_hi : Theme.v_fill_soft
                                border.width: 1
                                border.color: schemeChip.modelData.id === Theme.scheme_id ? Theme.accent : Theme.v_stroke

                                Row {
                                    anchors.centerIn: parent
                                    spacing: 6

                                    Rectangle {
                                        width: 10
                                        height: 10
                                        radius: 5
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: schemeChip.modelData.accent
                                    }
                                    Text {
                                        id: schemeLabelText
                                        text: schemeChip.modelData.label
                                        color: Theme.text
                                        font.family: Theme.font_family
                                        font.pixelSize: 11
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Theme.select_scheme(schemeChip.modelData.id)
                                }
                            }
                        }
                    }

                    // View launcher chips on Apps view
                    Flow {
                        visible: Shell.view === "launcher"
                        Layout.fillWidth: true
                        spacing: 8

                        Repeater {
                            model: root.allViews

                            delegate: Rectangle {
                                id: viewChip
                                required property string modelData
                                width: tileLabel.implicitWidth + 22
                                height: 32
                                radius: 10
                                color: viewChip.modelData === Shell.view ? Theme.v_fill_hi : Theme.v_fill_soft
                                border.width: 1
                                border.color: viewChip.modelData === Shell.view ? Theme.accent : Theme.v_stroke

                                Text {
                                    id: tileLabel
                                    anchors.centerIn: parent
                                    text: root.labelsMap[viewChip.modelData] || viewChip.modelData
                                    color: Theme.text
                                    font.family: Theme.font_family
                                    font.pixelSize: 12
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Shell.select_view(viewChip.modelData)
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
                }
            }
        }
    }
}
