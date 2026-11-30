pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import "../qml/views/settings"

Item {
    id: host
    width: 560
    height: 600
    SettingsNotchControls {
        id: notch
        width: host.width
        outputs: ["DP-1", "HDMI-A-1", "eDP-1"]
        settings: ({notchMonitors: ["HDMI-A-1"]})
        onPatchSetting: patch => {
            console.log("P14M_MONITOR_PATCH", JSON.stringify(patch));
            settings = Object.assign({}, settings, patch);
        }
    }
    TestCase {
        name: "SettingsNotchMonitorCheckbox"
        when: windowShown
        function test_roundTrip() {
            const checklist = findChild(notch, "settings-checklist");
            verify(checklist);
            function dpSwitch() {
                return checklist.children.find(child => child.modelData?.name === "DP-1")?.children[0];
            }
            tryVerify(() => dpSwitch()?.checked === false);
            mouseClick(dpSwitch());
            compare(notch.settings.notchMonitors, ["HDMI-A-1", "DP-1"]);
            tryVerify(() => dpSwitch()?.checked === true);
            verify(waitForPolish(checklist)); // new Repeater delegates must have their Flow positions
            mouseClick(dpSwitch());
            compare(notch.settings.notchMonitors, ["HDMI-A-1"]);
            tryVerify(() => dpSwitch()?.checked === false);
        }
    }
}
