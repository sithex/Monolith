pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"
import "../../views/P8Fixtures.js" as Fx
import "../../views/P8AiUsageStore.js" as Store

Item {
    id: host
    width: 780; height: 740
    Component { id: stats; P8AiStats { x: 10; y: 10; height: 710; active: false; page: 'limits' } }
    SignalSpy { id: fade; signalName: "opacityChanged" }
    SignalSpy { id: changes; signalName: "currentChanged" }
    TestCase {
        name: "AiProviders"
        when: windowShown
        readonly property var ids: ["claude", "antigravity", "codex"]
        readonly property real clock: Date.UTC(2026, 9, 1)
        function cleanup() {
            changes.target = null;
            fade.target = null;
            Theme.reduce_motion = true;
            Theme.animation_speed = 100;
            mouseMove(host, 1, 1);
        }
        function make(width, selected, fixture) {
            mouseMove(host, 1, 1);
            const s = createTemporaryObject(stats, host, {
                width, page: "limits", now: clock, providerFilter: selected || "all", fixture: fixture === undefined ? Fx.ai(clock) : fixture
            });
            verify(s);
            waitForItemPolished(s);
            return s;
        }
        function panel(group, i) { return findChild(group, "aiPanel-" + ids[i]); }
        function checkLayout(group, w) {
            compare(group.width, w);
            tryCompare(group, "height", Math.max(280, 28 + 36 + 86 * group.rowsShown + 62), 1000, 'sized to its limit rows, not the page');
            verify(group.rowsShown >= 1 && group.rowsShown <= 3);
            compare(group.rail, Math.round(Math.max(108, Math.min(165, w * .21))));
            compare(group.wide, Math.max(group.rail, w - 2 * (group.rail + group.gap)));
            let edge = 0;
            for (let i = 0; i < 3; ++i) {
                const p = panel(group, i);
                compare(p.x, edge);
                compare(p.height, group.height);
                verify(p.width >= group.rail - 1);
                const details = findChild(p, "aiDetails-" + ids[i]);
                compare(details.width, group.wide - 36, "text layout never follows the moving edge");
                verify(p.clip, "details are clipped by the growing panel, never reflowed");
                verify(details.x === 18);
                edge = p.x + p.width + group.gap;
            }
            compare(edge - group.gap, w);
        }
        function settled(group, w, current) {
            checkLayout(group, w);
            compare(group.current, current);
            compare(group.progress, 1);
            for (let i = 0; i < 3; ++i) {
                const p = panel(group, i);
                compare(p.width, i === current ? group.wide : group.rail);
                const mark = findChild(p, "aiMark-" + ids[i]);
                compare(mark.visible, i !== current);
                if (i !== current) {
                    verify(Math.abs(mark.x + mark.width / 2 - p.width / 2) <= .5);
                    verify(Math.abs(mark.y + mark.height / 2 - p.height / 2) <= .5);
                    verify(mark.width >= 64 && mark.width <= 72, "official mark 64-72 px");
                }
                const d = findChild(p, "aiDetails-" + ids[i]);
                compare(d.opacity, i === current ? 1 : 0);
                compare(p.Accessible.name, ["Claude", "Antigravity", "Codex"][i]);
                compare(p.Accessible.expanded, i === current);
            }
        }
        function test_initial_selection_and_cache() {
            Theme.reduce_motion = false;
            for (const key of ["all", "antigravity", "codex", "openrouter"]) {
                const s = make(498, key);
                const g = findChild(s, "aiProviders");
                settled(g, 498, Math.max(0, ids.indexOf(key)));
                s.visible = false;
            }
            const saved = Store.payload, time = Store.receivedMs;
            try {
                Store.put(Fx.ai(clock), clock);
                const s = make(738, "all", null);
                const g = findChild(s, "aiProviders");
                verify(g.summaries[0].tokens > 0);
                verify(!s.usagePolling);
                compare(g.mapToItem(s, 0, 0).y, findChild(s, "aiTopBar").height + s.spacing);
                s.page = "live";
                verify(!g.visible);
                s.page = "limits";
                verify(g.visible);
                compare(findChild(s, "aiHero"), null, "Stats not built before its first visit");
                compare(findChild(s, "aiLimits"), null);
                compare(findChild(s, "aiPace"), null, "Pace card is gone");
                s.page = "stats";
                verify(!g.visible && findChild(s, "aiHero").visible);
                s.metric = "tokens";
                verify(!g.visible && findChild(s, "aiHero").visible);
            } finally {
                Store.payload = saved;
                Store.receivedMs = time;
            }
        }
        function test_pointer_sequence_data() { return [{ tag: "compact", w: 498 }, { tag: "wide", w: 738 }]; }
        function test_pointer_sequence(data) {
            const s = make(data.w), g = findChild(s, "aiProviders");
            const model = s.model, top = findChild(s, "aiTopBar");
            const baseline = [top.x, top.y, top.width, top.height];
            Theme.reduce_motion = false;
            Theme.animation_speed = 200;
            compare(g.duration, 250);
            changes.target = g;
            changes.clear();
            settled(g, data.w, 0);
            for (let round = 0; round < 2; ++round) {
                for (const i of [1, 2, 1, 0]) {
                    const p = panel(g, i);
                    mouseMove(p, p.width / 2, p.height / 2);
                    tryCompare(g, "current", i, 400);
                    wait(300);
                    settled(g, data.w, i);
                    compare(s.providerFilter, "all");
                    verify(s.model === model);
                    compare([top.x, top.y, top.width, top.height], baseline);
                }
                mouseMove(host, 1, 1);
                compare(g.current, 0, "exit retains the last panel");
            }
            compare(changes.count, 8, "one selection per real movement");
        }
        function test_boundary_and_rapid_reversal() {
            const s = make(738), g = findChild(s, "aiProviders");
            Theme.reduce_motion = false;
            Theme.animation_speed = 50;
            compare(g.duration, 1000);
            changes.target = g;
            changes.clear();
            mouseMove(g, g.wide + 3, 60); // gap
            wait(120);
            compare(g.current, 0);
            const boundary = panel(g, 1).x + 1;
            mouseMove(g, boundary, 60);
            tryCompare(g, "current", 1, 400);
            wait(60);
            verify(g.progress > 0 && g.progress < 1);
            checkLayout(g, 738);
            const old = panel(g, 1).width;
            mouseMove(g, g.width - 8, 60); // outside the overlay scrollbar
            tryCompare(g, "current", 2, 400);
            verify(Math.abs(panel(g, 1).width - old) < 80, "no jump on retarget");
            wait(48);
            checkLayout(g, 738);
            mouseMove(g, 3, 60);
            tryCompare(g, "current", 0, 400);
            wait(65);
            checkLayout(g, 738);
            wait(1100);
            settled(g, 738, 0);
            fade.target = findChild(g, "aiDetails-antigravity");
            fade.clear();
            mouseMove(g, boundary, 61);
            tryCompare(g, "current", 1, 400);
            wait(1100);
            settled(g, 738, 1);
            verify(fade.count > 1, "details fade through intermediate opacity");
            compare(changes.count, 4, "a moving edge under a stationary pointer must not select");
            mouseMove(host, 1, 1);
            settled(g, 738, 1);
        }
        function test_hover_intent_and_instant_click() {
            Theme.reduce_motion = true;
            const s = make(738), g = findChild(s, "aiProviders");
            compare(g.hoverIntentMs, 70);
            changes.target = g;
            changes.clear();
            const p1 = panel(g, 1);
            mouseMove(g, p1.x + 20, 60);
            compare(g.current, 0, "no dwell, no switch");
            mouseMove(host, 1, 1);          // leave before the dwell elapses
            wait(120);
            compare(g.current, 0, "a sweep across never switches");
            compare(changes.count, 0);
            mouseMove(g, p1.x + 20, 60);
            tryCompare(g, "current", 1, 400);
            compare(changes.count, 1);
            mouseMove(host, 1, 1);
            mouseClick(g, panel(g, 2).x + 20, 60);
            compare(g.current, 2, "click is instant");
        }
        function test_geometry_numbers() {
            for (const c of [{ w: 738, rail: 155, wide: 408 }, { w: 498, rail: 108, wide: 262 }]) {
                const s = make(c.w), g = findChild(s, "aiProviders");
                compare(g.rail, c.rail);
                compare(g.wide, c.wide);
                compare(panel(g, 0).width, c.wide);
                compare(panel(g, 1).width, c.rail);
                s.visible = false;
            }
        }
        function test_pace_lines_and_tick() {
            const s = make(738), g = findChild(s, "aiProviders");
            const p = panel(g, 0);
            const verdict = findChild(p, "aiPaceVerdict"), used = findChild(p, "aiPaceUsed");
            verify(verdict && used);
            verify(/% used · \d+% of window gone/.test(used.text), used.text);
            verify(verdict.text === "" || /^(runs out in ~|≈ \d+% at reset|too early to project|limit reached)/.test(verdict.text), verdict.text);
            const bar = findChild(p, "aiPaceBar"), track = bar;
            verify(bar && track);
            const win = g.summaries[0].windows[0];
            if (win.elapsed !== null) {
                const tick = findChild(bar, "aiLimitPace");
                verify(tick, "tick present");
                verify(Math.abs((tick.x + tick.width / 2) / track.width - (1 - win.elapsed)) < .02, "tick at 1 - elapsed");
            }
            verify(findChild(p, "aiPreviewName") !== null);
        }
        function test_keyboard_tap_motion_off_and_filters() {
            Theme.reduce_motion = true;
            const s = make(498), g = findChild(s, "aiProviders");
            findChild(s, "aiProviderFilter").selected("codex");
            settled(g, 498, 2);
            const p = panel(g, 1);
            mouseClick(p, 12, 50);
            settled(g, 498, 1);
            const tap = touchEvent(g);
            tap.press(0, g, 12, 50).commit();
            tap.release(0, g, 12, 50).commit();
            wait(30);
            settled(g, 498, 0);
            panel(g, 0).forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Tab);
            verify(p.activeFocus);
            keyClick(Qt.Key_Space);
            settled(g, 498, 1);
            keyClick(Qt.Key_Right);
            settled(g, 498, 2);
            verify(panel(g, 2).activeFocus);
            keyClick(Qt.Key_Left);
            settled(g, 498, 1);
            panel(g, 0).forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            settled(g, 498, 0);
            compare(s.providerFilter, "codex");
            const before = g.summaries[0].tokens;
            s.range = "30d";
            verify(g.summaries[0].tokens > before);
            s.envFilter = "cli";
            compare(g.summaries[2].tokens, null);
            compare(g.summaries[2].windows[0].leftPct, 80);
            compare(g.summaries[0].windows[0].leftPct, 57);
            Theme.reduce_motion = false;
            mouseMove(g, 490, 50);
            wait(120);
            Theme.reduce_motion = true;
            settled(g, 498, 2);
        }
        function test_rail_marks_have_brand_pixels() {
            const s = make(498);
            const g = findChild(s, "aiProviders");
            function tones(key) {
                const mark = findChild(g, "aiMark-" + key);
                const pos = mark.mapToItem(host, 0, 0);
                const image = grabImage(host);
                let warm = 0, cool = 0;
                for (let y = pos.y; y < pos.y + mark.height; ++y) {
                    for (let x = pos.x; x < pos.x + mark.width; ++x) {
                        const diff = image.red(x, y) - image.blue(x, y);
                        if (diff > 60) ++warm;
                        if (diff < -60) ++cool;
                    }
                }
                return [warm, cool];
            }
            wait(40);
            const arch = tones("antigravity");
            verify(arch[0] > 20 && arch[1] > 20, "multicolor arch " + arch);
            verify(tones("codex")[1] > 80);
            mouseMove(g, 480, 50);
            wait(200);
            verify(tones("claude")[0] > 80);
        }
        function test_unavailable_zero_and_extra_windows() {
            const f = Fx.ai(clock);
            f.local.available = false;
            f.account.accounts.push({ provider: "antigravity", windows: [null, 100, 0, 21].map((u, i) => ({
                label: "Current session", detail: "Model " + i, used_percent: u,
                resets_at: i === 0 ? null : new Date(clock + 3600000 * i).toISOString()
            })) });
            const s = make(498, "antigravity", f), g = findChild(s, "aiProviders"), p = panel(g, 1);
            compare(findChild(p, "aiPanelTokens").text, "—");
            compare(findChild(p, "aiRemaining").text, "—");
            verify(!findChild(p, "aiPaceBar").visible);
            const next = findChild(p, "aiNextWindows");
            verify(next.visible);
            mouseClick(next);
            compare(findChild(p, "aiWindowName").text, "Model 3 · Session");
            compare(findChild(p, "aiRemaining").text, "79% left");
            compare(findChild(p, "aiReset").text, "↻ 3h 0m");
            const track = findChild(p, "aiPaceBar");
            verify(Math.abs(track.children[0].width / track.width - .79) < .001);
            mouseClick(next);
            compare(findChild(p, "aiWindowName").text, "Model 0 · Session");
            s.fixture = Fx.ai(clock);
            verify(!next.visible);
            settled(g, 498, 1);
        }
    }
}