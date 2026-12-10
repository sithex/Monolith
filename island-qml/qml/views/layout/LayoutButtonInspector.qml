pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import ".." as Views
import "../settings"

// Action and removal controls for the selected side button.
// Selected button inspector
Rectangle {
    id: inspector
    required property Views.LayoutEditor view
    visible: inspector.view.selectedButton() !== null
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
                value: inspector.view.selectedButton() ? inspector.view.actionKeyFor(inspector.view.selectedButton().action) : "appGrid"
                options: inspector.view.actionOptions.map(function(o) {
                    return { value: o.key, label: o.group === "Quick actions" ? ("⚡ " + o.label) : o.label };
                })
                onSelected: function(k) {
                    let btn = inspector.view.selectedButton();
                    if (!btn) return;
                    for (let i = 0; i < inspector.view.actionOptions.length; ++i) {
                        if (inspector.view.actionOptions[i].key === k) {
                            inspector.view.sendOp({ type: "edit", id: btn.id, action: inspector.view.actionOptions[i].action, label: null });
                            return;
                        }
                    }
                }
            }

            SettingsButton {
                text: "Remove"
                variant: "danger"
                onClicked: {
                    let btn = inspector.view.selectedButton();
                    if (!btn) return;
                    let bid = btn.id;
                    inspector.view.selectedId = "";
                    inspector.view.sendOp({ type: "remove", id: bid });
                }
            }
        }

        SettingsDesktopAppPicker {
            Layout.fillWidth: true
            anchorRoot: inspector.view.anchorRoot
            onPickedApp: function(app) {
                let btn = inspector.view.selectedButton();
                if (!btn) return;
                inspector.view.sendOp({
                    type: "edit",
                    id: btn.id,
                    action: { type: "launchDesktop", desktopId: app.id },
                    label: String(app.name || "").slice(0, 32)
                });
            }
        }
    }
}
