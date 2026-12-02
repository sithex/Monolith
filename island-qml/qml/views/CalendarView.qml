pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import com.monolith.island 1.0
import "./settings"

Item {
    id: root

    property bool active: true
    property var viewData: null
    property var persistedState: null

    SettingsIpc { id: ipc }

    property bool localSetupSkipped: Boolean(viewData && viewData.settings && viewData.settings.calendarSetupSkipped)
    readonly property var _viewSettings: viewData ? viewData.settings : null
    on_ViewSettingsChanged: {
        if (_viewSettings && _viewSettings.calendarSetupSkipped !== undefined)
            localSetupSkipped = Boolean(_viewSettings.calendarSetupSkipped);
    }
    readonly property bool setupSkipped: localSetupSkipped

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
                "On a computer, open calendar.google.com (the phone app can’t show this link).",
                "Click the gear ⚙ → Settings, then pick your calendar under “Settings for my calendars” on the left.",
                "Scroll to “Integrate calendar” and copy “Secret address in iCal format” (it ends in basic.ics).",
                "Paste it below and press Connect. Repeat “Change link” to switch calendars later."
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
            if (urlOrNull !== null && root.setupSkipped) {
                root.localSetupSkipped = false;
                ipc.invoke("settings_patch", { patch: { calendarSetupSkipped: false } }, function(_o, _d) {});
            }
            root.queryCalendar();
        });
    }

    function skipSetup() {
        subError = "";
        ipc.invoke("settings_patch", { patch: { calendarSetupSkipped: true } }, function(ok, data) {
            if (!ok) {
                root.subError = typeof data === "string" ? data : "Could not save calendar preference";
                return;
            }
            root.localSetupSkipped = true;
            root.subEditing = false;
        });
    }

    Connections {
        target: Backend
        function onEvent(name, payloadJson) {
            if (name === "calendar-changed" && root.active) {
                root.queryCalendar();
            } else if (name === "settings-changed") {
                try {
                    let s = JSON.parse(payloadJson);
                    if (s && s.calendarSetupSkipped !== undefined) {
                        root.localSetupSkipped = Boolean(s.calendarSetupSkipped);
                    }
                } catch (e) {}
            }
        }
    }

    Component.onCompleted: {
        if (persistedState && persistedState.contentY > 0)
            Qt.callLater(() => { calScroll.contentY = persistedState.contentY; });
        if (ipc.bootstrapAllowed) {
            queryCalendar();
            if (!viewData) {
                ipc.invoke("settings_get", {}, function(ok, s) {
                    if (ok && s && s.calendarSetupSkipped !== undefined) {
                        root.localSetupSkipped = Boolean(s.calendarSetupSkipped);
                    }
                });
            }
        }
    }
    Component.onDestruction: {
        if (persistedState) persistedState.contentY = calScroll.contentY;
    }
    onActiveChanged: if (active && ipc.bootstrapAllowed) queryCalendar()
    onDisplayMonthChanged: {
        eventSelection = "";
        if (ipc.bootstrapAllowed) queryCalendar();
    }

    AppScrollPane {
        id: calScroll
        anchors.fill: parent
        anchors.rightMargin: -6
        contentWidth: width
        contentHeight: calCol.implicitHeight + 12

        ColumnLayout {
            id: calCol
            width: calScroll.width - 12
            spacing: 14 // workshop-apps.css:2 (.app-stack)

            // Top toolbar: Prev/Month label/Next + Month / Agenda buttons
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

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
                    font.pixelSize: 15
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

                SettingsButton {
                    text: "Month"
                    variant: "secondary"
                    pressedHighlight: root.viewMode === "month"
                    onClicked: root.viewMode = "month"
                }

                SettingsButton {
                    text: "Agenda"
                    variant: "secondary"
                    pressedHighlight: root.viewMode === "agenda"
                    onClicked: root.viewMode = "agenda"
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

            // Subscription banner / card (hidden when unconfigured and skipped, preserving local features and existing accounts)
            Rectangle {
                visible: subCol.configured || root.subEditing || !root.setupSkipped
                Layout.fillWidth: true
                implicitHeight: subCol.implicitHeight + 28
                radius: 16
                color: Theme.is_light && Theme.translucent
                    ? Qt.rgba(Qt.color(Theme.text).r, Qt.color(Theme.text).g, Qt.color(Theme.text).b, 0.06)
                    : Theme.v_fill
                border.width: 0.5
                border.color: Theme.v_stroke

                ColumnLayout {
                    id: subCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 14
                    spacing: 10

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
                            Text { text: "Calendar subscription connected"; color: Theme.text; font.family: Theme.font_family; font.pixelSize: 13; font.weight: Font.DemiBold }
                            Text { text: "Phone calendar · read-only · refreshes ~15 min"; color: Theme.text_secondary; font.family: Theme.font_family; font.pixelSize: 11 }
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

                    // Full subscription setup form (shown directly when !configured or when editing)
                    ColumnLayout {
                        visible: !subCol.configured || root.subEditing
                        Layout.fillWidth: true
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            IslandIcon { name: "calendar"; size: 22; tintColor: Theme.error }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    text: subCol.configured ? "Change calendar subscription" : "Connect your calendar"
                                    color: Theme.text
                                    font.family: Theme.font_family
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                }
                                Text {
                                    text: "iCal (ICS) subscription · read-only"
                                    color: Theme.text_secondary
                                    font.family: Theme.font_family
                                    font.pixelSize: 11
                                }
                            }
                        }

                        Text {
                            text: "Shows your phone’s calendar here. Add an event on your phone and it appears on the island within about 15 minutes. It is one-way: events you create on the island stay on this PC. No password is shared; the private link is stored only on this PC and never shown again."
                            color: Theme.text_secondary
                            font.family: Theme.font_family
                            font.pixelSize: 13
                            lineHeight: 1.35
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }

                        SettingsSegmented {
                            value: root.subProvider
                            options: [{ value: "google", label: "Google" }, { value: "outlook", label: "Outlook" }, { value: "icloud", label: "iCloud" }]
                            onSelected: function(p) { root.subProvider = p; }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            Repeater {
                                model: root.providers[root.subProvider].steps
                                Text {
                                    required property string modelData
                                    required property int index
                                    text: (index + 1) + ". " + modelData
                                    color: Theme.text
                                    font.family: Theme.font_family
                                    font.pixelSize: 13
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 34
                                radius: 10
                                color: Qt.rgba(Qt.color(Theme.background).r, Qt.color(Theme.background).g, Qt.color(Theme.background).b, 0.55)
                                border.width: 0.5
                                border.color: subInput.activeFocus ? Theme.accent : Theme.v_stroke_hi

                                TextInput {
                                    id: subInput
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    verticalAlignment: TextInput.AlignVCenter
                                    text: root.subUrlDraft
                                    color: Theme.text
                                    font.family: Theme.mono_family
                                    font.pixelSize: 12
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
                                Layout.preferredHeight: 34
                                text: root.subBusy ? "Connecting…" : "Connect"
                                variant: "primary"
                                controlEnabled: !(root.subBusy || root.subUrlDraft.trim() === "")
                                onClicked: root.setSubscription(root.subUrlDraft.trim())
                            }

                            SettingsButton {
                                visible: root.subEditing
                                text: "Cancel"
                                variant: "quiet"
                                controlEnabled: !root.subBusy
                                onClicked: {
                                    root.subEditing = false;
                                    root.subError = "";
                                }
                            }

                            SettingsButton {
                                visible: !subCol.configured && !root.subEditing
                                text: "Skip for now"
                                variant: "quiet"
                                controlEnabled: !root.subBusy
                                onClicked: root.skipSetup()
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

            // Secondary action row below subscription card
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                SettingsButton {
                    text: "New local event"
                    variant: "secondary"
                    onClicked: root.eventSelection = "new"
                }

                Item { Layout.fillWidth: true }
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
            Rectangle {
                visible: root.viewMode === "month"
                Layout.fillWidth: true
                implicitHeight: monthGrid.implicitHeight + 2
                radius: 16
                color: "transparent"
                border.width: 1
                border.color: Theme.v_stroke_hi
                clip: true

                // .month-grid clips its weekday strip to its rounded 1 px border.
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 1
                    height: 32
                    topLeftRadius: 15
                    topRightRadius: 15
                    bottomLeftRadius: 0
                    bottomRightRadius: 0
                    color: Theme.surface
                }

                GridLayout {
                    id: monthGrid
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 1
                    columns: 7
                    columnSpacing: 0
                    rowSpacing: 0

                    Repeater {
                        model: ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
                        Rectangle {
                            id: wdCell
                            required property string modelData
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            implicitHeight: 32 // workshop-apps.css:31, 11px × 1.5 + 2 × 8px
                            color: "transparent"

                            Text {
                                anchors.centerIn: parent
                                text: wdCell.modelData
                                color: Theme.text_hint
                                font.family: Theme.font_family
                                font.pixelSize: 11
                                font.weight: Font.Normal
                            }
                        }
                    }

                    Repeater {
                        model: root.buildMonthDays()

                        Rectangle {
                            id: dayCell
                            required property var modelData
                            required property int index
                            readonly property var dayEvents: root.agendaItems().filter(function(ev) {
                                return ev.dayKeys.indexOf(modelData.key) >= 0;
                            })

                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            implicitHeight: Math.max(calCol.width <= 420 ? 54 : 88, dayCol.implicitHeight + 9)
                            color: "transparent"

                            Rectangle {
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.right: parent.right
                                height: 1
                                color: Theme.v_stroke
                            }

                            ColumnLayout {
                                id: dayCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 4
                                spacing: 4

                                Text {
                                    Layout.leftMargin: 4
                                    text: dayCell.modelData.label
                                    color: dayCell.modelData.today ? Theme.accent : (dayCell.modelData.inMonth ? Theme.text : Theme.text_hint)
                                    font.family: Theme.font_family
                                    font.pixelSize: 11
                                    font.weight: dayCell.modelData.today ? Font.DemiBold : Font.Normal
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
