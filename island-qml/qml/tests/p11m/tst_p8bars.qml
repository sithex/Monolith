pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import QtQuick.Layouts
import com.monolith.island 1.0
import "../../views"
import "../../views/P8AiUsageModel.js" as U
import "../../views/P8Fixtures.js" as Fx

// P11-M / P12-M: three poll cycles (equal data, brand-new objects, new clock) must keep every card, bar,
// heatmap cell, KV row and step chip alive across all P8 views; P8LiveMeter/P8Gauge only animate on value changes.
Item {
    id: host
    width: 700
    height: 900
    property real now: Date.now()
    readonly property real t0: Date.now()
    // Reset times of five-hour windows are fixed instants (AgentLiveUsage.tsx:18 keys the bar slots by resetAt).
    function poll(n) {
        const u = Fx.ai(n);
        u.live.blocks = u.live.blocks.map((b, i) => ({ peak: b.peak, resetAt: t0 - (6 - i) * 18000000 }));
        return u;
    }
    property var usage: poll(now)

    ColumnLayout {
        id: ov
        width: 700
        P8AiUsageHero { Layout.fillWidth: true; model: U.view(host.usage, { env: "all", provider: "all", range: "30d" }) }
        P8AiUsageTotals { Layout.fillWidth: true; model: U.view(host.usage, { env: "all", provider: "all", range: "30d" }) }
        P8AiUsageBreakdown { Layout.fillWidth: true; model: U.view(host.usage, { env: "all", provider: "all", range: "30d" }); tab: "activity" }
    }

    P8ClaudeCode {
        id: cc
        width: 700
        active: true
        now: host.now
        fixture: host.usage.claude
    }

    P8AgentLive {
        id: agLive
        width: 700
        active: true
        historyPage: false
        now: host.now
        fixture: host.usage.live
        claudeFixture: host.usage.claude
    }

    P8AgentHistory {
        id: agHist
        width: 700
        active: true
        now: host.now
        result: host.usage.live
        blocks: host.usage.live.blocks
        claude: host.usage.claude
    }

    P8LiveMeter {
        id: meter
        width: 240
        value: 20
    }

    P8Gauge {
        id: gauge
        width: 240
        title: "Usage"
        percent: 25
    }

    function items(root, out) {
        for (let i = 0; i < root.children.length; ++i) {
            out.push(root.children[i]);
            items(root.children[i], out);
        }
        return out;
    }

    function easeOutVal(p) {
        if (p <= 0) return 0;
        if (p >= 1) return 1;
        let lo = 0, hi = 1;
        for (let k = 0; k < 20; ++k) {
            const u = 0.5 * (lo + hi);
            const x = 3 * (1 - u) * (1 - u) * u * 0.23 + 3 * (1 - u) * u * u * 0.32 + u * u * u;
            if (x < p) lo = u; else hi = u;
        }
        const u = 0.5 * (lo + hi);
        return 1 - Math.pow(1 - u, 3);
    }

    TestCase {
        name: "P8Bars"
        when: windowShown

        function checkThreePolls(label, item) {
            const before = host.items(item, []);
            const descs = before.map(it => {
                let d = String(it).replace(/0x[0-9a-f]+/, "");
                if (it.text !== undefined)
                    d += ":" + String(it.text).slice(0, 24);
                if (it.objectName)
                    d += "#" + it.objectName;
                return d + "<" + String(it.parent).replace(/0x[0-9a-f]+/, "") + "@" + Math.round(it.x) + "," + Math.round(it.y);
            });
            verify(before.length > 10, label + " built (" + before.length + ")");
            for (let k = 1; k <= 3; ++k) {
                host.now = host.now + 30000;
                host.usage = host.poll(host.now);
                wait(30);
            }
            const after = new Set(host.items(item, []));
            let lost = 0;
            const names = [];
            for (let i = 0; i < before.length; ++i) {
                if (!after.has(before[i])) {
                    lost++;
                    if (names.length < 14)
                        names.push(descs[i]);
                }
            }
            if (lost > 0)
                console.log("LOST " + label + ": " + names.join(" | "));
            compare(lost, 0, label + " items re-created by polling (" + lost + "/" + before.length + ")");
        }

        function test_no_regeneration_over_three_polls() {
            Theme.reduce_motion = true;
            wait(50);
            checkThreePolls("P8AiUsage", ov);
            checkThreePolls("P8ClaudeCode", cc);
            checkThreePolls("P8AgentLive", agLive);
            checkThreePolls("P8AgentHistory", agHist);

            // The Activity heatmap renders one cell per day bin with real intensities.
            const all = host.items(ov, []);
            const coloredCells = all.filter(it => it.width === 8 && it.height === 8 && it.radius === 2 && it.color !== undefined);
            compare(coloredCells.length, 90, "all 90 activity heatmap cells rendered");
            const activeCells = coloredCells.filter(c => c.opacity < 1);
            verify(activeCells.length > 20, "heatmap cells carry real day colors (" + activeCells.length + ")");
        }

        function test_meter_and_gauge_animate_only_value_changes() {
            Theme.reduce_motion = true;
            Theme.animation_speed = 100;
            meter.value = 20;
            gauge.percent = 25;
            // Resize must snap immediately (width/layout is never animated).
            meter.width = 360;
            gauge.width = 360;
            compare(meter.shownRatio, 0.2);
            compare(gauge.shownRatio, 0.25);

            // Change just the value with motion enabled.
            Theme.reduce_motion = false;
            const t0 = Date.now();
            meter.value = 80;
            gauge.percent = 85;
            const samples = [];
            for (let f = 0; f < 20; ++f) {
                wait(16);
                samples.push({ dt: Date.now() - t0, m: meter.shownRatio, g: gauge.shownRatio });
            }
            verify(Math.abs(meter.shownRatio - 0.8) < 0.02, "meter settled at 0.8 (got " + meter.shownRatio + ")");
            verify(Math.abs(gauge.shownRatio - 0.85) < 0.02, "gauge settled at 0.85 (got " + gauge.shownRatio + ")");
            let sq = 0;
            for (const s of samples) {
                const e = host.easeOutVal(Math.max(0, Math.min(1, s.dt / 280)));
                sq += Math.pow((s.m - (0.2 + 0.6 * e)) / 0.6, 2) + Math.pow((s.g - (0.25 + 0.6 * e)) / 0.6, 2);
            }
            const rmse = Math.sqrt(sq / (2 * samples.length));
            verify(rmse < 0.16, "meter/gauge value curve matches 280ms ease-out (rmse=" + rmse + ")");
            Theme.reduce_motion = true;
        }
    }
}
