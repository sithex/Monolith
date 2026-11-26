import QtQuick
import QtTest
import "../../views"
import "../../views/P8AiModel.js" as Ai
import "../../views/P8Fixtures.js" as Fx

// P11-M: three poll cycles (equal data, brand-new objects, new clock) must keep every card / bar item alive.
Item {
    id: host
    width: 700
    height: 900
    property real now: Date.now()
    property var usage: Fx.ai(now)

    P8AiOverview {
        id: ov
        width: 700
        projection: Ai.dashboard(host.usage, "today", host.now)
        periodLabel: "Today"
        now: host.now
    }

    function items(root, out) {
        for (let i = 0; i < root.children.length; ++i) {
            out.push(root.children[i]);
            items(root.children[i], out);
        }
        return out;
    }

    TestCase {
        name: "P8Bars"
        when: windowShown
        function test_no_regeneration_over_three_polls() {
            wait(50);
            const before = host.items(ov, []);
            const names = before.map(it => String(it).replace(/_QMLTYPE.*|\(0x.*/, ""));
            verify(before.length > 20, "overview built (" + before.length + " items)");
            for (let k = 1; k <= 3; ++k) {
                host.now = host.now + 30000;
                host.usage = Fx.ai(host.now);
                wait(30);
            }
            console.log("PROJ", JSON.stringify(ov.projection.accounts[0].windows), host.now);
            const after = new Set(host.items(ov, []));
            let lost = 0;
            for (const it of before)
                if (!after.has(it))
                    lost++;
            const kinds = {};
            before.forEach((it, i) => { if (!after.has(it)) kinds[names[i]] = (kinds[names[i]] || 0) + 1; });
            console.log("LOST", lost, "of", before.length, JSON.stringify(kinds));
            compare(lost, 0, "items re-created by polling");
        }
    }
}
