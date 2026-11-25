pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "./settings"

Rectangle {
    id: root

    property var eventRow: null
    property date anchorDate: new Date()

    signal closeRequested()
    signal submitOp(var op)

    color: Theme.is_light && Theme.translucent
        ? Qt.rgba(Qt.color(Theme.text).r, Qt.color(Theme.text).g, Qt.color(Theme.text).b, 0.06)
        : Theme.v_fill
    radius: 16
    border.width: 1
    border.color: Theme.v_stroke
    implicitHeight: edCol.implicitHeight + 24

    readonly property bool isReadOnly: eventRow !== null && (eventRow.source !== "local" || eventRow.readOnly)

    property string uid: ""
    property string summary: ""
    property string location: ""
    property bool allDay: false
    property string startText: ""
    property string endText: ""
    property bool confirmDelete: false
    property bool busy: false
    property string errorText: ""

    function pad2(n) { return (n < 10 ? "0" : "") + n; }

    function formatLocalDate(d) {
        return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate());
    }

    function formatLocalDateTime(d) {
        return formatLocalDate(d) + "T" + pad2(d.getHours()) + ":" + pad2(d.getMinutes()) + ":" + pad2(d.getSeconds());
    }

    function resetFromProps() {
        confirmDelete = false;
        errorText = "";
        busy = false;
        if (eventRow) {
            uid = eventRow.uid || "";
            summary = eventRow.summary || "";
            location = eventRow.location || "";
            allDay = Boolean(eventRow.allDay);
            let ds = new Date(eventRow.startS * 1000);
            let de = new Date(eventRow.endS * 1000);
            startText = allDay ? formatLocalDate(ds) : formatLocalDateTime(ds);
            endText = allDay ? formatLocalDate(de) : formatLocalDateTime(de);
        } else {
            uid = "ev-" + Math.random().toString(16).slice(2, 10) + "-" + Date.now().toString(36);
            summary = "";
            location = "";
            allDay = false;
            let baseDate = formatLocalDate(anchorDate);
            startText = baseDate + "T09:00:00";
            endText = baseDate + "T10:00:00";
        }
    }

    Component.onCompleted: resetFromProps()
    onEventRowChanged: resetFromProps()

    function escapeIcsText(s) {
        return String(s || "")
            .replace(/\\/g, "\\\\")
            .replace(/\r\n|\r|\n/g, "\\n")
            .replace(/;/g, "\\;")
            .replace(/,/g, "\\,");
    }

    function foldIcsLine(line) {
        let out = "";
        let lineBytes = 0;
        for (let i = 0; i < line.length; ++i) {
            let ch = line.charAt(i);
            let code = line.charCodeAt(i);
            let size = code < 0x80 ? 1 : (code < 0x800 ? 2 : 3);
            if (lineBytes + size > 75) {
                out += "\r\n ";
                lineBytes = 1;
            }
            out += ch;
            lineBytes += size;
        }
        return out;
    }

    function parseWireDate(value, isAllDay) {
        let pat = isAllDay ? /^\d{4}-\d{2}-\d{2}$/ : /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(?::\d{2})?$/;
        if (!pat.test(value)) throw new Error("Enter valid event dates (YYYY-MM-DD or YYYY-MM-DDTHH:MM:SS)");
        let dt = new Date(isAllDay ? (value + "T00:00:00") : value);
        if (!isFinite(dt.getTime())) throw new Error("Event date or local time does not exist");
        let check = isAllDay ? formatLocalDate(dt) : formatLocalDateTime(dt).slice(0, value.length);
        if (check !== value) throw new Error("Event date or local time does not exist");
        let wire = isAllDay
            ? value.replace(/-/g, "")
            : dt.toISOString().replace(/[-:]/g, "").replace(/\.\d{3}Z$/, "Z");
        return { ms: dt.getTime(), wire: wire };
    }

    function buildEventIcs() {
        let sumTrim = summary.trim();
        if (!sumTrim) throw new Error("Enter an event title");
        if (!uid) throw new Error("Invalid event identity");
        if (/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/.test(sumTrim) || /[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/.test(location)) {
            throw new Error("Event field contains invalid control characters");
        }
        let st = parseWireDate(startText.trim(), allDay);
        let en = parseWireDate(endText.trim(), allDay);
        if (en.ms <= st.ms) {
            throw new Error("Event end must be after its start (all-day end is exclusive)");
        }
        let lines = [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "PRODID:-//Hermes Island//Local Calendar//EN",
            "BEGIN:VEVENT",
            "UID:" + escapeIcsText(uid),
            "DTSTART" + (allDay ? ";VALUE=DATE" : "") + ":" + st.wire,
            "DTEND" + (allDay ? ";VALUE=DATE" : "") + ":" + en.wire,
            "SUMMARY:" + escapeIcsText(sumTrim)
        ];
        if (location.trim() !== "") {
            lines.push("LOCATION:" + escapeIcsText(location.trim()));
        }
        lines.push("END:VEVENT", "END:VCALENDAR");
        return lines.map(foldIcsLine).join("\r\n") + "\r\n";
    }

    function handleSave() {
        if (busy || isReadOnly) return;
        errorText = "";
        try {
            let ics = buildEventIcs();
            busy = true;
            let op = eventRow
                ? { type: "edit", source: "local", uid: eventRow.uid, ics: ics }
                : { type: "create", ics: ics };
            root.submitOp(op);
        } catch (err) {
            busy = false;
            errorText = String(err.message || err);
        }
    }

    function handleDelete() {
        if (busy || isReadOnly || !eventRow) return;
        errorText = "";
        busy = true;
        root.submitOp({ type: "delete", source: "local", uid: eventRow.uid });
    }

    ColumnLayout {
        id: edCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 12
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                text: root.isReadOnly ? "Subscription · Read-only" : (root.eventRow ? "Edit local event" : "New local event")
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: 13
                font.weight: Font.DemiBold
                Layout.fillWidth: true
            }

            SettingsButton {
                text: "Close event"
                variant: "quiet"
                controlEnabled: !root.busy
                onClicked: root.closeRequested()
            }
        }

        // Read-only details
        ColumnLayout {
            visible: root.isReadOnly && root.eventRow !== null
            Layout.fillWidth: true
            spacing: 4

            Text {
                text: root.eventRow ? root.eventRow.summary : ""
                color: Theme.text
                font.family: Theme.font_family
                font.pixelSize: 13
                font.weight: Font.Medium
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            Text {
                text: {
                    if (!root.eventRow) return "";
                    let prefix = root.eventRow.allDay ? "All day · " : "";
                    return prefix + new Date(root.eventRow.startS * 1000).toLocaleString() + " → " + new Date(root.eventRow.endS * 1000).toLocaleString();
                }
                color: Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: 11
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            Text {
                visible: Boolean(root.eventRow && root.eventRow.location)
                text: root.eventRow ? (root.eventRow.location || "") : ""
                color: Theme.text_secondary
                font.family: Theme.font_family
                font.pixelSize: 11
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }

        // Editable local event form
        ColumnLayout {
            visible: !root.isReadOnly
            Layout.fillWidth: true
            spacing: 8
            enabled: !root.busy

            // Title
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text { text: "Title"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 11 }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 28
                    radius: 8
                    color: Qt.rgba(Qt.color(Theme.background).r, Qt.color(Theme.background).g, Qt.color(Theme.background).b, 0.55)
                    border.width: 1
                    border.color: titleInput.activeFocus ? Theme.accent : Theme.v_stroke_hi
                    TextInput {
                        id: titleInput
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        verticalAlignment: TextInput.AlignVCenter
                        text: root.summary
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 12
                        onTextEdited: root.summary = text
                    }
                }
            }

            // Location
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text { text: "Location"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 11 }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 28
                    radius: 8
                    color: Qt.rgba(Qt.color(Theme.background).r, Qt.color(Theme.background).g, Qt.color(Theme.background).b, 0.55)
                    border.width: 1
                    border.color: locInput.activeFocus ? Theme.accent : Theme.v_stroke_hi
                    TextInput {
                        id: locInput
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        verticalAlignment: TextInput.AlignVCenter
                        text: root.location
                        color: Theme.text
                        font.family: Theme.font_family
                        font.pixelSize: 12
                        onTextEdited: root.location = text
                    }
                }
            }

            // All day switch
            RowLayout {
                spacing: 8
                SettingsSwitch {
                    small: true
                    checked: root.allDay
                    onToggled: function(val) {
                        root.allDay = val;
                        root.startText = val ? root.startText.slice(0, 10) : (root.startText.slice(0, 10) + "T09:00:00");
                        root.endText = val ? root.endText.slice(0, 10) : (root.endText.slice(0, 10) + "T10:00:00");
                    }
                }
                Text { text: "All day"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 12 }
            }

            // Start & End fields
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3
                    Text { text: "Start"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 11 }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        radius: 8
                        color: Qt.rgba(Qt.color(Theme.background).r, Qt.color(Theme.background).g, Qt.color(Theme.background).b, 0.55)
                        border.width: 1
                        border.color: startInput.activeFocus ? Theme.accent : Theme.v_stroke_hi
                        TextInput {
                            id: startInput
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            verticalAlignment: TextInput.AlignVCenter
                            text: root.startText
                            color: Theme.text
                            font.family: Theme.mono_family
                            font.pixelSize: 11
                            onTextEdited: root.startText = text
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3
                    Text { text: root.allDay ? "End (exclusive)" : "End"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 11 }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        radius: 8
                        color: Qt.rgba(Qt.color(Theme.background).r, Qt.color(Theme.background).g, Qt.color(Theme.background).b, 0.55)
                        border.width: 1
                        border.color: endInput.activeFocus ? Theme.accent : Theme.v_stroke_hi
                        TextInput {
                            id: endInput
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            verticalAlignment: TextInput.AlignVCenter
                            text: root.endText
                            color: Theme.text
                            font.family: Theme.mono_family
                            font.pixelSize: 11
                            onTextEdited: root.endText = text
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                SettingsButton {
                    text: root.busy ? "Saving…" : "Save event"
                    variant: "primary"
                    controlEnabled: !root.busy
                    onClicked: root.handleSave()
                }

                SettingsButton {
                    visible: root.eventRow !== null && !root.confirmDelete
                    text: "Delete event"
                    variant: "quiet"
                    controlEnabled: !root.busy
                    onClicked: root.confirmDelete = true
                }

                Item { Layout.fillWidth: true }
            }

            RowLayout {
                visible: root.eventRow !== null && root.confirmDelete
                Layout.fillWidth: true
                spacing: 8

                Text {
                    text: "Delete this local event?"
                    color: Theme.error
                    font.family: Theme.font_family
                    font.pixelSize: 11
                    Layout.fillWidth: true
                }

                SettingsButton {
                    text: "Confirm delete"
                    variant: "danger"
                    controlEnabled: !root.busy
                    onClicked: root.handleDelete()
                }

                SettingsButton {
                    text: "Keep event"
                    variant: "quiet"
                    controlEnabled: !root.busy
                    onClicked: root.confirmDelete = false
                }
            }
        }

        Text {
            visible: root.errorText !== ""
            text: root.errorText
            color: Theme.error
            font.family: Theme.font_family
            font.pixelSize: 11
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }
    }
}
