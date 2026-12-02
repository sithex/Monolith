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
    readonly property var sections: packageSections(items, search.text)
    spacing: 14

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
    function packageSections(items, filter) {
        const query = filter.trim().toLowerCase();
        const grouped = new Map();
        const counts = new Map();
        for (const p of items) {
            counts.set(p.name, (counts.get(p.name) ?? 0) + 1);
            if (![p.name, p.arch ?? "", p.oldVersion, p.newVersion, p.source].join(" ").toLowerCase().includes(query)) continue;
            if (!grouped.has(p.source)) grouped.set(p.source, []);
            grouped.get(p.source).push(p);
        }
        const meta = {
            repo: { glyph: "▦", title: "Official repositories", via: "pacman", isAur: false },
            aur: { glyph: "◇", title: "AUR", via: "via paru", isAur: true },
            dnf: { glyph: "▦", title: "Fedora repositories", via: "dnf", isAur: false }
        };
        const out = [];
        for (const source of new Set(["repo", "aur", ...grouped.keys()])) {
            const group = grouped.get(source);
            if (!group?.length) continue;
            const m = meta[source] || { glyph: "•", title: source, via: "", isAur: false };
            const count = source === "aur" ? snapshot?.aurCount : snapshot?.repoCount;
            const ignored = group.filter(p => p.ignored).length;
            const pkgRows = [];
            for (const p of group) {
                let prefix = 0;
                while (prefix < p.oldVersion.length && prefix < p.newVersion.length && p.oldVersion[prefix] === p.newVersion[prefix]) prefix++;
                pkgRows.push({
                    name: p.arch && counts.get(p.name) > 1 ? p.name + "." + p.arch : p.name,
                    old: p.oldVersion || "?",
                    common: p.newVersion.slice(0, prefix),
                    changed: p.newVersion.slice(prefix),
                    badge: p.ignored ? "Ignored" : bump(p.oldVersion, p.newVersion),
                    ignored: !!p.ignored
                });
            }
            out.push({
                glyph: m.glyph,
                title: m.title,
                via: m.via,
                isAur: m.isAur,
                badge: (query ? group.length + " shown" : String(count ?? "?")) + (ignored ? " · " + ignored + " ignored" : ""),
                rows: pkgRows
            });
        }
        return out;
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
            if (name === "updates-changed") {
                try { root.apply(JSON.parse(payloadJson)); } catch (e) {}
            }
        }
        function onResult(requestId, ok, payloadJson) {
            if (requestId !== root.actionId) return;
            let data = {};
            try { data = JSON.parse(payloadJson); } catch (e) {}
            const refreshing = root.action === "updates_refresh";
            if (!ok) root.actionError = (refreshing ? "Couldn’t check · " : "Couldn’t start the update · ") + (data.message || "Request failed");
            else if (refreshing) root.apply(data);
            else if (data === true) root.openedAt = Date.now();
            root.actionId = 0;
        }
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: heroRow.implicitHeight + 40
        radius: 16
        color: Theme.is_light ? Theme.v_fill : Qt.rgba(1, 1, 1, 0.065)
        RowLayout {
            id: heroRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 22
            anchors.rightMargin: 22
            spacing: 20
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                P8Text {
                    text: "Package updates"
                    color: Theme.text_hint
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    Layout.bottomMargin: 8
                }
                Row {
                    spacing: 8
                    visible: !root.unsupported
                    P8Text {
                        id: heroCountTxt
                        text: String(root.snapshot?.count ?? "?")
                        font.pixelSize: 52
                        font.weight: Font.DemiBold
                        font.letterSpacing: -2
                        font.features: ({ "tnum": 1 })
                        lineHeight: 0.92
                    }
                    P8Text {
                        anchors.baseline: heroCountTxt.baseline
                        text: root.snapshot?.count === 1 ? "update" : "updates"
                        font.pixelSize: 22
                        font.weight: Font.DemiBold
                        font.letterSpacing: -0.5
                    }
                }
                P8Text {
                    visible: root.unsupported
                    text: "Not supported"
                    font.pixelSize: 22
                    font.weight: Font.DemiBold
                }
                P8Text {
                    Layout.fillWidth: true
                    Layout.topMargin: 12
                    wrapMode: Text.Wrap
                    text: root.unsupported ? "Not supported on this distro" : root.actionId && root.action === "updates_refresh" ? "Checking…"
                        : root.failure ? "Couldn’t check · " + root.failure : root.upToDate ? "✓ Up to date" : root.age(root.snapshot?.ageSecs)
                    color: root.failure && !root.unsupported ? Theme.error : Theme.text_hint
                }
                P8Text { visible: !root.unsupported && (root.failure !== "" || root.upToDate) && root.snapshot?.ageSecs != null; text: root.age(root.snapshot?.ageSecs); color: Theme.text_hint; font.pixelSize: 11; Layout.topMargin: 4 }
                P8Text { visible: !root.unsupported && !!root.snapshot?.stale; text: "Stale · showing last known results"; color: Theme.is_light ? "#ffb000" : Theme.accent; font.pixelSize: 11; Layout.topMargin: 8 }
            }
            P8Button {
                id: refreshBtn
                visible: !root.unsupported
                enabled: root.active && !root.actionId
                Layout.preferredWidth: 40
                Layout.preferredHeight: 40
                padding: 0
                selected: true
                text: "↻"
                font.pixelSize: 18
                Accessible.name: "Check updates"
                onClicked: root.request("updates_refresh", {})
                InstantTooltip {
                    target: refreshBtn
                    text: "Check updates"
                    shown: refreshBtn.enabled && (refreshBtn.hovered || refreshBtn.visualFocus) && !refreshBtn.down
                }
            }
        }
    }
    P8Text { visible: text !== ""; text: root.actionError; color: Theme.error; Layout.fillWidth: true; wrapMode: Text.Wrap }
    P8Text {
        visible: !!root.snapshot?.needsReboot
        text: "↻ A restart may be needed after updating"
        color: Theme.is_light ? "#ffb000" : Theme.accent
        font.pixelSize: 11
        Layout.leftMargin: 4
        Layout.fillWidth: true
        wrapMode: Text.Wrap
    }
    P8Search { id: search; Layout.fillWidth: true; visible: !root.unsupported && root.items.length > 8; placeholderText: "Find a package…" }
    P8Card {
        Layout.fillWidth: true
        visible: root.unsupported || root.sections.length === 0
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
    AppScrollPane {
        id: packagesScroll
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: !root.unsupported && root.sections.length > 0
        contentWidth: width
        contentHeight: packageList.implicitHeight
        Layout.preferredHeight: contentHeight
        thumbColor: Qt.alpha(Theme.is_light ? Theme.text : "white", 0.2)
        ColumnLayout {
            id: packageList
            width: packagesScroll.width - 12
            spacing: 16
            Repeater {
                model: root.sections
                ColumnLayout {
                    id: sec
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 0
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                        Layout.rightMargin: 4
                        Layout.bottomMargin: 8
                        spacing: 8
                        P8Text {
                            text: sec.modelData.glyph
                            font.pixelSize: 18
                            color: sec.modelData.isAur ? (Theme.is_light ? "#c0a1ff" : Theme.primary) : (Theme.is_light ? "#8198f3" : Theme.primary)
                        }
                        P8Text { text: sec.modelData.title; font.weight: Font.DemiBold }
                        P8Text { text: sec.modelData.via; color: Theme.text_hint; font.pixelSize: 11 }
                        Item { Layout.fillWidth: true }
                        P8Text { text: sec.modelData.badge; color: Theme.text_hint; font.pixelSize: 11; font.features: ({ "tnum": 1 }) }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: groupCol.implicitHeight
                        radius: 16
                        color: Theme.is_light ? Theme.v_fill : Qt.rgba(1, 1, 1, 0.045)
                        ColumnLayout {
                            id: groupCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            spacing: 0
                            Repeater {
                                model: sec.modelData.rows
                                ColumnLayout {
                                    id: pkgRow
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    spacing: 0
                                    Rectangle {
                                        visible: pkgRow.index > 0
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 1
                                        color: Qt.rgba(1, 1, 1, 0.045)
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumHeight: 59
                                        Layout.leftMargin: 14
                                        Layout.rightMargin: 14
                                        Layout.topMargin: 12
                                        Layout.bottomMargin: 12
                                        spacing: 10
                                        opacity: pkgRow.modelData.ignored ? 0.55 : 1.0
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 4
                                            P8Text { text: pkgRow.modelData.name; font.weight: Font.DemiBold; Layout.fillWidth: true; elide: Text.ElideRight }
                                            RowLayout {
                                                spacing: 6
                                                P8Text { text: pkgRow.modelData.old; color: Theme.text_hint; font.family: Theme.mono_family; font.pixelSize: 11 }
                                                P8Text { text: "→"; color: Theme.text_hint; opacity: 0.6; font.family: Theme.mono_family; font.pixelSize: 11 }
                                                Row {
                                                    Layout.fillWidth: true
                                                    P8Text { text: pkgRow.modelData.common; color: Theme.text_hint; font.family: Theme.mono_family; font.pixelSize: 11 }
                                                    P8Text { text: pkgRow.modelData.changed ?? ""; color: Theme.text; font.family: Theme.mono_family; font.pixelSize: 11; font.weight: Font.DemiBold }
                                                }
                                            }
                                        }
                                        Rectangle {
                                            visible: pkgRow.modelData.badge !== ""
                                            implicitWidth: bumpTxt.implicitWidth + 12
                                            implicitHeight: bumpTxt.implicitHeight + 8
                                            radius: 6
                                            color: "transparent"
                                            border.width: 1
                                            border.color: Theme.is_light ? Theme.v_stroke : Qt.rgba(1, 1, 1, 0.07)
                                            P8Text { id: bumpTxt; anchors.centerIn: parent; text: pkgRow.modelData.badge; color: Theme.text_hint; font.pixelSize: 11 }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    Item { visible: root.unsupported || root.sections.length === 0; Layout.fillHeight: true }
    ColumnLayout {
        visible: !root.unsupported && !!root.snapshot
        Layout.fillWidth: true
        spacing: 12
        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.is_light ? Theme.v_stroke : Qt.rgba(1, 1, 1, 0.065) }
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 4
            Layout.rightMargin: 4
            spacing: 10
            readonly property bool aur: root.snapshot?.backend === "pacman" && root.snapshot?.aurCount != null
            P8Text {
                Layout.fillWidth: true; wrapMode: Text.Wrap; color: Theme.text_hint; font.pixelSize: 11
                text: root.openedAt ? "Updating in Konsole. This list refreshes when you close it." : "Opens in Konsole to confirm and enter your password"
            }
            P8Button {
                visible: parent.aur
                enabled: root.active && !root.actionId && !root.openedAt
                primary: true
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
}
