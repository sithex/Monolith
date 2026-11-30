pragma ComponentBehavior: Bound
import QtQuick
import com.monolith.island 1.0
import "../qml/views"

Window {
    id: win
    width: 1280; height: 800
    visible: true
    readonly property var tabs: ["general", "appearance", "notch", "companion", "notifications", "apps", "terminal", "advanced"]
    property int page: 0
    property string previous: ""
    property var pages: ({})
    SettingsView { id: view; x: 100; y: 100; width: 738; height: 550 }

    Component.onCompleted: Backend.test_mode = "p11m"
    function rect(item) {
        const p = item.mapToItem(view, 0, 0);
        return [p.x - 6, p.y - 4, item.width, item.height];
    }
    function walk(item, fn) {
        if (!item.visible) return;
        fn(item);
        for (const child of item.children) walk(child, fn);
    }
    function measure() {
        const data = {cards:[], rows:{}};
        walk(view, (item) => {
            if (item.modelData?.tab === view.currentTab && item.item?.width > 100)
                data.cards.push([item.modelData.title, rect(item.item)]);
            if (item.objectName === "companion-picker") {
                data.companion = item.children.filter(c => c.visible).map(c => [rect(c), c.implicitHeight,
                    c.children.filter(k => k.visible).map(k => [rect(k), k.implicitHeight, k.children[1]?.columns ?? null])]);
            }
            if (!item.rowSpec || item.rId === undefined) return;
            const body = item.children.find(i => i.height > 1);
            const inner = body?.children.find(i => i.spacing !== undefined);
            const line = inner?.children[0];
            const label = line?.children[0], loader = line?.children[1];
            const control = loader?.item, controls = [];
            if (control?.visible) {
                if (String(control).startsWith('SettingsRange')) {
                    controls.push(["pill-range", rect(control.children[0])], ["", rect(control.children[1])]);
                } else {
                    controls.push([String(control).split('(')[0], rect(control)]);
                }
            }
            if (!line?.visible) {
                const editor = inner?.children.find(i => i.visible && i.item)?.item;
                if (editor) controls.push([String(editor).split('(')[0], rect(editor)]);
            }
            data.rows[item.rId] = {rect:rect(item), label:label?.visible ? rect(label) : null, controls};
        });
        return data;
    }
    FrameAnimation {
        running: win.page < win.tabs.length
        onTriggered: {
            const data = win.measure(), value = JSON.stringify(data);
            if (!data.cards.length || data.cards.some(c => c[1][3] <= 0) || value !== win.previous) {
                win.previous = value;
                return;
            }
            win.pages[view.currentTab] = data;
            if (++win.page < win.tabs.length) {
                win.previous = "";
                view.selectTab(win.tabs[win.page]);
            } else {
                console.log('P14M_RECTS ' + JSON.stringify(win.pages));
                Qt.quit();
            }
        }
    }
}
