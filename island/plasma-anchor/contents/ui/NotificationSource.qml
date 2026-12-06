import QtQml
import org.kde.plasma.workspace.dbus as DBus

// Notification arrival and island closed->open cues for companion reactions.
// The island emits payload-free signals on /Companion (never notification text or
// app names), so an idle desktop receives nothing.
QtObject {
    id: source
    property bool active: true
    signal arrived()
    signal islandOpened()
    property QtObject watcher: DBus.SignalWatcher {
        enabled: source.active
        busType: DBus.BusType.Session
        service: "local.hermes.Monolith"
        path: "/Companion"
        iface: "local.hermes.Monolith.Reactions"
        function dbusArrived() { source.arrived(); }
        function dbusOpened() { source.islandOpened(); }
    }
}
