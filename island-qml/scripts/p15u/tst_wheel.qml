import QtQuick
import QtTest
import com.monolith.island 1.0
import "../views" as Views

Item {
    id: root
    width: 600
    height: 400

    Views.AppScroll {
        id: stack
        x: 12
        width: 400
        height: 320
        Rectangle { width: parent.width; height: 1600; color: "#394759" }
    }

    TestCase {
        id: wheelTest
        name: "AppScrollNotch"
        when: windowShown
        function test_notch() {
            Theme.reduce_motion = false;
            const pane = stack.children.find(item => item.contentY !== undefined);
            verify(pane !== undefined);
            samples = [];
            started = Date.now();
            capture.start();
            mouseWheel(root, 100, 120, 0, -120, Qt.NoButton, Qt.NoModifier, 0);
            // Stop after the scroll has moved and the sampled position settles.
            tryVerify(() => samples.length > 3 && samples[samples.length - 1][1] > 0
                && samples.slice(-3).every(s => s[1] === samples[samples.length - 1][1]), 2000);
            capture.stop();
            console.log("P15U_WHEEL " + JSON.stringify(samples));
            const endpoint = samples[samples.length - 1][1];
            verify(Math.abs(endpoint - 54) <= 5.4, "Expected 54 ± 5.4 px, got " + endpoint);
            verify(samples.some(s => s[1] > 0 && s[1] < endpoint), "No interpolated frame");

            Theme.reduce_motion = true;
            pane.contentY = 0;
            mouseWheel(root, 100, 120, 0, -120, Qt.NoButton, Qt.NoModifier, 0);
            compare(pane.contentY, 54);
        }
        property var samples: []
        property double started: 0
        FrameAnimation {
            id: capture
            onTriggered: {
                const pane = stack.children.find(item => item.contentY !== undefined);
                wheelTest.samples.push([Date.now() - wheelTest.started, pane.contentY]);
            }
        }
    }
}
