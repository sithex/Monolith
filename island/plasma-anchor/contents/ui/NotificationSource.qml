import QtQml
import org.kde.plasma.workspace.dbus as DBus

// Notification arrival, island closed->open and desktop event cues for companion reactions.
// The island emits payload-free signals on /Companion (never notification text or
// app names), so an idle desktop receives nothing.
QtObject {
    id: source
    property bool active: true
    signal arrived()
    signal islandOpened()
    signal happened(string kind)        // a key of Companion.events
    property QtObject watcher: DBus.SignalWatcher {
        enabled: source.active
        busType: DBus.BusType.Session
        service: "local.hermes.Monolith"
        path: "/Companion"
        iface: "local.hermes.Monolith.Reactions"
        function dbusArrived() { source.arrived(); }
        function dbusOpened() { source.islandOpened(); }
        function dbusReplyDone() { source.happened("done"); }
        function dbusReplyFailed() { source.happened("error"); }
        function dbusTimerDone() { source.happened("timer"); }
        function dbusEventSoon() { source.happened("soon"); }
        function dbusFilesDone() { source.happened("files"); }
    }
}
