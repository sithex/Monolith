pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0

RowLayout {
    id: root

    property string label: "Notification sound"
    property string value: ""
    property string emptyLabel: "Each app's own (default)"
    property string previewId: value !== "" ? value : "message-new-instant"
    property bool disabled: false
    property Item anchorRoot: null

    signal changeSound(string id)

    spacing: 6

    readonly property var featuredIds: [
        "message-new-instant",
        "message-new-email",
        "bell",
        "dialog-information",
        "dialog-warning",
        "dialog-error",
        "complete"
    ]

    property var loadedSounds: []
    property bool previewBusy: false

    function buildOptions() {
        let opts = [{ value: "", label: emptyLabel }];
        let seen = { "": true };
        let byId = {};
        for (let i = 0; i < loadedSounds.length; ++i) {
            let s = loadedSounds[i];
            if (s && s.id) byId[s.id] = s.label || s.id;
        }
        for (let f = 0; f < featuredIds.length; ++f) {
            let fid = featuredIds[f];
            if (!seen[fid]) {
                seen[fid] = true;
                opts.push({ value: fid, label: byId[fid] || fid });
            }
        }
        for (let j = 0; j < loadedSounds.length; ++j) {
            let sj = loadedSounds[j];
            if (sj && sj.id && !seen[sj.id]) {
                seen[sj.id] = true;
                opts.push({ value: sj.id, label: sj.label || sj.id });
            }
        }
        if (value !== "" && !seen[value]) {
            opts.push({ value: value, label: value });
        }
        return opts;
    }

    SettingsIpc { id: ipc }

    Component.onCompleted: {
        if (!ipc.bootstrapAllowed) return;
        ipc.invoke("notification_sounds", {}, function(ok, data) {
            if (ok && Array.isArray(data)) {
                root.loadedSounds = data;
            }
        });
    }

    SettingsDropdown {
        Layout.preferredWidth: 184
        value: root.value
        controlEnabled: !root.disabled
        options: root.buildOptions()
        onSelected: function(v) { root.changeSound(v); }
    }

    SettingsButton {
        id: previewBtn
        text: root.previewBusy ? "..." : "▶"
        variant: "secondary"
        controlEnabled: !(root.disabled || root.previewBusy)
        onClicked: {
            let targetId = root.value !== "" ? root.value : root.previewId;
            if (!targetId) return;
            root.previewBusy = true;
            ipc.invoke("notification_sound_preview", { id: targetId }, function(_ok, _data) {
                root.previewBusy = false;
            });
        }
        InstantTooltip {
            target: previewBtn
            text: "Play"
            shown: previewBtn.controlEnabled && previewBtn.hovered && !previewBtn.pressed
        }
    }
}
