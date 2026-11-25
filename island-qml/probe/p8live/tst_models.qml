import QtQuick
import QtTest
import "../../qml/views/P8AgentLiveModel.js" as AL
import "../../qml/views/P8ClaudeCodeModel.js" as CC

// V4 (QML JS engine) smoke of the ported models: parsing, regexes without named groups, classes, Map/Set.
TestCase {
    name: "P8LiveModels"

    function test_exports() {
        verify(typeof AL.buildView === "function")
        verify(typeof AL.AgentLiveFeed === "function")
        verify(typeof CC.TranscriptScan === "function")
    }

    function test_log_regexes() {
        const line = "2026-11-04 12:00:01,123 INFO [sess_1] agent.conversation_loop: API call #3: model=claude-opus-5-5 provider=anthropic in=100 out=50 total=150 latency=1.5s"
        const ev = AL.parseLogLine(line)
        verify(ev !== null)
        compare(ev.kind, "call")
        compare(ev.call.sid, "sess_1")
        compare(ev.call.n, 3)
        compare(ev.call.prompt, 100)
        const tool = AL.parseLogLine("2026-11-04 12:00:02,000 INFO [sess_1] agent.tool_executor: Tool terminal completed (2.5s)")
        compare(tool.kind, "tool")
        compare(tool.ms, 2500)
        const ctx = AL.parseLogLine("2026-11-04 12:00:00,000 INFO agent.context_compressor: Context compressor initialized: model=x context_length=200000")
        compare(ctx.kind, "ctx")
        compare(ctx.sid, null)
        compare(ctx.contextLength, 200000)
        compare(AL.parseLogLine("nope"), null)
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
