pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0

Window {
    id: win
    visibility: Window.FullScreen
    flags: Qt.FramelessWindowHint
    width: 1280
    height: 800
    color: Theme.backdrop
    property var firstPage: null
    property int phase: 0

    function find(item, predicate) {
        if (predicate(item)) return item;
        for (const child of item.children) {
            const match = find(child, predicate);
            if (match) return match;
        }
        return null;
    }
    function settingsPage() { return find(pager, i => typeof i.jumpToSetting === "function"); }
    function gear() { return find(pager, i => i.visible && i.Accessible.name === "Notification settings"); }
    function nextClick(label) {
        const button = gear();
        if (!button || !win.active) return false;
        const p = button.mapToItem(null, button.width / 2, button.height / 2);
        console.log("P14N_GEAR_CLICK " + JSON.stringify({label, x: Math.round(p.x), y: Math.round(p.y), at: Date.now()}));
        return true;
    }
    function landed(label) {
        const page = settingsPage();
        if (Shell.view !== "settings" || page?.currentTab !== "notifications") return false;
        const row = find(page, i => i.rId === "notificationsEnabled");
        if (!row?.activeFocus || !row.isHighlighted || page.pendingScrollRow) return false;
        const bounds = row.mapToItem(null, 0, 0, row.width, row.height);
        if (bounds.y < pager.y || bounds.y + bounds.height > pager.y + pager.height) return false;
        if (label === "warm" && firstPage !== page) return false;
        firstPage = page;
        console.log("P14N_GEAR_LANDED " + JSON.stringify({label, row: row.rId, focused: row.activeFocus,
            highlight: row.isHighlighted, at: Date.now(), rect: [bounds.x, bounds.y, bounds.width, bounds.height]}));
        page.grabToImage(result => {
            if (!result.saveToFile("gear-" + label + ".png")) Qt.exit(1);
            else if (label === "warm") { console.log("P14N_GEAR_PASS"); Qt.quit(); }
            else Shell.select_view("notifications");
        });
        return true;
    }
    QtObject {
        id: data
        property var notifications: []
        property var settings: ({})
        property var launcher: ({ editing: false })
        signal openNotificationSettings
        function call(command, args, done) { if (done) done(true, []); }
    }
    ViewPager {
        id: pager
        x: 260
        width: 760
        height: 640
        outerChrome: 0
        viewData: data
    }
    FrameAnimation {
        running: win.phase < 4
        onTriggered: {
            switch (win.phase) {
            case 0:
                if (!win.settingsPage() && win.nextClick("cold")) ++win.phase;
                break;
            case 1:
                if (win.landed("cold")) ++win.phase;
                break;
            case 2:
                if (Shell.view === "notifications" && win.settingsPage() === win.firstPage && win.nextClick("warm")) ++win.phase;
                break;
            case 3:
                if (win.landed("warm")) ++win.phase;
                break;
            }
        }
    }
}
