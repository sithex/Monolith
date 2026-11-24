import QtQuick
import QtQuick.Window
import com.monolith.island

Window {
    id: root
    width: 150
    height: 42
    visible: Backend.test_mode === "p3-bridge-kwin"
    color: "transparent"

    Loader {
        active: Backend.test_mode === "p3-bridge" || Backend.test_mode === "p3-bridge-kwin"
        source: "BridgeSelfTest.qml"
    }
}
