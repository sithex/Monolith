import QtQml
import "RequestQueue.js" as Requests

QtObject {
    id: client
    required property var callAnchor
    required property var sendLaunch
    property bool online: false
    // Order completed calls, not pending calls. A slow request must not
    // prevent an earlier valid response from being shown while it runs.
    property double issued: 0
    property double applied: 0
    property bool acceptLaunchReply: false
    signal appearanceReceived(var reply)

    readonly property var launches: Requests.create(function(operation) {
        // Only one helper runs at a time. A second unowned Pin queues
        // another action without superseding the active helper's reply.
        client.acceptLaunchReply = true;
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

    function serviceChanged(registered) {
        // Invalidate all calls made for the previous owner, even if the
        // offline flag was already clear when the name disappeared.
        applied = ++issued;
        if (!registered) {
            acceptLaunchReply = false;
            online = false;
        }
    }

    function request(member, args) {
        const sequence = ++issued;
        // Plasma infers the signature from arguments and rejects an explicit signature field.
        callAnchor({service: "local.hermes.Monolith", path: "/Anchor",
            iface: "local.hermes.Monolith.Anchor", member: member, arguments: args},
            function(reply) {
                if (sequence <= client.applied) return;
                client.applied = sequence;
                client.acceptLaunchReply = false;
                client.applyReply(reply);
            },
            function(reply) {
                if (sequence > client.applied) {
                    client.applied = sequence;
                    client.online = false;
                }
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
        if (acceptLaunchReply)
            applyReply(stdout);
        acceptLaunchReply = false;
        launches.complete();
    }
}
