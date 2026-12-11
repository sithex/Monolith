pragma ComponentBehavior: Bound
import QtQuick
import ".." as Island
import com.monolith.island 1.0

// Lane-B view host: draws the card and the page for the views P6 owns. For any other view `handled` is false and
// the host stays invisible, leaving ViewPager's placeholder (or another lane's page) untouched.
Item {
    id: root
    required property var viewData
    required property Item transitionStage
    property Item outgoingPage: null
    property Loader currentLoader: null
    property Loader retainedLoader: null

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
    readonly property Item currentPage: pageReady ? currentLoader.item : null
    readonly property bool pageReady: handled && currentLoader?.status === Loader.Ready
        && String(currentLoader.source) === String(Qt.resolvedUrl(pages[Shell.view]))
    property bool closedExpired: false
    // Pane padding (island.css:56–64); the pager adds the wrap and header separately.
    readonly property var insets: ({
        launcher: { l: 3, r: 3, t: 4, b: 4 },
        music: { l: 10, r: 26, t: 4, b: 20 }
    })
    readonly property var inset: insets[Shell.view] || { l: 6, r: 6, t: 4, b: 4 }
    readonly property real fitHeight: handled && currentLoader?.item ? currentLoader.item.implicitHeight + inset.t + inset.b : 0
    readonly property real fitWidth: Shell.view === "mixer" && (currentLoader?.item as MixerView)
        ? (currentLoader.item as MixerView).naturalStripWidth + inset.l + inset.r : 0

    visible: (handled && Shell.mode !== "still") || retainedLoader !== null

    function load() {
        // Keep the previous Loader and its own insets until the transition settles.
        if (currentLoader && currentLoader === outgoingPage) {
            retainedLoader = currentLoader;
            currentLoader = null;
        }
        if (handled && !closedExpired) {
            const t0 = Backend.test_mode !== "" ? Date.now() : 0;
            if (!currentLoader)
                currentLoader = pageLoader.createObject(root);
            currentLoader.pageInset = inset;
            currentLoader.setSource(pages[Shell.view], { viewData: root.viewData });
            if (t0 > 0 && currentLoader.status === Loader.Ready)
                console.log("VIEW_LOAD_MS " + Shell.view + " " + (Date.now() - t0));
        } else if (currentLoader) {
            currentLoader.source = "";
        }
    }

    function releaseOutgoing() {
        if (retainedLoader) {
            retainedLoader.source = "";
            retainedLoader.destroy();
            retainedLoader = null;
        }
    }

    Timer {
        id: releaseTimer
        interval: 4000
        repeat: false
        onTriggered: {
            if (Shell.mode === "still" && Backend.test_mode !== "p6-render") {
                root.closedExpired = true;
                if (root.currentLoader)
                    root.currentLoader.source = "";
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

    Component {
        id: pageLoader
        Loader {
            id: loader
            property var pageInset: root.inset
            anchors.fill: parent
            anchors.leftMargin: pageInset.l
            anchors.rightMargin: pageInset.r
            anchors.topMargin: pageInset.t
            anchors.bottomMargin: pageInset.b
            visible: loader === root.currentLoader || loader === root.outgoingPage
            enabled: loader !== root.outgoingPage
            readonly property var pose: root.transitionStage.poseFor(loader)
            z: root.transitionStage.pageZ(loader)
            opacity: pose.opacity ?? 1
            scale: pose.scale ?? 1
            layer.enabled: !!pose.raster || root.transitionStage.revealMode > 0
                && root.transitionStage.isTransitionPage(loader)
            layer.smooth: true
            layer.effect: Component {
                Island.PageTransitionRaster { page: loader; stage: root.transitionStage }
            }
            transform: Translate {
                x: loader.pose.x ?? 0
                y: loader.pose.y ?? 0
            }
        }
    }
}
