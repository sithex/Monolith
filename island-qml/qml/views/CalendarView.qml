pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import com.monolith.island 1.0
import "./settings"
import "calendar" as CalendarParts

Item {
    id: root
    function sideEntranceSections() {
        return calCol.children.map(child => [child]);
    }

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

    readonly property var agendaItems: {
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
        let items = agendaItems;
        for (let i = 0; i < items.length; ++i) {
            if (items[i].instanceKey === eventSelection) return items[i].raw;
        }
        return null;
    }

    // An event to open as soon as its month has loaded.
    property string wantedEvent: ""
    function takeLanding() {
        const target = viewData ? viewData.takeLanding("calendar") : null;
        if (!target)
            return;
        const day = new Date(target.startS * 1000);
        wantedEvent = target.key;
        displayMonth = new Date(day.getFullYear(), day.getMonth(), 1);
        if (ipc.bootstrapAllowed)
            queryCalendar();
    }
    function openWantedEvent() {
        const key = wantedEvent;
        wantedEvent = "";
        if (!agendaItems.some(item => item.instanceKey === key))
            return;
        eventSelection = key;
        calScroll.contentY = 0;
    }
    Connections {
        target: root.viewData
        function onLandingChanged() { root.takeLanding(); }
    }

    property bool queryStarted: false
    function queryCalendar() {
        queryStarted = true;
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
            if (root.wantedEvent && start.getTime() === root.displayMonth.getTime())
                root.openWantedEvent();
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
        takeLanding();
        if (ipc.bootstrapAllowed) {
            // The initial displayMonth binding can already have requested this month.
            if (!queryStarted) queryCalendar();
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

            CalendarParts.CalendarToolbar {
                view: root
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

            CalendarParts.CalendarSubscriptionCard {
                view: root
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

            CalendarParts.CalendarMonthGrid {
                view: root
                columnWidth: calCol.width
            }

            CalendarParts.CalendarAgenda {
                view: root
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
