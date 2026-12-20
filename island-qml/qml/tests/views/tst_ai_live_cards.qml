pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import com.monolith.island 1.0
import "../../views"
import "../../views/P8LiveCardsModel.js" as Cards
import "../../views/P8AgentLiveStore.js" as Store
import "../../views/P8AgentLiveModel.js" as Feed
import "live_cards_fixture.js" as Fx

Item {
    id: host
    width: 700
    height: 1400

    TestCase {
        name: "AiLiveCards"
        when: windowShown

        function mk(fx, extra) {
            const comp = Qt.createComponent("../../views/P8AgentLive.qml");
            compare(comp.status, Component.Ready, comp.errorString());
            return createTemporaryObject(comp, host, Object.assign({
                width: 700, active: false, historyPage: false, now: Date.now(), fixture: fx,
                claudeFixture: { live: { sessions: [], idleHideMin: 30 } },
            }, extra || {}));
        }
        function texts(item, out) {
            out = out || [];
            if (item && typeof item.text === "string") out.push(item.text);
            const kids = item ? item.children || [] : [];
            for (let i = 0; i < kids.length; i++) texts(kids[i], out);
            return out;
        }
        function has(item, pred) { return texts(item).some(pred); }

        function test_concept_values_for_a_live_session() {
            const now = Date.now();
            const live = mk(Fx.live(now), { now });
            verify(has(live, t => t === "69k / 272k"), texts(live).join("|"));
            verify(has(live, t => t === "25.5%"));
            verify(has(live, t => t.indexOf("2 compactions") === 0 && t.indexOf("12 calls left") > 0));
            verify(has(live, t => t.indexOf("warm") === 0));
            verify(has(live, t => t === "774\u00a0ms"));
            verify(has(live, t => t === "41"));
            verify(findChild(live, "liveTurnCard").visible);
            verify(!findChild(live, "liveEmptyCard").visible);
            verify(has(live, t => t === "main agent") && has(live, t => t === "2 subagents"));
        }

        function test_missing_metrics_are_a_dash_with_a_reason() {
            const now = Date.now();
            const c = Cards.build(Fx.sparse(now).view, now);
            compare(c.turn.ttfb.text, "—");
            verify(c.turn.ttfb.tip.indexOf("habby-metrics") >= 0, c.turn.ttfb.tip);
            compare(c.turn.tps.text, "—");
            verify(c.turn.tps.tip.length > 0);
            compare(c.totals.cost.text, "—");
            verify(c.totals.cost.tip.length > 0);
            compare(c.totals.avgLat.text, "—");
            verify(c.session.toolLine.none);
            verify(c.session.toolLine.durTip.length > 0 || c.session.toolLine.text === "No tool call yet");
            // present metrics never become a dash
            const ok = Cards.build(Fx.live(now).view, now);
            compare(ok.turn.ttfb.text, "774\u00a0ms");
            compare(ok.turn.ttfb.tip, "");
            const live = mk(Fx.sparse(now), { now });
            const ttfb = findChild(live, "turnTtfb");
            verify(ttfb, "turnTtfb exists");
            compare(ttfb.text, "—");
        }

        function test_quota_pill_thresholds() {
            const p = Cards.quotaPills(Fx.groups());
            compare(p.length, 3, "60 % left is not low");
            compare(p[0].sev, "r");
            compare(p[0].text, "Claude · 1% left in session");
            compare(p[1].sev, "a");
            compare(p[2].provider, "openrouter");
            compare(p[2].name, "OpenRouter");
            compare(Cards.quotaPills([{ id: "claude", family: "claude", windows: [{ label: "Session", leftPct: 25, resetText: "1h", elapsed: 0.1 }] }])[0].sev, "a", "25 % is amber");
            compare(Cards.quotaPills([{ id: "claude", family: "claude", windows: [{ label: "Session", leftPct: 9.9, resetText: "1h", elapsed: 0.1 }] }])[0].sev, "r");
            compare(Cards.quotaPills([{ id: "claude", family: "claude", windows: [{ label: "Session", leftPct: 26, resetText: "1h", elapsed: 0.1 }] }]).length, 0);
            compare(Cards.quotaPills([{ id: "claude", family: "claude", windows: [{ label: "Session", leftPct: 0, resetText: "—", elapsed: 1 }] }]).length, 0, "an already reset window is not a warning");
            const now = Date.now();
            const live = mk(Fx.live(now), { now, accounts: Fx.groups() });
            const row = findChild(live, "liveQuotaPills");
            verify(row.visible);
            compare(row.pills.length, 3);
            live.accounts = [];
            verify(!row.visible, "hidden when nothing is low");
        }

        function test_empty_state_keeps_pills_and_shows_last_session() {
            const now = Date.now();
            const live = mk(Fx.empty(now), { now, accounts: Fx.groups() });
            verify(findChild(live, "liveEmptyCard").visible);
            verify(findChild(live, "liveQuotaPills").visible);
            verify(!findChild(live, "liveSessionCard").visible);
            verify(has(live, t => t === "No live session"));
            verify(has(live, t => t === "Fix the flaky test"));
            verify(has(live, t => t === "gpt-6.2-sol"));
            verify(has(live, t => t.indexOf("ended 1h") === 0), texts(live).join("|"));
            const bare = mk(Fx.noHistory(now), { now });
            verify(findChild(bare, "liveEmptyCard").visible);
            verify(has(bare, t => t.indexOf("Start a Hermes session") === 0));
        }

        function test_provider_tables_accept_openrouter() {
            compare(Cards.providerOfModel("openai/gpt-x", null), "codex");
            compare(Cards.providerOfModel("meta/llama", null), "openrouter");
            const icon = Qt.createComponent("../../views/P8ProviderIcon.qml");
            compare(icon.status, Component.Ready, icon.errorString());
            const i = createTemporaryObject(icon, host, { provider: "openrouter", size: 12 });
            verify(i);
            compare(i.provider, "openrouter");
        }

        function test_pause_stops_live_polling() {
            const was = Backend.test_mode;
            Backend.test_mode = "";
            const live = mk(null, { active: true });
            verify(live.polling, "polls while visible");
            live.paused = true;
            verify(!live.polling, "paused: nothing polls");
            live.paused = false;
            verify(live.polling, "resume polls again");
            live.active = false;
            verify(!live.polling, "hidden: nothing polls");
            Backend.test_mode = was;
        }

        function test_stats_pause_button_freezes_live_and_clock() {
            const was = Backend.test_mode;
            Backend.test_mode = "";
            const comp = Qt.createComponent("../../views/P8AiStats.qml");
            compare(comp.status, Component.Ready, comp.errorString());
            const stats = createTemporaryObject(comp, host, { width: 700, height: 900, active: true, page: "live" });
            const live = findChild(stats, "agentLiveCards");
            const btn = findChild(stats, "aiPause");
            verify(btn.visible);
            verify(live.polling);
            verify(stats.usagePolling, "ai_usage feeds the quota pills while Live is open");
            compare(findChild(stats, "aiPauseLabel").text, "Pause stream");
            mouseClick(btn);
            verify(stats.paused);
            verify(!live.polling);
            verify(!stats.usagePolling, "paused: no ai_usage poll either");
            compare(findChild(stats, "aiPauseLabel").text, "Resume stream");
            mouseClick(btn);
            verify(!stats.paused);
            verify(live.polling);
            stats.page = "stats";
            verify(!findChild(stats, "aiPause").visible, "Pause belongs to the Live tab only");
            stats.paused = true;
            verify(stats.usagePolling, "Usage tab is not frozen by a paused Live stream");
            Backend.test_mode = was;
        }

        function test_blocks_only_history_still_works() {
            const now = Date.now();
            const comp = Qt.createComponent("../../views/P8AgentLive.qml");
            compare(comp.status, Component.Ready, comp.errorString());
            const live = createTemporaryObject(comp, host, {
                width: 700, active: false, historyPage: true, blocksOnly: true, now,
                fixture: { view: { v: 1, page: "history", at: now, alerts: [], who: {}, header: {}, sources: {} }, blocks: [] },
            });
            verify(live);
            verify(!findChild(live, "liveSessionCard").visible);
            verify(!findChild(live, "liveEmptyCard").visible);
            verify(!findChild(live, "liveQuotaPills").visible);
        }

        function pickerFixture(now, pinned) {
            const fx = Fx.live(now);
            fx.view.picker = { pinned, candidates: [
                { id: "sess-abc123", title: "Refactor the parser", model: "Opus 5.5", rawModel: "claude-opus-5-5", family: "opus", platform: "tui", status: "tool", at: now - 2000 },
                { id: "astra", title: "Quadra perf", model: "gpt-6.3-astra", rawModel: "gpt-6.3-astra", family: null, platform: "tui", status: "idle", at: now - 300000 },
            ] };
            return fx;
        }

        function test_picker_rows_and_label() {
            const now = Date.now();
            const auto = Cards.picker(pickerFixture(now, null).view, now);
            compare(auto.label, "Auto");
            compare(auto.pinned, "");
            compare(auto.rows.length, 2);
            compare(auto.rows[0].value, "sess-abc123");
            verify(auto.rows[0].live);
            compare(auto.rows[1].provider, "codex");
            verify(!auto.rows[1].live);
            compare(auto.rows[1].age, "5m ago");
            compare(auto.rows[0].age, "just now");
            compare(Cards.picker(pickerFixture(now, "astra").view, now).label, "Pinned");
            compare(Cards.picker({}, now).rows.length, 0, "an old reply without a picker");
        }

        function test_picker_on_the_session_card_pins_the_shared_feed() {
            const now = Date.now();
            const live = mk(pickerFixture(now, null), { now });
            const picker = findChild(live, "liveSessionPicker");
            verify(picker && picker.visible);
            compare(findChild(picker, "livePickerLabel").text, "Auto");
            compare(picker.current, "sess-abc123");
            mouseClick(picker);
            tryVerify(() => picker.open);
            keyClick(Qt.Key_Escape);
            tryVerify(() => !picker.open);
            picker.picked("astra");
            const feed = Store.liveFeed({ poll: () => Promise.resolve({}), blocks: () => Promise.resolve([]) });
            compare(feed.pinned, "astra");
            picker.picked("");
            compare(feed.pinned, null);
            const pinned = mk(pickerFixture(now, "astra"), { now });
            compare(findChild(findChild(pinned, "liveSessionPicker"), "livePickerLabel").text, "Pinned");
        }

        function test_feed_sends_the_pin_and_takes_the_reply_s() {
            const sent = [];
            let reply = { pinned: "cont" };
            const feed = new Feed.AgentLiveFeed({ poll: req => { sent.push(req); return Promise.resolve(reply); }, blocks: () => Promise.resolve([]) });
            feed.pinned = "rotated";
            let done = false;
            feed.request(null, "live").then(() => { done = true; });
            tryVerify(() => done);
            compare(sent[0].pinned, "rotated");
            compare(feed.pinned, "cont", "follows the compression continuation Rust resolved");
            reply = { pinned: null };
            done = false;
            feed.request(null, "live").then(() => { done = true; });
            tryVerify(() => done);
            compare(feed.pinned, null, "a closed chat drops back to Auto");
            // A pick made while a read is in flight wins over that read's reply.
            let resolve;
            const slow = new Feed.AgentLiveFeed({ poll: () => new Promise(r => { resolve = r; }), blocks: () => Promise.resolve([]) });
            done = false;
            slow.request(null, "live").then(() => { done = true; });
            slow.pinned = "astra";
            resolve({ pinned: null });
            tryVerify(() => done);
            compare(slow.pinned, "astra");
        }

        function test_a_destroyed_call_settles_its_pending_reads() {
            const comp = Qt.createComponent("../../views/P8LiveCall.qml");
            compare(comp.status, Component.Ready, comp.errorString());
            const call = comp.createObject(host);
            let err = null;
            call.call("agent_live_raw", { req: {} }).then(() => { err = "resolved"; }, e => { err = String(e); });
            call.destroy();
            tryVerify(() => err !== null);
            verify(err.indexOf("cancelled") >= 0, err);
        }
    }
}
