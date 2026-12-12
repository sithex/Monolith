pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"

Rectangle {
    id: host
    width: 720
    height: 680
    color: "black"

    Component {
        id: calendar
        CalendarView {
            width: host.width
            height: host.height
            displayMonth: new Date(2026, 11, 1)
            calendarData: ({
                configured: true, stale: false,
                agenda: [{
                    uid: "team", summary: "Team day", location: "Workshop",
                    source: "subscription", readOnly: true, allDay: true,
                    startS: new Date(2026, 11, 2).getTime() / 1000,
                    endS: new Date(2026, 11, 3).getTime() / 1000
                }]
            })
        }
    }

    function findVisible(item, matches) {
        if (!item.visible)
            return null;
        if (matches(item))
            return item;
        for (const child of item.children) {
            const match = findVisible(child, matches);
            if (match)
                return match;
        }
        return null;
    }

    TestCase {
        name: "CalendarComponents"
        when: windowShown
        property CalendarView view

        function init() {
            view = createTemporaryObject(calendar, host);
            verify(view !== null);
            waitForPolish(view);
        }

        function labeled(text) {
            waitForPolish(host.Window.window);
            const item = host.findVisible(view, it => it.text === text);
            verify(item !== null, text);
            return item;
        }

        function test_multiday_event_shares_one_agenda_row_until_refresh() {
            const event = Object.assign({}, view.calendarData.agenda[0], {
                endS: new Date(2026, 11, 4).getTime() / 1000
            });
            view.calendarData = { configured: true, stale: false, agenda: [event] };
            const first = host.findVisible(view, it => it.modelData?.key === "2026-12-02");
            const second = host.findVisible(view, it => it.modelData?.key === "2026-12-03");
            compare(first.dayEvents.length, 1);
            compare(second.dayEvents.length, 1);
            verify(first.dayEvents[0] === second.dayEvents[0], "day cells must share the formatted row");
            view.eventSelection = first.dayEvents[0].instanceKey;
            view.calendarData = { configured: true, stale: false, agenda: [Object.assign({}, event, { summary: "Moved" })] };
            compare(second.dayEvents[0].summary, "Moved");
            compare(view.selectedAgendaRaw().summary, "Moved");
        }

        function test_month_navigation_and_responsive_day_cells() {
            mouseClick(labeled("‹"));
            compare(view.displayMonth.getMonth(), 10);
            mouseClick(labeled("›"));
            compare(view.displayMonth.getMonth(), 11);
            const day = host.findVisible(view, it => it.modelData?.key === "2026-12-02");
            verify(day !== null);
            compare(day.implicitHeight, 88);
            // The scroll pane extends 6 px past the view and the column reserves 12 px.
            view.width = 426;
            tryCompare(day, "implicitHeight", 54);
            view.width = 427;
            tryCompare(day, "implicitHeight", 88);
        }

        function test_month_badge_and_agenda_row_open_the_same_event() {
            const badge = labeled("Team day").parent;
            verify(waitForRendering(badge));
            const point = badge.mapToItem(host, badge.width - 6, badge.height / 2);
            compare(grabImage(host).pixel(Math.round(point.x), Math.round(point.y)), Theme.primary);
            mouseClick(badge);
            const selection = "subscription:team:" + view.calendarData.agenda[0].startS;
            compare(view.eventSelection, selection);
            mouseClick(labeled("Close event"));

            mouseClick(labeled("Agenda"));
            compare(view.viewMode, "agenda");
            verify(labeled("Workshop").width > 0);
            mouseClick(labeled("Team day"));
            compare(view.eventSelection, selection);
            compare(view.selectedAgendaRaw().readOnly, true);
            mouseClick(labeled("Close event"));

            view.calendarData = { configured: true, stale: false, agenda: [] };
            verify(labeled("No events in this window").visible);
            mouseClick(labeled("Month"));
            compare(view.viewMode, "month");
        }

        function test_change_subscription_and_keep_connected() {
            mouseClick(labeled("Change link"));
            compare(view.subEditing, true);
            mouseClick(labeled("iCloud"));
            compare(view.subProvider, "icloud");
            verify(labeled(view.providers.icloud.example).visible);
            mouseClick(labeled("Cancel"));
            compare(view.subEditing, false);
            mouseClick(labeled("Disconnect"));
            compare(view.subConfirmDisconnect, true);
            mouseClick(labeled("Keep"));
            compare(view.subConfirmDisconnect, false);
            verify(labeled("Calendar subscription connected").visible);
        }
    }
}
