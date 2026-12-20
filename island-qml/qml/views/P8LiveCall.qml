import QtQuick
import com.monolith.island 1.0

// Promise wrapper over Backend.invoke (the Rust Result is unwrapped: ok -> payload, err -> Error(message)).
// Mirrors the ipc/client.ts `unwrap` calls the TSX views use. Replies for other callers are ignored by id.
Item {
    id: root
    visible: false
    property var pending: ({})

    function call(command, args) {
        return new Promise(function (resolve, reject) {
            const id = Backend.invoke(command, JSON.stringify(args || {}))
            root.pending[id] = { resolve: resolve, reject: reject }
        })
    }

    // A reply that lands after this item is gone has no listener: settle every pending call now so a caller
    // awaiting it (the shared Agent Live read) is never left waiting forever.
    Component.onDestruction: {
        const pending = root.pending
        root.pending = ({})
        for (const id in pending) pending[id].reject(new Error("Request cancelled"))
    }

    Connections {
        target: Backend
        function onResult(requestId, ok, payloadJson) {
            const p = root.pending[requestId]
            if (!p) return
            delete root.pending[requestId]
            let data = null
            try { data = JSON.parse(payloadJson) } catch (e) { p.reject(new Error("Bad reply")); return }
            if (ok) p.resolve(data)
            else p.reject(new Error(data && data.message ? data.message : "Request failed"))
        }
    }
}
