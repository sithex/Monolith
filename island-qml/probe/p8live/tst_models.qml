import QtQuick
import QtTest
import "../../qml/views/P8AgentLiveModel.js" as AL
import "../../qml/views/P8ClaudeCodeModel.js" as CC

// V4 (QML JS engine) smoke of the ported models: compact replies, classes, Map/Set.
TestCase {
    name: "P8LiveModels"

    function test_exports() {
        verify(typeof AL.buildView === "function")
        verify(typeof AL.AgentLiveFeed === "function")
        verify(typeof CC.TranscriptScan === "function")
    }

    function test_log_session_reply() {
        const log = AL.decodeLogSessions({
            sess_1: { calls: [{ n: 3, prompt: 100 }], steps: [{ ms: 2500 }], contextLength: 200000 },
            malformed: { calls: [{ latencyS: "NaN" }], steps: [], specialNumbers: true },
        })
        verify(log.sessions.has("sess_1"))
        compare(log.sessions.get("sess_1").calls[0].n, 3)
        compare(log.sessions.get("sess_1").calls[0].prompt, 100)
        compare(log.sessions.get("sess_1").steps[0].ms, 2500)
        compare(log.sessions.get("sess_1").contextLength, 200000)
        verify(isNaN(log.sessions.get("malformed").calls[0].latencyS))
    }

    function test_cost_and_family() {
        verify(AL.costOf("claude-opus-5-5", { input: 100, output: 73, cacheRead: 1000, cacheWrite: 10, cacheWrite1h: 10 }, false) > 0)
        compare(AL.costOf("unknown-model", { input: 1, output: 1 }, false), null)
    }

    function test_claude_scan() {
        const u = { input: 100, output: 50, cacheRead: 1000, cacheWrite: 20, cw1h: 0, fast: false }
        const s = new CC.TranscriptScan("p/s.jsonl", false)
        s.onFact({ t: "a", at: 1, model: "claude-opus-5-5", key: "m|r", side: false, ep: "cli", cwd: "/w", stop: "end_turn", tool: null, chars: 10, sig: 0, u: u })
        compare(s.agg.calls, 1)
        compare(s.agg.output, 50)
        compare(s.ctx.used, 1120)
    }
}
