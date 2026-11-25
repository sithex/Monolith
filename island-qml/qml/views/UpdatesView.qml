pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import com.monolith.island 1.0

ColumnLayout {
    id: root
    objectName: "updatesView"
    required property bool active
    property var snapshot: null
    property int actionId: 0
    property string action: ""
    property string actionError: ""
    property double openedAt: 0
    readonly property bool unsupported: snapshot?.backend === "unsupported"
    readonly property string failure: snapshot ? (snapshot.error || (!snapshot.available ? snapshot.detail : "")) : initial.error
    readonly property bool upToDate: !!snapshot?.available && !failure && !snapshot.stale && snapshot.count === 0
    readonly property var items: snapshot?.items ?? []
    readonly property var rows: packageRows(items, search.text)
    spacing: 10

    function apply(data) {
        if (snapshot) {
            const delta = (data.rev - snapshot.rev) >>> 0;
            if (delta === 0 || delta >= 0x80000000) return;
        }
        snapshot = data;
        if (openedAt && Date.now() - openedAt > 3000) openedAt = 0;
    }
    function request(command, args) {
        if (!active || actionId) return;
        action = command;
        actionError = "";
        actionId = Backend.invoke(command, JSON.stringify(args));
    }
    function age(seconds) {
        if (seconds == null || seconds < 0) return "No successful check yet";
        if (seconds < 60) return "Checked just now";
        if (seconds < 3600) return "Checked " + Math.floor(seconds / 60) + "m ago";
        if (seconds < 86400) return "Checked " + Math.floor(seconds / 3600) + "h ago";
        return "Checked " + Math.floor(seconds / 86400) + "d ago";
    }
    function bump(before, after) {
        const dotted = /^\d+\.\d+(?:\.\d+)*$/;
        if (!dotted.test(before) || !dotted.test(after)) return "";
        const a = before.split(".").map(s => s.replace(/^0+(?=\d)/, ""));
        const b = after.split(".").map(s => s.replace(/^0+(?=\d)/, ""));
        if (a.length !== b.length) return "";
        const i = a.findIndex((part, j) => part !== b[j]);
        if (i < 0 || i > 2) return "";
        return b[i].length > a[i].length || (a[i].length === b[i].length && b[i] > a[i]) ? ["Major", "Minor", "Patch"][i] : "";
    }
    function packageRows(items, filter) {
        const query = filter.trim().toLowerCase();
        const grouped = new Map();
        const counts = new Map();
        for (const p of items) {
            counts.set(p.name, (counts.get(p.name) ?? 0) + 1);
            if (![p.name, p.arch ?? "", p.oldVersion, p.newVersion, p.source].join(" ").toLowerCase().includes(query)) continue;
            if (!grouped.has(p.source)) grouped.set(p.source, []);
            grouped.get(p.source).push(p);
        }
        const rows = [];
        for (const source of new Set(["repo", "aur", ...grouped.keys()])) {
            const group = grouped.get(source);
            if (!group?.length) continue;
            const labels = {repo: "▦  Official repositories · pacman", aur: "◇  AUR via paru", dnf: "▦  Fedora repositories · dnf"};
            const count = source === "aur" ? snapshot?.aurCount : snapshot?.repoCount;
            const ignored = group.filter(p => p.ignored).length;
            rows.push({heading: true, name: labels[source] || source, badge: (query ? group.length + " shown" : String(count ?? "?")) + (ignored ? " · " + ignored + " ignored" : "")});
            for (const p of group) {
                let prefix = 0;
                while (prefix < p.oldVersion.length && prefix < p.newVersion.length && p.oldVersion[prefix] === p.newVersion[prefix]) prefix++;
                rows.push({heading: false, name: p.arch && counts.get(p.name) > 1 ? p.name + "." + p.arch : p.name,
                    old: p.oldVersion || "?", common: p.newVersion.slice(0, prefix), changed: p.newVersion.slice(prefix),
                    badge: p.ignored ? "Ignored" : bump(p.oldVersion, p.newVersion)});
            }
        }
        return rows;
    }
    P8Poll {
        id: initial
        active: root.active
        interval: 0
        command: "updates_get"
        onValueChanged: if (value) root.apply(value)
    }
    Connections {
        target: Backend
        function onEvent(name, payloadJson) {
            if (name === "updates-changed") root.apply(JSON.parse(payloadJson));
        }
        function onResult(requestId, ok, payloadJson) {
            if (requestId !== root.actionId) return;
            const data = JSON.parse(payloadJson);
            const refreshing = root.action === "updates_refresh";
            if (!ok) root.actionError = (refreshing ? "Couldn’t check · " : "Couldn’t start the update · ") + (data.message || "Request failed");
            else if (refreshing) root.apply(data);
            else if (data === true) root.openedAt = Date.now();
            root.actionId = 0;
        }
    }

    P8Card {
        Layout.fillWidth: true
        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                P8Text { text: "PACKAGE UPDATES"; muted: true; font.pixelSize: 11; font.weight: Font.DemiBold }
                P8Text {
                    text: root.unsupported ? "Not supported" : (root.snapshot?.count ?? "?") + (root.snapshot?.count === 1 ? " update" : " updates")
                    font.pixelSize: 30; font.weight: Font.DemiBold
                }
                P8Text {
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    text: root.unsupported ? "Not supported on this distro" : root.actionId && root.action === "updates_refresh" ? "Checking…"
                        : root.failure ? "Couldn’t check · " + root.failure : root.upToDate ? "✓ Up to date" : root.age(root.snapshot?.ageSecs)
                    color: root.failure && !root.unsupported ? Theme.error : Theme.text_secondary
                }
                P8Text { visible: !root.unsupported && (root.failure !== "" || root.upToDate) && root.snapshot?.ageSecs != null; text: root.age(root.snapshot?.ageSecs); muted: true }
                P8Text { visible: !root.unsupported && !!root.snapshot?.stale; text: "Stale · showing last known results"; muted: true }
            }
            P8Button {
                visible: !root.unsupported
                enabled: root.active && !root.actionId
                text: "↻"
                Accessible.name: "Check updates"
                onClicked: root.request("updates_refresh", {})
            }
        }
    }
    P8Text { visible: text !== ""; text: root.actionError; color: Theme.error; Layout.fillWidth: true; wrapMode: Text.Wrap }
    P8Text { visible: !!root.snapshot?.needsReboot; text: "↻ A restart may be needed after updating"; Layout.fillWidth: true; wrapMode: Text.Wrap }
    P8Search { id: search; Layout.fillWidth: true; visible: !root.unsupported && root.items.length > 8; placeholderText: "Find a package…" }
    P8Card {
        Layout.fillWidth: true
        visible: root.unsupported || root.rows.length === 0
        P8Text {
            Layout.fillWidth: true; wrapMode: Text.Wrap; font.weight: Font.DemiBold
            text: root.unsupported ? "Update checks aren’t available here" : root.upToDate ? "Everything is up to date"
                : root.items.length ? "No packages match “" + search.text + "”." : root.failure ? "Let’s try that again" : "Waiting for a package check"
        }
        P8Text {
            Layout.fillWidth: true; wrapMode: Text.Wrap; muted: true; visible: text.length > 0
            text: root.unsupported ? "The island reads updates with pacman on Arch-based systems and dnf on Fedora. Nothing is checked on this system."
                : root.upToDate ? "You’re all set. We’ll keep an eye on the next updates." : root.items.length ? ""
                : root.failure ? "Your packages are unchanged. Refresh to request the latest status." : "The update count will appear after a successful check."
        }
    }
    ListView {
        id: packages
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: !root.unsupported && root.rows.length > 0
        clip: true
        model: root.rows
        spacing: 3
        ScrollBar.vertical: ScrollBar {}
        delegate: Rectangle {
            id: row
            required property var modelData
            width: packages.width
            height: modelData.heading ? 32 : 47
            radius: 8
            color: modelData.heading ? Theme.v_fill_hi : Theme.v_fill_soft
            RowLayout {
                anchors.fill: parent
                anchors.margins: 8
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    P8Text { text: row.modelData.name; font.weight: Font.DemiBold; Layout.fillWidth: true; elide: Text.ElideRight }
                    RowLayout {
                        visible: !row.modelData.heading
                        spacing: 0
                        P8Text { text: row.modelData.heading ? "" : row.modelData.old + "  →  " + row.modelData.common; muted: true; font.pixelSize: 11 }
                        P8Text { text: row.modelData.changed ?? ""; color: Theme.accent; font.pixelSize: 11; Layout.fillWidth: true; elide: Text.ElideRight }
                    }
                }
                P8Text { text: row.modelData.badge; muted: true; font.pixelSize: 11 }
            }
        }
    }
    Item { visible: root.unsupported || root.rows.length === 0; Layout.fillHeight: true }
    RowLayout {
        visible: !root.unsupported && !!root.snapshot
        Layout.fillWidth: true
        readonly property bool aur: root.snapshot?.backend === "pacman" && root.snapshot?.aurCount != null
        P8Text {
            Layout.fillWidth: true; wrapMode: Text.Wrap; muted: true; font.pixelSize: 11
            text: root.openedAt ? "Updating in Konsole. This list refreshes when you close it." : "Opens in Konsole to confirm and enter your password"
        }
        P8Button {
            visible: parent.aur
            enabled: root.active && !root.actionId && !root.openedAt
            selected: true
            text: "Update all"
            onClicked: root.request("updates_install", {manager: "paru"})
        }
        P8Button {
            enabled: root.active && !root.actionId && !root.openedAt
            selected: !parent.aur
            text: parent.aur ? "Repos only" : "Update"
            onClicked: root.request("updates_install", {manager: root.snapshot?.backend === "dnf" ? "dnf" : "pacman"})
        }
    }
}
