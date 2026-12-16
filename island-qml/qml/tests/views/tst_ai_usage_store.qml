pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import "../../views"
import "../../views/P8AiUsageStore.js" as Store

Item {
    id: host
    width: 400
    height: 300

    Component { id: chartC; P8AiUsageChart { width: 360; height: 170 } }

    function bucket(c, t) { return { parts: { claude: { cost: c, tokens: t } } } }

    TestCase {
        name: "AiUsageStore"
        when: windowShown

        function test_status_text_never_loading_when_data_exists() {
            const v = { fetchedAt: new Date(1000000).toISOString() };
            compare(Store.statusText(null, true, 5), "Loading…");
            compare(Store.statusText(null, false, 5), "");
            compare(Store.statusText(v, true, 1000000), "Refreshing…");
            verify(Store.statusText(v, true, 1000000).indexOf("Loading") < 0);
        }
        function test_status_text_ages() {
            const at = 10000000;
            const v = { fetchedAt: new Date(at).toISOString() };
            compare(Store.statusText(v, false, at + 5000), "updated just now");
            compare(Store.statusText(v, false, at + 120000), "updated 2m ago");
            compare(Store.statusText(v, false, at + 3 * 3600000), "updated 3h ago");
        }
        function test_store_keeps_last_payload_and_ignores_junk() {
            const p = { local: { available: true } };
            Store.put(p, 42);
            compare(Store.get(), p);
            Store.put(null, 99);
            Store.put("x", 99);
            compare(Store.get(), p, "junk never replaces the last good payload");
            compare(Store.ageMs({}, 142), 100, "falls back to receipt time");
        }
        // Regression: switching metric used to derive ticks from a stale step and create ~350k labels.
        function test_chart_ticks_stay_bounded_on_metric_switch() {
            const buckets = [bucket(0.5, 4000000), bucket(2, 9000000), bucket(1, 1000000)];
            const c = createTemporaryObject(chartC, host, { buckets: buckets, providers: [{ key: "claude", label: "Claude" }], metric: "cost" });
            verify(c);
            verify(c.ticks >= 1 && c.ticks <= 8);
            c.metric = "tokens";
            verify(c.ticks >= 1 && c.ticks <= 8, "ticks " + c.ticks);
            verify(isFinite(c.peak) && c.peak >= 9000000);
            c.metric = "cost";
            verify(c.ticks <= 8);
        }
        function test_chart_all_zero_is_finite() {
            const c = createTemporaryObject(chartC, host, { buckets: [bucket(0, 0)], providers: [{ key: "claude", label: "Claude" }] });
            compare(c.ticks, 1);
            verify(isFinite(c.peak));
        }
    }
}
