pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Lane-B view host: draws the card and the page for the views P6 owns. For any other view `handled` is false and
// the host stays invisible, leaving ViewPager's placeholder (or another lane's page) untouched.
Item {
    id: root
    required property var viewData

    readonly property var pages: ({
        launcher: "LauncherView.qml",
        music: "MusicView.qml",
        notifications: "NotificationsView.qml",
        timer: "TimerView.qml",
        scratchpad: "ScratchpadView.qml",
        clipboard: "ClipboardView.qml",
        mixer: "MixerView.qml",
        brightness: "BrightnessView.qml",
        downloads: "DownloadsView.qml",
        shelf: "ShelfView.qml",
        controls: "ControlsView.qml",
        autoclicker: "AutoclickerView.qml"
    })
    readonly property bool handled: pages[Shell.view] !== undefined
    property bool closedExpired: false
    // island.css/IslandSurface.tsx: the page sits in .app-pane (4px top/bottom padding, wider side insets per
    // page), under topline 42 + title row 36 (0 under the native notch) + wrap bottom 10 + island border 2.
    readonly property var insets: ({
        launcher: { l: 3, r: 3, t: 4, b: 4 },
        music: { l: 10, r: 26, t: 4, b: 20 }
    })
    readonly property var inset: insets[Shell.view] || { l: 6, r: 6, t: 4, b: 4 }
    readonly property int chrome: 54 + (Shell.has_native_pill ? 0 : 36) + inset.t + inset.b

    visible: handled && Shell.mode !== "still"

    function load() {
        if (handled && !closedExpired) {
            const t0 = Backend.test_mode !== "" ? Date.now() : 0;
            loader.setSource(pages[Shell.view], { viewData: root.viewData });
            if (t0 > 0 && loader.status === Loader.Ready)
                console.log("VIEW_LOAD_MS " + Shell.view + " " + (Date.now() - t0));
        } else {
            loader.source = "";
            if (reported) {
                reported = false;
                Qt.callLater(() => Shell.report_content_size(0, 0, false));
            }
        }
    }
    property bool reported: false
    function reportFit() {
        if (!handled || !loader.item) {
            return;
        }
        reported = true;
        const h = Math.ceil((loader.item as Item).implicitHeight + chrome);
        Qt.callLater(() => Shell.report_content_size(0, h, true));
    }

    Timer {
        id: releaseTimer
        interval: 4000
        repeat: false
        onTriggered: {
            if (Shell.mode === "still" && Backend.test_mode !== "p6-render") {
                root.closedExpired = true;
                loader.source = "";
                Shell.release_caches();
            }
        }
    }

    Connections {
        target: Shell
        function onViewChanged() {
            root.closedExpired = false;
            if (Shell.mode === "still" && Backend.test_mode !== "p6-render")
                releaseTimer.restart();
            else
                releaseTimer.stop();
            root.load();
        }
        function onModeChanged() {
            if (Shell.mode === "still" && Backend.test_mode !== "p6-render") {
                if (root.handled) releaseTimer.restart();
            } else {
                releaseTimer.stop();
                if (root.closedExpired) {
                    root.closedExpired = false;
                    root.load();
                }
            }
        }
    }
    Component.onCompleted: {
        if (Shell.mode !== "still" || Backend.test_mode === "p6-render")
            load();
    }

    Loader {
        id: loader
        anchors.fill: parent
        anchors.leftMargin: root.inset.l
        anchors.rightMargin: root.inset.r
        anchors.topMargin: root.inset.t
        anchors.bottomMargin: root.inset.b
        onLoaded: root.reportFit()
        Connections {
            target: loader.item
            ignoreUnknownSignals: true
            function onImplicitHeightChanged() {
                root.reportFit();
            }
        }
    }
}
