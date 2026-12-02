pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import QtTest
import com.monolith.island 1.0
import "../../views/settings"

Item {
    id: host
    width: 640
    height: 520

    Shape {
        id: probeNotchShape
        width: 240
        height: 146
        property bool translucent: true
        property real glassOpen: 1.0
        property real glassStrength: 1.0
        property string shellMode: "hover"
        property real notchProgress: 0.5
        ShapePath {
            id: probePath
            readonly property real notchCut: probeNotchShape.translucent && probeNotchShape.shellMode !== "still"
                ? (1.0 - probeNotchShape.notchProgress) * probeNotchShape.glassOpen * probeNotchShape.glassStrength
                : 0
            function notchShade(fraction: real): color {
                var p = probeNotchShape.notchProgress;
                var a = Qt.color(Theme.background);
                var b = Qt.color(Theme.panel_clock_color);
                return Qt.rgba(
                    a.r * (1.0 - p) + b.r * p,
                    a.g * (1.0 - p) + b.g * p,
                    a.b * (1.0 - p) + b.b * p,
                    1.0 - fraction * notchCut
                );
            }
            fillGradient: LinearGradient {
                x1: 0
                y1: 0
                x2: 0
                y2: 146
                GradientStop { position: 0.0; color: probePath.notchShade(0.0) }
                GradientStop { position: 1.0; color: probePath.notchShade(1.0) }
            }
            PathSvg { path: "M 0 0 L 240 0 L 240 120 L 0 120 Z" }
        }
    }

    TestCase {
        name: "SettingsCalendarModelAndNotchGradient"
        when: windowShown

        function test_notch_shape_gradient_blends_without_opaque_pop_and_preserves_opaque_mode() {
            probeNotchShape.translucent = true;
            probeNotchShape.shellMode = "hover";
            probeNotchShape.glassOpen = 1.0;
            probeNotchShape.notchProgress = 1.0;
            compare(probePath.notchShade(1.0).a, 1.0);

            probeNotchShape.notchProgress = 0.0;
            verify(probePath.notchShade(1.0).a < 0.05);

            // Opaque mode keeps alpha at 1.0 regardless of notch progress.
            probeNotchShape.translucent = false;
            compare(probePath.notchCut, 0.0);
            compare(probePath.notchShade(1.0).a, 1.0);
        }

        function test_settings_model_exposes_calendar_connection_and_skip_under_apps() {
            const comp = Qt.createComponent("../../views/settings/SettingsModel.qml");
            compare(comp.status, Component.Ready, comp.errorString());
            const model = createTemporaryObject(comp, host, {});
            verify(model !== null);
            const calCard = model.cards.find(c => c.id === "calendar" && c.tab === "apps");
            verify(calCard !== undefined, "calendar card present in apps tab");
            const ids = calCard.rows.map(r => r.id);
            verify(ids.indexOf("calendarConnection") !== -1);
            verify(ids.indexOf("calendarSetupSkipped") !== -1);
            const skipRow = calCard.rows.find(r => r.id === "calendarSetupSkipped");
            compare(skipRow.keys[0], "calendarSetupSkipped");
        }
    }
}
