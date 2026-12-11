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
    readonly property Item currentPage: pageReady ? loader.item : null
    readonly property bool pageReady: handled && loader.status === Loader.Ready
        && String(loader.source) === String(Qt.resolvedUrl(pages[Shell.view]))
    property bool closedExpired: false
    // Pane padding (island.css:56–64); the pager adds the wrap and header separately.
    readonly property var insets: ({
        launcher: { l: 3, r: 3, t: 4, b: 4 },
        music: { l: 10, r: 26, t: 4, b: 20 }
    })
    readonly property var inset: insets[Shell.view] || { l: 6, r: 6, t: 4, b: 4 }
    readonly property real fitHeight: handled && loader.item ? (loader.item as Item).implicitHeight + inset.t + inset.b : 0
    readonly property real fitWidth: Shell.view === "mixer" && loader.item && (loader.item as MixerView)
        ? (loader.item as MixerView).naturalStripWidth + inset.l + inset.r : 0

    visible: handled && Shell.mode !== "still"

    function load() {
        if (handled && !closedExpired) {
            const t0 = Backend.test_mode !== "" ? Date.now() : 0;
            loader.setSource(pages[Shell.view], { viewData: root.viewData });
            if (t0 > 0 && loader.status === Loader.Ready)
                console.log("VIEW_LOAD_MS " + Shell.view + " " + (Date.now() - t0));
        } else {
            loader.source = "";
        }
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
    }
}
