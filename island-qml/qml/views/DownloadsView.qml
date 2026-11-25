pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

// Downloads (DownloadsApp.tsx): running KDE transfers above a recency-sorted download list.
// downloads_open { name, op: open|reveal }, transfer_reveal { id }.
Item {
    id: root
    required property var viewData
    readonly property var d: viewData.downloads
    readonly property var t: viewData.transfers
    property real nowMs: Date.now()
    readonly property var transfers: t && t.available ? t.items : []
    readonly property var items: d && d.available ? d.items.slice().sort((a, b) => (b.mtimeMs - a.mtimeMs) || a.name.localeCompare(b.name)) : []
    implicitHeight: body.implicitHeight

    readonly property var kindIcons: ({ archive: "download", image: "camera", video: "monitor", audio: "music", document: "note", package: "grid", code: "terminal", other: "download" })

    function fmtSize(bytes) {
        const units = ["B", "KB", "MB", "GB", "TB"];
        let v = Math.max(0, bytes), u = 0;
        while (v >= 1024 && u < units.length - 1) {
            v /= 1024;
            u++;
        }
        return (u ? (Math.floor(v * 10) / 10).toFixed(1) : v) + " " + units[u];
    }
    function age(ms) {
        const s = Math.max(0, nowMs - ms) / 1000;
        if (s < 60)
            return "just now";
        if (s < 3600)
            return Math.floor(s / 60) + " min ago";
        if (s < 86400)
            return Math.floor(s / 3600) + " hr ago";
        return Math.floor(s / 86400) + " days ago";
    }
    function appLabel(app) {
        const parts = app.split(".").filter(x => x !== "");
        const last = parts.length ? parts[parts.length - 1] : "";
        return last ? last.charAt(0).toUpperCase() + last.slice(1) : "KDE";
    }
    function amount(it) {
        const parts = [];
        if (it.totalBytes > 0)
            parts.push(fmtSize(it.processedBytes) + " of " + fmtSize(it.totalBytes));
        else if (it.totalFiles > 0)
            parts.push(it.processedFiles + " of " + it.totalFiles + " files");
        if (it.speed > 0 && !it.suspended)
            parts.push(fmtSize(it.speed) + "/s");
        if (it.suspended)
            parts.push("Paused");
        return parts.join(" · ");
    }
    Timer {
        interval: 30000
        repeat: true
        running: root.visible
        onTriggered: root.nowMs = Date.now()
    }

    AppScroll {
        id: body
        anchors.fill: parent
        maxHeight: 420
        Column {
            width: parent.width
            spacing: 8
            visible: root.transfers.length > 0
            Text {
                text: "Transfers"
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }
            Repeater {
                model: root.transfers
                delegate: FileRow {
                    id: tr
                    required property var modelData
                    width: parent.width
                    icon: "download"
                    title: (modelData.title || "Copying") + (modelData.percent >= 0 ? " · " + Math.floor(modelData.percent) + "%" : "")
                    line1: root.appLabel(modelData.app) + (modelData.destination ? " → " + modelData.destination : "")
                    line2: root.amount(modelData)
                    progress: modelData.percent
                    actions: modelData.destination ? [{ text: "Show in folder", variant: "secondary", id: "reveal" }] : []
                    onAction: id => root.viewData.call("transfer_reveal", { id: tr.modelData.id })
                }
            }
        }
        ServiceNotice {
            width: parent.width
            visible: !root.d || !root.d.available
            icon: "download"
            reason: root.d ? (root.d.detail || "Service unavailable") : "Waiting for the downloads service…"
        }
        Text {
            visible: root.d && root.d.available && root.items.length === 0
            text: "No recent downloads"
            color: Theme.text_hint
            font.family: Theme.font_family
            font.pixelSize: 12
        }
        Column {
            width: parent.width
            spacing: 8
            Repeater {
                model: root.items
                delegate: FileRow {
                    id: dl
                    required property var modelData
                    readonly property bool partial: /\.(part|crdownload|download|partial|opdownload)$/i.test(modelData.name)
                    readonly property bool ready: modelData.state === "ready" && !partial
                    width: parent.width
                    icon: root.kindIcons[modelData.kind] || "download"
                    title: modelData.name
                    line1: root.fmtSize(modelData.sizeBytes) + " · " + root.age(modelData.mtimeMs)
                    warn: ready ? "" : (partial || modelData.state === "inProgress" ? "In progress" : "Settling…")
                    actions: (ready ? [{ text: "Open", variant: "secondary", id: "open" }] : []).concat([{ text: "Reveal", variant: "secondary", id: "reveal" }])
                    onAction: id => root.viewData.call("downloads_open", { name: dl.modelData.name, op: id })
                }
            }
        }
        Text {
            width: parent.width
            text: "Files open only after the download service marks them ready."
            wrapMode: Text.Wrap
            color: Theme.text_hint
            font.family: Theme.font_family
            font.pixelSize: 11
        }
    }
}
