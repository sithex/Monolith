import QtQml
import "RequestQueue.js" as Requests

QtObject {
    id: client
    required property var callAnchor
    required property var sendLaunch
    property bool online: false
    signal appearanceReceived(var reply)

    readonly property var launches: Requests.create(function(operation) {
        client.sendLaunch(operation);
    })

    function applyReply(value) {
        // Plasma may wrap the single result in a pending reply, list or Qt variant.
        for (let i = 0; i < 6 && value !== null && typeof value === "object"; ++i) {
            if (value.isError === true) {
                online = false;
                return;
            }
            if (Array.isArray(value) || (typeof value.length === "number" && value.length > 0))
                value = value[0];
            else if (value.value !== undefined)
                value = value.value;
            else if (value.values !== undefined)
                value = value.values;
            else
                break;
        }
        try {
            const reply = JSON.parse(value);
            online = reply?.online === true;
            if (online) appearanceReceived(reply);
        } catch (error) {
            online = false;
        }
    }

    function request(member, args) {
        // Plasma infers the signature from arguments and rejects an explicit signature field.
        callAnchor({service: "local.hermes.Monolith", path: "/Anchor",
            iface: "local.hermes.Monolith.Anchor", member: member, arguments: args},
            function(reply) { client.applyReply(reply); },
            function(reply) {
                client.online = false;
                // A missing reply can follow a successful toggle, so retry only on name loss.
                const name = reply?.error?.name;
                if (member === "Pin" && args[0] && !/[^0-9]/.test(args[0])
                    && (name === "org.freedesktop.DBus.Error.ServiceUnknown"
                        || name === "org.freedesktop.DBus.Error.NameHasNoOwner")) {
                    client.launches.enqueue("launch " + args[0]);
                }
            });
    }

    function pin(widgetId) { request("Pin", [String(widgetId)]); }
    function moved() { request("Moved", []); }
    function status() { request("Status", []); }

    function launchFinished(stdout) {
        applyReply(stdout);
        launches.complete();
    }
}
