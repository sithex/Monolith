pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import com.monolith.island 1.0
import "./settings"

Item {
    id: root

    property bool active: true
    property var persistedState: null

    SettingsIpc { id: ipc }

    property date displayMonth: {
        let now = new Date();
        return new Date(now.getFullYear(), now.getMonth(), 1);
    }
    property string viewMode: "month" // "month" | "agenda"
    property var calendarData: null
    property string eventSelection: "" // "" | "new" | instanceKey
    property string noticeText: ""
    property string errorText: ""

    // Subscription setup state
    property string subProvider: "google"
    property string subUrlDraft: ""
    property bool subEditing: false
    property bool subConfirmDisconnect: false
    property bool subBusy: false
    property string subError: ""
    property bool subExpanded: false

    readonly property var providers: ({
        google: {
            name: "Google",
            example: "https://calendar.google.com/calendar/ical/…/private-…/basic.ics",
            steps: [
                "On a computer, open calendar.google.com.",
                "Gear ⚙ → Settings → choose your calendar on the left.",
                "Under “Integrate calendar”, copy “Secret address in iCal format” (ends in basic.ics).",
                "Paste it below and press Connect."
            ]
        },
        outlook: {
            name: "Outlook",
            example: "https://outlook.office365.com/owa/calendar/…/calendar.ics",
            steps: [
                "Open Outlook on the web → Settings ⚙ → Calendar → Shared calendars.",
                "Under “Publish a calendar”, pick your calendar and “Can view all details”, then Publish.",
                "Copy the ICS link and paste it below."
            ]
        },
        icloud: {
            name: "iCloud",
            example: "webcal://p…-caldav.icloud.com/published/2/…",
            steps: [
                "Open icloud.com/calendar and click the share icon next to a calendar.",
                "Tick “Public Calendar” and copy the webcal:// link.",
                "Paste it below and press Connect."
            ]
        }
    })

    function pad2(n) { return (n < 10 ? "0" : "") + n; }

    function dateKey(d) {
        return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate());
    }

    function friendlySubError(msg) {
        let t = String(msg || "");
        if (/HTTPS|URL invalid/i.test(t)) return "That doesn’t look like a calendar link. Paste the full https:// (or webcal://) address.";
        if (/HTTP failure/i.test(t)) return "The calendar server refused that link. Check it is the private/secret iCal address.";
        if (/request failed|body failed/i.test(t)) return "Couldn’t reach the calendar server. Check your connection and try again.";
        if (/Invalid calendar|encoding/i.test(t)) return "That link didn’t return a calendar (ICS) file.";
        if (/too large/i.test(t)) return "That calendar is larger than 1 MB, which the island can’t load.";
        return t;
    }

    function monthLabel() {
        return displayMonth.toLocaleDateString(Qt.locale(), "MMMM yyyy");
    }

    function buildMonthDays() {
        let first = new Date(displayMonth.getFullYear(), displayMonth.getMonth(), 1);
        first.setDate(first.getDate() - first.getDay());
        let todayStr = dateKey(new Date());
        let targetMonth = displayMonth.getMonth();
        let out = [];
        for (let i = 0; i < 42; ++i) {
            let d = new Date(first.getFullYear(), first.getMonth(), first.getDate() + i);
            let key = dateKey(d);
            out.push({
                key: key,
                label: String(d.getDate()),
                inMonth: d.getMonth() === targetMonth,
                today: key === todayStr
            });
        }
        return out;
    }

    function agendaItems() {
        let rows = (calendarData && Array.isArray(calendarData.agenda)) ? calendarData.agenda : [];
        let out = [];
        for (let i = 0; i < rows.length; ++i) {
            let r = rows[i];
            let st = new Date(r.startS * 1000);
            let en = new Date(r.endS * 1000);
            let dkeys = [];
            let cursor = new Date(st.getFullYear(), st.getMonth(), st.getDate());
            for (let k = 0; k < 366 && cursor.getTime() < en.getTime(); ++k) {
                dkeys.push(dateKey(cursor));
                cursor = new Date(cursor.getFullYear(), cursor.getMonth(), cursor.getDate() + 1);
            }
            let ik = r.source + ":" + r.uid + ":" + r.startS;
            out.push({
                raw: r,
                instanceKey: ik,
                summary: r.summary,
                location: r.location || "",
                allDay: Boolean(r.allDay),
                readOnly: Boolean(r.readOnly),
                startS: r.startS,
                endS: r.endS,
                dayKeys: dkeys,
                dateLabel: st.toLocaleDateString(Qt.locale()),
                timeLabel: Qt.formatTime(st, "hh:mm")
            });
        }
        out.sort(function(a, b) {
            if (a.startS !== b.startS) return a.startS - b.startS;
            return a.instanceKey < b.instanceKey ? -1 : (a.instanceKey > b.instanceKey ? 1 : 0);
        });
        return out;
    }

    function selectedAgendaRaw() {
        if (!eventSelection || eventSelection === "new") return null;
        let items = agendaItems();
        for (let i = 0; i < items.length; ++i) {
            if (items[i].instanceKey === eventSelection) return items[i].raw;
        }
        return null;
    }

    function queryCalendar() {
        let start = new Date(displayMonth.getFullYear(), displayMonth.getMonth(), 1);
        let end = new Date(displayMonth.getFullYear(), displayMonth.getMonth() + 1, 1);
        let q = {
            startS: Math.floor(start.getTime() / 1000),
            endS: Math.floor(end.getTime() / 1000),
            localOffsetS: -start.getTimezoneOffset() * 60
        };
        ipc.invoke("calendar_get", { query: q }, function(ok, data) {
            if (!ok) {
                root.errorText = typeof data === "string" ? data : "Calendar query failed";
                return;
            }
            root.errorText = "";
            root.calendarData = data;
        });
    }

    function setSubscription(urlOrNull) {
        subBusy = true;
        subError = "";
        ipc.invoke("calendar_set_subscription", { url: urlOrNull }, function(ok, data) {
            root.subBusy = false;
            if (!ok) {
                root.subError = root.friendlySubError(data);
                return;
            }
            root.subUrlDraft = "";
            root.subEditing = false;
            root.subConfirmDisconnect = false;
            root.subExpanded = false;
            root.queryCalendar();
        });
    }

    Connections {
        target: Backend
        function onEvent(name, _payloadJson) {
            if (name === "calendar-changed" && root.active) {
                root.queryCalendar();
            }
        }
    }

    Component.onCompleted: {
        if (persistedState && persistedState.contentY > 0)
            Qt.callLater(() => { calScroll.contentY = persistedState.contentY; });
        if (ipc.bootstrapAllowed) queryCalendar();
    }
    Component.onDestruction: {
        if (persistedState) persistedState.contentY = calScroll.contentY;
    }
    onActiveChanged: if (active && ipc.bootstrapAllowed) queryCalendar()
    onDisplayMonthChanged: {
        eventSelection = "";
        if (ipc.bootstrapAllowed) queryCalendar();
    }

    Flickable {
        id: calScroll
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: calCol.implicitHeight + 12

        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        ColumnLayout {
            id: calCol
            width: calScroll.width - 6
            spacing: 10

            // Top toolbar: Prev/Month label/Next + Month|Agenda toggle + New local event
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                SettingsButton {
                    text: "‹"
                    variant: "secondary"
                    onClicked: {
                        let m = root.displayMonth;
                        root.displayMonth = new Date(m.getFullYear(), m.getMonth() - 1, 1);
                    }
                }

                Text {
                    text: root.monthLabel()
                    color: Theme.text
                    font.family: Theme.font_family
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                }

                SettingsButton {
                    text: "›"
                    variant: "secondary"
                    onClicked: {
                        let m = root.displayMonth;
                        root.displayMonth = new Date(m.getFullYear(), m.getMonth() + 1, 1);
                    }
                }

                Item { Layout.fillWidth: true }

                SettingsSegmented {
                    value: root.viewMode
                    options: [{ value: "month", label: "Month" }, { value: "agenda", label: "Agenda" }]
                    onSelected: function(v) { root.viewMode = v; }
                }

                SettingsButton {
                    text: "New local event"
                    variant: "primary"
                    onClicked: root.eventSelection = "new"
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

            // Status banners (fetchFailed / stale)
            Rectangle {
                visible: root.calendarData !== null && (root.calendarData.detail === "fetch-failed" || root.calendarData.stale)
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                radius: 8
                color: Theme.v_fill
                border.width: 1
                border.color: Theme.error

                Text {
                    anchors.centerIn: parent
                    text: {
                        if (!root.calendarData) return "";
                        let base = root.calendarData.detail === "fetch-failed" ? "Fetch failed" : "Last good shown";
                        if (root.calendarData.stale && root.calendarData.ageMs !== null && root.calendarData.ageMs !== undefined) {
                            return base + " · Stale since " + Math.floor(root.calendarData.ageMs / 60000) + " min ago";
                        }
                        return base;
                    }
                    color: Theme.text
                    font.family: Theme.font_family
                    font.pixelSize: 11
                }
            }

            // Subscription banner / card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: subCol.implicitHeight + 16
                radius: 14
                color: Theme.is_light && Theme.translucent
                    ? Qt.rgba(Qt.color(Theme.text).r, Qt.color(Theme.text).g, Qt.color(Theme.text).b, 0.06)
                    : Theme.v_fill
                border.width: 1
                border.color: Theme.v_stroke

                ColumnLayout {
                    id: subCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 8
                    spacing: 6

                    readonly property bool configured: Boolean(root.calendarData && root.calendarData.configured)

                    // Connected summary bar
                    RowLayout {
                        visible: subCol.configured && !root.subEditing
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle { Layout.preferredWidth: 8; Layout.preferredHeight: 8; radius: 4; color: Theme.primary }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Text { text: "Calendar subscription connected"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 12; font.weight: Font.Medium }
                            Text { text: "Phone calendar · read-only · refreshes ~15 min"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 10 }
                        }

                        SettingsButton {
                            visible: !root.subConfirmDisconnect
                            text: "Change link"
                            variant: "quiet"
                            controlEnabled: !root.subBusy
                            onClicked: { root.subEditing = true; root.subError = ""; }
                        }

                        SettingsButton {
                            visible: !root.subConfirmDisconnect
                            text: "Disconnect"
                            variant: "quiet"
                            controlEnabled: !root.subBusy
                            onClicked: root.subConfirmDisconnect = true
                        }

                        SettingsButton {
                            visible: root.subConfirmDisconnect
                            text: "Keep"
                            variant: "quiet"
                            controlEnabled: !root.subBusy
                            onClicked: root.subConfirmDisconnect = false
                        }

                        SettingsButton {
                            visible: root.subConfirmDisconnect
                            text: root.subBusy ? "Removing…" : "Disconnect"
                            variant: "danger"
                            controlEnabled: !root.subBusy
                            onClicked: root.setSubscription(null)
                        }
                    }

                    // Collapsed "Connect your calendar" prompt if not configured
                    RowLayout {
                        visible: !subCol.configured && !root.subExpanded && !root.subEditing
                        Layout.fillWidth: true
                        spacing: 8

                        IslandIcon { name: "calendar"; size: 14; tintColor: Theme.primary }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Text { text: "Connect your calendar"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 12; font.weight: Font.Medium }
                            Text { text: "iCal (ICS) subscription · Google, Outlook, or iCloud"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 10 }
                        }
                        SettingsButton {
                            text: "Set up"
                            variant: "secondary"
                            onClicked: root.subExpanded = true
                        }
                    }

                    // Full subscription setup form
                    ColumnLayout {
                        visible: (!subCol.configured && root.subExpanded) || root.subEditing
                        Layout.fillWidth: true
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "Connect iCal (ICS) subscription"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 12; font.weight: Font.DemiBold; Layout.fillWidth: true }
                            SettingsSegmented {
                                value: root.subProvider
                                options: [{ value: "google", label: "Google" }, { value: "outlook", label: "Outlook" }, { value: "icloud", label: "iCloud" }]
                                onSelected: function(p) { root.subProvider = p; }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Repeater {
                                model: root.providers[root.subProvider].steps
                                Text {
                                    required property string modelData
                                    required property int index
                                    text: (index + 1) + ". " + modelData
                                    color: Theme.text_secondary
                                    font.family: Theme.font_family
                                    font.pixelSize: 10
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 28
                                radius: 8
                                color: Qt.rgba(Qt.color(Theme.background).r, Qt.color(Theme.background).g, Qt.color(Theme.background).b, 0.55)
                                border.width: 1
                                border.color: subInput.activeFocus ? Theme.accent : Theme.v_stroke_hi

                                TextInput {
                                    id: subInput
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 8
                                    verticalAlignment: TextInput.AlignVCenter
                                    text: root.subUrlDraft
                                    color: Theme.text
                                    font.family: Theme.mono_family
                                    font.pixelSize: 11
                                    onTextEdited: {
                                        root.subUrlDraft = text;
                                        root.subError = "";
                                    }

                                    Text {
                                        visible: subInput.text === ""
                                        text: root.providers[root.subProvider].example
                                        color: Theme.text_hint
                                        font: subInput.font
                                        elide: Text.ElideRight
                                        width: parent.width
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }
                            }

                            SettingsButton {
                                text: root.subBusy ? "Connecting…" : "Connect"
                                variant: "primary"
                                controlEnabled: !(root.subBusy || root.subUrlDraft.trim() === "")
                                onClicked: root.setSubscription(root.subUrlDraft.trim())
                            }

                            SettingsButton {
                                text: "Cancel"
                                variant: "quiet"
                                controlEnabled: !root.subBusy
                                onClicked: {
                                    root.subEditing = false;
                                    root.subExpanded = false;
                                    root.subError = "";
                                }
                            }
                        }
                    }

                    Text {
                        visible: root.subError !== ""
                        text: root.subError
                        color: Theme.error
                        font.family: Theme.font_family
                        font.pixelSize: 11
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                }
            }

            // Event editor panel (when new event or existing event is selected)
            CalendarEventEditor {
                visible: root.eventSelection !== ""
                Layout.fillWidth: true
                eventRow: root.selectedAgendaRaw()
                anchorDate: root.displayMonth
                onCloseRequested: root.eventSelection = ""
                onSubmitOp: function(op) {
                    ipc.invoke("calendar_command", { op: op }, function(ok, msg) {
                        if (!ok) {
                            root.errorText = typeof msg === "string" ? msg : "Calendar save failed";
                            return;
                        }
                        root.eventSelection = "";
                        root.queryCalendar();
                    });
                }
            }

            // ── MONTH GRID 7x6 ───────────────────────────────────────────
            GridLayout {
                visible: root.viewMode === "month"
                Layout.fillWidth: true
                columns: 7
                columnSpacing: 4
                rowSpacing: 4

                Repeater {
                    model: ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
                    Text {
                        required property string modelData
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: modelData
                        color: Theme.text_hint
                        font.family: Theme.font_family
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                    }
                }

                Repeater {
                    model: root.buildMonthDays()

                    Rectangle {
                        id: dayCell
                        required property var modelData
                        readonly property var dayEvents: root.agendaItems().filter(function(ev) {
                            return ev.dayKeys.indexOf(modelData.key) >= 0;
                        })

                        Layout.fillWidth: true
                        implicitHeight: Math.max(54, dayCol.implicitHeight + 8)
                        radius: 8
                        color: modelData.today ? Theme.v_fill_hi : (modelData.inMonth ? Theme.v_fill : Theme.v_fill_soft)
                        opacity: modelData.inMonth ? 1.0 : 0.45
                        border.width: 1
                        border.color: modelData.today ? Theme.accent : Theme.v_stroke

                        ColumnLayout {
                            id: dayCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 4
                            spacing: 2

                            Text {
                                text: dayCell.modelData.label
                                color: dayCell.modelData.today ? Theme.primary : Theme.text
                                font.family: Theme.font_family
                                font.pixelSize: 10
                                font.weight: dayCell.modelData.today ? Font.Bold : Font.Medium
                            }

                            Repeater {
                                model: dayCell.dayEvents.slice(0, 3)
                                Rectangle {
                                    id: evBadge
                                    required property var modelData
                                    Layout.fillWidth: true
                                    height: 16
                                    radius: 4
                                    color: modelData.allDay ? Theme.primary : Theme.raised
                                    border.width: 1
                                    border.color: Theme.border

                                    Text {
                                        anchors.fill: parent
                                        anchors.leftMargin: 3
                                        anchors.rightMargin: 3
                                        verticalAlignment: Text.AlignVCenter
                                        text: evBadge.modelData.summary
                                        color: evBadge.modelData.allDay ? Theme.background : Theme.text
                                        font.family: Theme.font_family
                                        font.pixelSize: 9
                                        elide: Text.ElideRight
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.eventSelection = evBadge.modelData.instanceKey
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ── AGENDA LIST ──────────────────────────────────────────────
            ColumnLayout {
                visible: root.viewMode === "agenda"
                Layout.fillWidth: true
                spacing: 6

                Text {
                    visible: root.agendaItems().length === 0
                    text: "No events in this window"
                    color: Theme.text_secondary
                    font.family: Theme.font_family
                    font.pixelSize: 12
                }

                Repeater {
                    model: root.agendaItems()
                    Rectangle {
                        id: agRow
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: agCol.implicitHeight + 14
                        radius: 10
                        color: agArea.containsMouse ? Theme.v_hover : Theme.v_fill
                        border.width: 1
                        border.color: Theme.v_stroke

                        ColumnLayout {
                            id: agCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 2

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: agRow.modelData.summary
                                    color: Theme.text
                                    font.family: Theme.font_family
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    Layout.fillWidth: true
                                }
                                Text {
                                    text: agRow.modelData.readOnly ? "Subscription · Read-only" : "Local event"
                                    color: Theme.text_hint
                                    font.family: Theme.font_family
                                    font.pixelSize: 10
                                }
                            }

                            Text {
                                text: agRow.modelData.dateLabel + " · " + (agRow.modelData.allDay ? "All day" : agRow.modelData.timeLabel)
                                color: Theme.text_secondary
                                font.family: Theme.font_family
                                font.pixelSize: 11
                            }

                            Text {
                                visible: agRow.modelData.location !== ""
                                text: agRow.modelData.location
                                color: Theme.text_secondary
                                font.family: Theme.font_family
                                font.pixelSize: 11
                            }
                        }

                        MouseArea {
                            id: agArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.eventSelection = agRow.modelData.instanceKey
                        }
                    }
                }
            }

            // Footer with Refresh button
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    text: "Local dates supplied by calendar service"
                    color: Theme.text_hint
                    font.family: Theme.font_family
                    font.pixelSize: 11
                    Layout.fillWidth: true
                }
                SettingsButton {
                    text: "Refresh"
                    variant: "secondary"
                    onClicked: {
                        ipc.invoke("calendar_refresh", {}, function(ok, msg) {
                            if (!ok) root.errorText = typeof msg === "string" ? msg : "Calendar refresh failed";
                            root.queryCalendar();
                        });
                    }
                }
            }
        }
    }
}
