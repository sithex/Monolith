.pragma library
// Ported from Tauri UI v5.4.1 (removed) agent-live-model.ts.
// This file is the QML-side source of truth; keep behavior identical to the TS model.
var __awaiter = (this && this.__awaiter) || function (thisArg, _arguments, P, generator) {
    function adopt(value) { return value instanceof P ? value : new P(function (resolve) { resolve(value); }); }
    return new (P || (P = Promise))(function (resolve, reject) {
        function fulfilled(value) { try { step(generator.next(value)); } catch (e) { reject(e); } }
        function rejected(value) { try { step(generator["throw"](value)); } catch (e) { reject(e); } }
        function step(result) { result.done ? resolve(result.value) : adopt(result.value).then(fulfilled, rejected); }
        step((generator = generator.apply(thisArg, _arguments || [])).next());
    });
};
/**
 * Exact model match (review m6: never guess a price for a future model): the family-version id, optionally
 * prefixed (`claude-`, `anthropic/claude-`) and optionally followed by a date stamp (`-20251001`) and a
 * bracket tag (`[1m]`), and nothing else. `claude-sonnet-5-1` or `claude-opus-5-50` match no row -> no price.
 */
function exactModel(...ids) {
    return new RegExp(`(?:^|[^a-z0-9])(?:${ids.join('|')})(?:-\\d{8})?(?:\\[[a-z0-9]+\\])?$`, 'i');
}
const PRICES = [
    { match: exactModel('opus-5-5'), price: { input: 4, output: 20, cacheRead: 0.2, cacheWrite: 5, cacheWrite1h: 8, fast: 2 } },
    { match: exactModel('fable-5-1'), price: { input: 10, output: 50, cacheRead: 0.25, cacheWrite: 12.5, cacheWrite1h: 20 } },
    { match: exactModel('sonnet-5', 'sonnet-4-6', 'sonnet-4-5', 'sonnet-4'), price: { input: 3, output: 15, cacheRead: 0.3, cacheWrite: 3.75, cacheWrite1h: 6 } },
    { match: exactModel('haiku-4-5'), price: { input: 1, output: 5, cacheRead: 0.1, cacheWrite: 1.25, cacheWrite1h: 2 } },
];
function priceFor(model) {
    var _a, _b;
    if (!model) {
        return null;
    }
    return (_b = (_a = PRICES.find(p => p.match.test(model))) === null || _a === void 0 ? void 0 : _a.price) !== null && _b !== void 0 ? _b : null;
}
/**
 * API-equivalent $ of one call; `input` = UNCACHED input (Anthropic semantics). `cacheWrite` is priced as a
 * 5-minute write, the optional `cacheWrite1h` as a 1-hour write; `fast` applies the fast-mode multiplier.
 */
function costOf(model, t, fast = false) {
    var _a;
    const p = priceFor(model);
    if (!p) {
        return null;
    }
    const base = (t.input * p.input + t.output * p.output + t.cacheRead * p.cacheRead + t.cacheWrite * p.cacheWrite + ((_a = t.cacheWrite1h) !== null && _a !== void 0 ? _a : 0) * p.cacheWrite1h) / 1e6;
    return fast && p.fast ? base * p.fast : base;
}
// ---------------------------------------------------------------------------------------------
// small helpers
function isObj(x) {
    return !!x && typeof x === 'object' && !Array.isArray(x);
}
function numOr(x, fallback = null) {
    return typeof x === 'number' && isFinite(x) ? x : fallback;
}
function strOr(x, fallback = null) {
    return typeof x === 'string' ? x : fallback;
}
/** epoch seconds, epoch ms or ISO string -> epoch ms; null when unparseable */
function toMs(x) {
    if (typeof x === 'number' && isFinite(x)) {
        return x < 1e11 ? Math.round(x * 1000) : Math.round(x);
    }
    if (typeof x === 'string' && x.trim()) {
        if (/^\d+(\.\d+)?$/.test(x.trim())) {
            return toMs(parseFloat(x));
        }
        const t = Date.parse(x);
        return isNaN(t) ? null : t;
    }
    return null;
}
function median(xs) {
    if (!xs.length) {
        return null;
    }
    const s = [...xs].sort((a, b) => a - b);
    const m = Math.floor(s.length / 2);
    return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2;
}
function truncate(s, n) {
    if (typeof s !== 'string') {
        return null;
    }
    // strip control characters (the renderer uses textContent, this only keeps rows on one line)
    // eslint-disable-next-line no-control-regex
    const clean = s.replace(/[\u0000-\u001f\u007f]+/g, ' ').trim();
    return clean.length > n ? clean.slice(0, n - 1) + '\u2026' : clean;
}
const TS_RX = /^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}):(\d{2}),(\d{3}) /;
/** V4 lacks named capture groups: same exec() contract, `groups` rebuilt from capture order. */
function namedRx(re, names) {
    return { exec(text) {
        const m = re.exec(text);
        if (!m) return null;
        const groups = {};
        names.forEach((name, i) => { if (name) groups[name] = m[i + 1]; });
        m.groups = groups;
        return m;
    } };
}
const CALL_RX = namedRx(/\[([^\]\s]+)\] agent\.conversation_loop: API call #(\d+): model=(\S+) provider=(\S+) in=(\d+) out=(\d+) total=(\d+) latency=([\d.]+)s(?: cache=(\d+)\/(\d+) \((\d+)%\))?(?: write=(\d+))?(?: id=(\S+))?(?: upstream=(\S+))?/, ["sid","n","model","prov","in","out","tot","lat","cr","pt","pct","cw","id","up"]);
const CALL_UNAVAIL_RX = namedRx(/\[([^\]\s]+)\] agent\.conversation_loop: API call #(\d+): model=(\S+) provider=(\S+) in=\? out=\?/, ["sid","n","model","prov"]);
const TURN_END_RX = namedRx(/\[([^\]\s]+)\] agent\.conversation_loop: Turn ended: reason=([^\s(]+)/, ["sid","reason"]);
const TOOL_RX = namedRx(/\[([^\]\s]+)\] agent\.tool_executor: [Tt]ool ([\w.:-]+) (completed|failed|returned error) \(([\d.]+)s/, ["sid","tool","st","s"]);
const ERR_RX = namedRx(/^\S+ \S+ (?:ERROR|WARNING) \[([^\]\s]+)\] agent\.conversation_loop: (?:API call failed|Retrying API call)/, ["sid"]);
const CTX_RX = namedRx(/(?:\[([^\]\s]+)\] )?agent\.context_compressor: Context compressor initialized: .*?context_length=(\d+)/, ["sid","len"]);
/** "2026-10-20 19:32:14,028" (local time) -> epoch ms */
function parseLogTime(line) {
    const m = TS_RX.exec(line);
    if (!m) {
        return null;
    }
    return new Date(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +m[6], +m[7]).getTime();
}
function parseLogLine(line) {
    var _a, _b, _c;
    if (line.length > 20000) {
        return null;
    }
    const at = parseLogTime(line);
    if (at === null) {
        return null;
    }
    if (line.includes('API call #')) {
        const m = CALL_RX.exec(line);
        if (m === null || m === void 0 ? void 0 : m.groups) {
            const g = m.groups;
            return {
                kind: 'call',
                call: {
                    sid: g.sid, n: +g.n, model: g.model, provider: g.prov,
                    prompt: +g.in, output: +g.out, latencyS: +g.lat,
                    cacheRead: g.cr !== undefined ? +g.cr : null,
                    cacheWrite: g.cw !== undefined ? +g.cw : null,
                    hitPct: g.pct !== undefined ? +g.pct : null,
                    id: (_a = g.id) !== null && _a !== void 0 ? _a : null, upstream: (_b = g.up) !== null && _b !== void 0 ? _b : null, at,
                },
            };
        }
        const u = CALL_UNAVAIL_RX.exec(line);
        if (u === null || u === void 0 ? void 0 : u.groups) {
            const g = u.groups;
            return {
                kind: 'call',
                call: { sid: g.sid, n: +g.n, model: g.model, provider: g.prov, prompt: null, output: null, latencyS: null, cacheRead: null, cacheWrite: null, hitPct: null, id: null, upstream: null, at },
            };
        }
    }
    if (line.includes('Turn ended:')) {
        const m = TURN_END_RX.exec(line);
        if (m === null || m === void 0 ? void 0 : m.groups) {
            return { kind: 'turnEnd', sid: m.groups.sid, at, reason: m.groups.reason };
        }
    }
    if (line.includes('agent.tool_executor:')) {
        const m = TOOL_RX.exec(line);
        if (m === null || m === void 0 ? void 0 : m.groups) {
            return { kind: 'tool', sid: m.groups.sid, at, tool: m.groups.tool, status: m.groups.st === 'completed' ? 'ok' : 'error', ms: Math.round(parseFloat(m.groups.s) * 1000) };
        }
    }
    if (line.includes('context_length=')) {
        const m = CTX_RX.exec(line);
        if (m === null || m === void 0 ? void 0 : m.groups) {
            return { kind: 'ctx', sid: (_c = m.groups.sid) !== null && _c !== void 0 ? _c : null, at, contextLength: +m.groups.len };
        }
    }
    const e = ERR_RX.exec(line);
    if (e) {
        const what = /429|rate.?limit/i.test(line) ? 'rate-limited' : /overloaded|529/i.test(line) ? 'overloaded' : 'api-error';
        return { kind: 'error', sid: e.groups.sid, at, what };
    }
    return null;
}
/** Per-session aggregation of parsed log events (bounded memory). */
class LogState {
    constructor() {
        this.sessions = new Map();
        this.lastError = null;
        this.lastContextLength = null;
        this.lines = 0;
    }
    get(sid) {
        let s = this.sessions.get(sid);
        if (!s) {
            s = { calls: [], turnStart: 0, lastTurnEndAt: null, turns: [], steps: [], lastError: null, contextLength: null, lastAt: 0 };
            this.sessions.set(sid, s);
            if (this.sessions.size > 200) {
                // drop the least recently active session
                let oldest = null;
                let t = Infinity;
                for (const [k, v] of this.sessions) {
                    if (v.lastAt < t) {
                        t = v.lastAt;
                        oldest = k;
                    }
                }
                if (oldest !== null) {
                    this.sessions.delete(oldest);
                }
            }
        }
        return s;
    }
    apply(ev) {
        this.lines++;
        switch (ev.kind) {
            case 'call': {
                const s = this.get(ev.call.sid);
                s.calls.push(ev.call);
                s.lastAt = ev.call.at;
                if (s.calls.length > 120) {
                    const drop = s.calls.length - 120;
                    s.calls.splice(0, drop);
                    s.turnStart = Math.max(0, s.turnStart - drop);
                }
                break;
            }
            case 'turnEnd': {
                const s = this.get(ev.sid);
                const turnCalls = s.calls.slice(s.turnStart);
                let cost = 0;
                for (const c of turnCalls) {
                    const k = callCost(c);
                    cost = k === null || cost === null ? null : cost + k;
                }
                s.turns.push({ endAt: ev.at, calls: turnCalls.length, cost });
                if (s.turns.length > 50) {
                    s.turns.shift();
                }
                s.turnStart = s.calls.length;
                s.lastTurnEndAt = ev.at;
                s.lastAt = ev.at;
                break;
            }
            case 'tool': {
                const s = this.get(ev.sid);
                s.steps.push({ tool: ev.tool, status: ev.status, ms: ev.ms, at: ev.at });
                if (s.steps.length > 5) {
                    s.steps.shift();
                }
                s.lastAt = ev.at;
                break;
            }
            case 'error': {
                // per session only: the dock alerts on the live session's own retry lines (review minor 14)
                this.lastError = { at: ev.at, what: ev.what };
                this.get(ev.sid).lastError = { at: ev.at, what: ev.what };
                break;
            }
            case 'ctx': {
                this.lastContextLength = ev.contextLength;
                if (ev.sid) {
                    this.get(ev.sid).contextLength = ev.contextLength;
                }
                break;
            }
        }
    }
}
function callCost(c) {
    var _a, _b;
    if (c.prompt === null || c.output === null) {
        return null;
    }
    const cr = (_a = c.cacheRead) !== null && _a !== void 0 ? _a : 0;
    const cw = (_b = c.cacheWrite) !== null && _b !== void 0 ? _b : 0;
    return costOf(c.model, { input: Math.max(0, c.prompt - cr - cw), output: c.output, cacheRead: cr, cacheWrite: cw });
}
/**
 * Centenaria replacement for Habby's LogTailer (rotation-safe agent.log tailer, SPIKE-metrics C9). The webview
 * has no fs: Rust (agent_live_raw, services/agent_live.rs) does Habby's open -> read [cursor, size) -> close,
 * the inode-change / shrink rotation check, the drain of agent.log.1, the first-read window (last 512 KiB,
 * partial first line dropped) and returns only COMPLETE lines plus an opaque cursor. This side keeps the cursor
 * for the next request and feeds each line through parseLogLine -> LogState.apply, like Habby's LogReader.
 * `rotated` lines are already in order (old file's rest first), so nothing is flushed or reset here; the
 * LogState keeps every session across a rotation (Habby: same).
 */
class LogAccumulator {
    constructor(onLine) {
        this.onLine = onLine;
        this.state = new LogState();
        this.cursor = null;
        this.stats = { reads: 0, rotations: 0, lines: 0, lastLines: 0, error: null };
    }
    /** apply one AgentLiveRaw.log; returns the log error (null = ok), the LogReader.tick() contract */
    feed(chunk) {
        var _a;
        if (!isObj(chunk)) {
            this.stats.error = 'agent.log n/a';
            return this.stats.error;
        }
        this.stats.reads++;
        this.stats.error = strOr(chunk.error);
        if (chunk.rotated === true) {
            this.stats.rotations++;
        }
        if (typeof chunk.cursor === 'string') {
            this.cursor = chunk.cursor;
        }
        const lines = Array.isArray(chunk.lines) ? chunk.lines : [];
        this.stats.lastLines = lines.length;
        for (const raw of lines) {
            if (typeof raw !== 'string') {
                continue;
            }
            const line = raw.endsWith('\r') ? raw.slice(0, -1) : raw;
            this.stats.lines++;
            (_a = this.onLine) === null || _a === void 0 ? void 0 : _a.call(this, line);
            const ev = parseLogLine(line);
            if (ev) {
                this.state.apply(ev);
            }
        }
        return this.stats.error;
    }
}
function parseActiveSessions(raw) {
    const entries = Array.isArray(raw === null || raw === void 0 ? void 0 : raw.entries) ? raw.entries : Array.isArray(raw) ? raw : [];
    const out = [];
    for (const e of entries) {
        if (!isObj(e) || typeof e.session_id !== 'string' || typeof e.pid !== 'number') {
            continue;
        }
        const md = isObj(e.metadata) ? e.metadata : null;
        const chatId = strOr(md === null || md === void 0 ? void 0 : md.chat_id);
        out.push(Object.assign({ pid: e.pid, sessionId: e.session_id, surface: strOr(e.surface), startedAt: toMs(e.started_at) }, (chatId ? { chatId, platform: strOr(md === null || md === void 0 ? void 0 : md.platform) } : {})));
    }
    return out;
}
/** All descendant pids of rootPid (parent-pid walk; ppid reuse is harmless here: read-only matching). */
function descendants(procs, rootPid) {
    var _a, _b;
    const kids = new Map();
    for (const p of procs) {
        if (p.pid === p.ppid) {
            continue;
        }
        const list = (_a = kids.get(p.ppid)) !== null && _a !== void 0 ? _a : [];
        list.push(p.pid);
        kids.set(p.ppid, list);
    }
    const out = new Set();
    const stack = [rootPid];
    while (stack.length) {
        const pid = stack.pop();
        for (const k of (_b = kids.get(pid)) !== null && _b !== void 0 ? _b : []) {
            if (!out.has(k)) {
                out.add(k);
                stack.push(k);
            }
        }
    }
    return out;
}
/**
 * Which Hermes session belongs to this Habby: an active_sessions entry whose pid is a descendant of the
 * Habby main process (the TUI gateway python under hermes.exe under the PTY). Fallback: the newest
 * entry whose pid still runs (surface tui preferred). procs = null (no koffi): newest entry, labelled
 * 'unverified' (its pid may be dead).
 */
function resolveSession(entries, procs, habbyPid) {
    const byNewest = (a, b) => { var _a, _b; return ((_a = b.startedAt) !== null && _a !== void 0 ? _a : 0) - ((_b = a.startedAt) !== null && _b !== void 0 ? _b : 0); };
    const tuiFirst = (a, b) => (a.surface === 'tui' ? 0 : 1) - (b.surface === 'tui' ? 0 : 1) || byNewest(a, b);
    if (procs) {
        const mine = descendants(procs, habbyPid);
        const own = entries.filter(e => mine.has(e.pid)).sort(tuiFirst);
        if (own.length) {
            return { entry: own[0], matchedBy: 'habby-child' };
        }
        const alive = new Set(procs.map(p => p.pid));
        const live = entries.filter(e => alive.has(e.pid)).sort(tuiFirst);
        return live.length ? { entry: live[0], matchedBy: 'newest-live' } : { entry: null, matchedBy: 'none' };
    }
    const all = [...entries].sort(tuiFirst);
    return all.length ? { entry: all[0], matchedBy: 'unverified' } : { entry: null, matchedBy: 'none' };
}
const STATUSES = ['idle', 'thinking', 'tool', 'waiting', 'compacting', 'error'];
function normBreakdown(b) {
    var _a, _b, _c, _d;
    const out = [];
    if (Array.isArray(b)) {
        for (const x of b) {
            const label = (_b = (_a = strOr(x === null || x === void 0 ? void 0 : x.label)) !== null && _a !== void 0 ? _a : strOr(x === null || x === void 0 ? void 0 : x.name)) !== null && _b !== void 0 ? _b : strOr(x === null || x === void 0 ? void 0 : x.category);
            const tokens = (_c = numOr(x === null || x === void 0 ? void 0 : x.tokens)) !== null && _c !== void 0 ? _c : numOr(x === null || x === void 0 ? void 0 : x.value);
            if (label && tokens !== null) {
                out.push({ label: truncate(label, 32), tokens });
            }
        }
    }
    else if (isObj(b)) {
        for (const [k, v] of Object.entries(b)) {
            const tokens = (_d = numOr(v)) !== null && _d !== void 0 ? _d : numOr(v === null || v === void 0 ? void 0 : v.tokens);
            if (tokens !== null) {
                out.push({ label: truncate(k.replace(/_/g, ' '), 32), tokens });
            }
        }
    }
    return out.length ? out.slice(0, 12) : null;
}
function normSnapSession(s) {
    var _a, _b, _c, _d, _e, _f;
    const t = isObj(s.turn) ? s.turn : null;
    const ct = isObj(s.current_tool) ? s.current_tool : null;
    const lc = isObj(s.last_call) ? s.last_call : null;
    const cx = isObj(s.context) ? s.context : null;
    const w = isObj(s.waiting) ? s.waiting : null;
    return {
        status: STATUSES.includes(s.status) ? s.status : null,
        model: strOr(s.model),
        turn: t ? { startedAt: toMs(t.started_at), calls: numOr(t.calls), input: numOr(t.input), output: numOr(t.output), cacheRead: numOr(t.cache_read), cacheWrite: numOr(t.cache_write), cost: numOr(t.cost_usd) } : null,
        currentTool: ct && typeof ct.name === 'string' ? { name: truncate(ct.name, 48), preview: truncate(ct.preview, 60), startedAt: toMs(ct.started_at) } : null,
        steps: (Array.isArray(s.steps) ? s.steps : []).filter((x) => isObj(x) && typeof x.tool === 'string').slice(-5).map((x) => ({
            tool: truncate(x.tool, 32), status: x.status === 'error' ? 'error' : x.status === 'running' ? 'running' : 'ok', ms: numOr(x.ms),
        })),
        lastCall: lc ? { input: numOr(lc.in), output: numOr(lc.out), cacheRead: numOr(lc.cache_read), cacheWrite: numOr(lc.cache_write), prompt: numOr(lc.prompt), ttfbMs: numOr(lc.ttfb_ms), latencyMs: numOr(lc.latency_ms), at: toMs(lc.at) } : null,
        context: cx ? { used: numOr(cx.used), max: numOr(cx.max), pct: numOr(cx.pct), estimated: !!cx.estimated, breakdown: normBreakdown(cx.breakdown) } : null,
        waiting: w ? { kind: (_a = strOr(w.kind)) !== null && _a !== void 0 ? _a : 'input', since: toMs(w.since) } : null,
        subagents: (Array.isArray(s.subagents) ? s.subagents : []).filter(isObj).slice(0, 30).map((a, i) => {
            var _a, _b;
            return ({
                id: (_b = (_a = strOr(a.session_id)) !== null && _a !== void 0 ? _a : strOr(a.id)) !== null && _b !== void 0 ? _b : String(i), goal: truncate(a.goal, 80), role: truncate(a.role, 24), model: strOr(a.model), status: strOr(a.status),
                startedAt: toMs(a.started_at), ms: numOr(a.ms), tools: numOr(a.tools), input: numOr(a.input), output: numOr(a.output),
                cacheRead: numOr(a.cache_read), cacheWrite: numOr(a.cache_write), cost: numOr(a.cost_usd),
            });
        }),
        compressions: numOr(s.compressions),
        parentSessionId: (_b = strOr(s.parent_session_id)) !== null && _b !== void 0 ? _b : strOr(s.parent),
        role: truncate(strOr(s.role), 24),
        goal: truncate(strOr(s.goal), 80),
        startedAt: toMs((_c = s.started_at) !== null && _c !== void 0 ? _c : s.first_seen),
        toolsByName: normToolsByName((_d = s.tools_by_name) !== null && _d !== void 0 ? _d : (_e = s.totals) === null || _e === void 0 ? void 0 : _e.tools_by_name),
        totals: normTotals(isObj(s.session) ? s.session : isObj(s.totals) ? s.totals : null),
        turns: (_f = numOr(s.turns)) !== null && _f !== void 0 ? _f : numOr(s.turn_count),
        background: isObj(s.background) ? { calls: numOr(s.background.calls), cost: numOr(s.background.cost_usd), tools: numOr(s.background.tool_calls) } : null,
        promptHistory: (Array.isArray(s.prompt_history) ? s.prompt_history : []).filter((x) => numOr(x) !== null).slice(-10),
        continuedTo: strOr(s.continued_to),
        continuedFrom: strOr(s.continued_from),
    };
}
function normToolsByName(x) {
    var _a, _b, _c, _d;
    const out = [];
    if (isObj(x)) {
        for (const [k, v] of Object.entries(x)) {
            const n = (_b = (_a = numOr(v)) !== null && _a !== void 0 ? _a : numOr(v === null || v === void 0 ? void 0 : v.count)) !== null && _b !== void 0 ? _b : numOr(v === null || v === void 0 ? void 0 : v.n);
            if (n !== null) {
                out.push({ name: truncate(k, 32), n });
            }
        }
    }
    else if (Array.isArray(x)) {
        for (const v of x) {
            const name = (_c = strOr(v === null || v === void 0 ? void 0 : v.name)) !== null && _c !== void 0 ? _c : strOr(v === null || v === void 0 ? void 0 : v.tool);
            const n = (_d = numOr(v === null || v === void 0 ? void 0 : v.count)) !== null && _d !== void 0 ? _d : numOr(v === null || v === void 0 ? void 0 : v.n);
            if (name && n !== null) {
                out.push({ name: truncate(name, 32), n });
            }
        }
    }
    return out.sort((a, b) => b.n - a.n);
}
function normTotals(t) {
    var _a, _b;
    if (!t) {
        return null;
    }
    return {
        calls: (_a = numOr(t.calls)) !== null && _a !== void 0 ? _a : numOr(t.api_calls), input: numOr(t.input), output: numOr(t.output),
        cacheRead: numOr(t.cache_read), cacheWrite: numOr(t.cache_write), cost: numOr(t.cost_usd), tools: (_b = numOr(t.tools)) !== null && _b !== void 0 ? _b : numOr(t.tool_calls),
    };
}
function parseSnapshot(raw) {
    if (!isObj(raw)) {
        return null;
    }
    const sessions = new Map();
    if (isObj(raw.sessions)) {
        for (const [id, s] of Object.entries(raw.sessions)) {
            if (isObj(s)) {
                sessions.set(id, normSnapSession(s));
            }
        }
    }
    return { pid: numOr(raw.pid), writtenAt: toMs(raw.written_at), sessions };
}
/** The snapshot entry for a session id, following compression continuations (old id -> new id, bounded). */
function followContinuation(snap, sid) {
    var _a;
    let s = (_a = snap.sessions.get(sid)) !== null && _a !== void 0 ? _a : null;
    for (let i = 0; (s === null || s === void 0 ? void 0 : s.continuedTo) && i < 20; i++) {
        const next = snap.sessions.get(s.continuedTo);
        if (!next) {
            break;
        }
        s = next;
    }
    return s;
}
/** plan data older than this is "stale": no alerts, badge says stale (review M5) */
const PLAN_STALE_MS = 15 * 60e3;
const PLAN_NAMES = { anthropic: 'Claude', 'openai-codex': 'Codex' };
function parsePlan(raw) {
    var _a, _b;
    if (!isObj(raw)) {
        return null;
    }
    const windows = [];
    for (const w of Array.isArray(raw.windows) ? raw.windows : []) {
        const pct = numOr(w === null || w === void 0 ? void 0 : w.used_percent);
        if (!isObj(w) || pct === null || pct < 0) {
            continue;
        }
        windows.push({ label: truncate((_b = (_a = strOr(w.label)) !== null && _a !== void 0 ? _a : strOr(w.scope)) !== null && _b !== void 0 ? _b : 'window', 32), pct, resetAt: toMs(w.reset_at), scope: strOr(w.scope) });
    }
    // Hermes's extra lines, e.g. "Extra usage: 12.40 / 50.00 USD" (QA m4)
    const details = (Array.isArray(raw.details) ? raw.details : []).filter((x) => typeof x === 'string' && x.trim()).slice(0, 4).map((x) => truncate(x, 80));
    const provider = raw.provider === undefined ? 'anthropic' : raw.provider;
    if (typeof provider !== 'string' || !Object.prototype.hasOwnProperty.call(PLAN_NAMES, provider))
        return null;
    return { provider, fetchedAt: toMs(raw.fetched_at), windows: windows.slice(0, 6), unavailable: truncate(strOr(raw.unavailable_reason), 80), details };
}
/** Window length from Hermes's label/scope: 5 h for the "session" window, 7 d for weekly ones. */
function windowLengthMs(w) {
    var _a;
    const s = `${w.label} ${(_a = w.scope) !== null && _a !== void 0 ? _a : ''}`.toLowerCase();
    if (/five|5.?h|session/.test(s)) {
        return 5 * 3600e3;
    }
    if (/week|seven|7.?d/.test(s)) {
        return 7 * 24 * 3600e3;
    }
    return null;
}
/**
 * Linear pace: at the burn rate measured when the % was fetched, when would the window reach 100 %?
 * The rate and the projection both start at `fetchedAt` (the % is as of then, review M5); null = can't tell.
 */
function planPace(w, now, fetchedAt = null) {
    const len = windowLengthMs(w);
    if (!len || w.resetAt === null || w.pct <= 0 || w.resetAt <= now) {
        return null;
    }
    const ref = fetchedAt !== null && fetchedAt <= now ? fetchedAt : now;
    const elapsed = len - (w.resetAt - ref);
    if (elapsed <= 60e3 || elapsed > len) {
        return null;
    }
    const rate = w.pct / elapsed;
    if (w.pct >= 100) {
        return { onPace: false, hitAt: ref };
    }
    const hitAt = ref + (100 - w.pct) / rate;
    return hitAt >= w.resetAt ? { onPace: true, hitAt: null } : { onPace: false, hitAt: Math.round(hitAt) };
}
/** Where an even burn would be now: the elapsed fraction of the window (0..1), drawn as the bar's pace marker. */
function planMarker(w, now) {
    const len = windowLengthMs(w);
    if (!len || w.resetAt === null || w.resetAt <= now) {
        return null;
    }
    const f = (len - (w.resetAt - now)) / len;
    return f >= 0 && f <= 1 ? f : null;
}
function stalePlan(plan, now) {
    return plan.fetchedAt === null || plan.fetchedAt > now || now - plan.fetchedAt > PLAN_STALE_MS;
}
/** Plan data the dock may trust for alerts: windows not yet reset, fetched in the last 15 min. */
function livePlan(plan, now) {
    if (!plan || plan.unavailable || stalePlan(plan, now)) {
        return null;
    }
    return Object.assign(Object.assign({}, plan), { windows: plan.windows.filter(w => w.resetAt === null || w.resetAt > now) });
}
function planStatus(plan, now) {
    if (!plan) return 'missing';
    if (plan.unavailable || !plan.windows.length) return 'unavailable';
    if (stalePlan(plan, now)) return 'stale';
    return livePlan(plan, now).windows.length ? 'ok' : 'reset';
}
function planAlerts(plan) {
    var _a;
    const out = [];
    for (const w of (_a = plan === null || plan === void 0 ? void 0 : plan.windows) !== null && _a !== void 0 ? _a : []) {
        const lvl = w.pct >= 95 ? 95 : w.pct >= 90 ? 90 : w.pct >= 80 ? 80 : 0;
        if (lvl) {
            const provider = PLAN_NAMES[plan.provider];
            out.push({ level: lvl >= 90 ? 'crit' : 'warn', pct: w.pct,
                validUntil: Math.min(plan.fetchedAt + PLAN_STALE_MS, w.resetAt ?? Infinity),
                text: `${provider ? provider + ' plan · ' : ''}${w.label}: ${Math.round(w.pct)} % of plan used (\u2265 ${lvl} %)` });
        }
    }
    return out;
}
function buildAlerts(a) {
    const planRows = [];
    for (const plan of a.plans ?? [a.plan])
        planRows.push(...planAlerts(plan));
    const out = planRows.sort((a, b) => b.pct - a.pct)
        .map(({ level, text, validUntil }) => ({ level, text, validUntil }));
    if (a.contextPct !== null && a.contextPct >= 85) {
        out.push({ level: a.contextPct >= 95 ? 'crit' : 'warn', text: `Context ${Math.round(a.contextPct)} % full: compaction soon` });
    }
    const med = median(a.priorTurnCosts.filter(x => x > 0));
    if (a.turnCost !== null && med !== null && a.priorTurnCosts.length >= 3 && a.turnCost > 5 * med) {
        out.push({ level: 'warn', text: `Cost spike: this turn \u2248 $${a.turnCost.toFixed(2)} (> 5\u00d7 median $${med.toFixed(2)})` });
    }
    if (a.status === 'error') {
        out.push({ level: 'crit', text: 'Hermes reports an error state' });
    }
    if (a.lastError && a.now - a.lastError.at < 5 * 60e3) {
        const what = a.lastError.what === 'rate-limited' ? 'Rate limited' : a.lastError.what === 'overloaded' ? 'API overloaded' : 'API error';
        out.push({ level: a.lastError.what === 'api-error' ? 'warn' : 'crit', text: `${what} (${Math.round((a.now - a.lastError.at) / 1000)} s ago, retrying)` });
    }
    return out;
}
function modelLabel(model) {
    if (!model) {
        return null;
    }
    // major [-minor] (1-2 digits each; a date stamp is not a minor version): claude-sonnet-5 -> Sonnet 5,
    // claude-haiku-4-5-20251001 -> Haiku 4.5, claude-opus-6 -> Opus 6 (QA m2)
    const m = /claude-(opus|fable|sonnet|haiku)-(\d{1,2})(?:-(\d{1,2}))?(?!\d)/i.exec(model);
    if (m) {
        return `${m[1][0].toUpperCase()}${m[1].slice(1).toLowerCase()} ${m[2]}${m[3] !== undefined ? '.' + m[3] : ''}`;
    }
    return truncate(model, 24);
}
function modelFamily(model) {
    const m = /(opus|fable|sonnet|haiku)/i.exec(model !== null && model !== void 0 ? model : '');
    return m ? m[1].toLowerCase() : 'other';
}
/** "≈ N calls left": average prompt growth per call over the current session's recent calls. */
function callsLeft(prompts, max) {
    if (!max || prompts.length < 3) {
        return null;
    }
    const recent = prompts.slice(-10);
    const growth = (recent[recent.length - 1] - recent[0]) / (recent.length - 1);
    if (growth <= 0) {
        return null;
    }
    return Math.max(0, Math.floor((max - recent[recent.length - 1]) / growth));
}
function sumTokens(s) {
    return s.input + s.output + s.cacheRead + s.cacheWrite;
}
/** Plain JSON for the dock (sent over IPC, rendered with textContent only). */
function buildView(inp, o) {
    var _a, _b, _c, _d, _e, _f, _g, _h, _j, _k, _l, _m, _o, _p, _q, _r, _s, _t, _u, _v, _w, _x, _y, _z, _0, _1, _2, _3, _4, _5, _6, _7, _8, _9, _10, _11, _12, _13, _14, _15, _16, _17, _18, _19, _20, _21, _22, _23, _24, _25, _26, _27, _28, _29, _30, _31, _32, _33, _34, _35, _36, _37, _38, _39, _40, _41, _42, _43, _44, _45, _46, _47, _48, _49;
    const now = o.now;
    const sid = inp.sessionId;
    // M1: a snapshot is fresh while its writer process is alive (the plugin heartbeats every 30 s while
    // busy); the age rule applies only when there is no process list
    const snapFresh = !!inp.snapshot && (inp.snapshotPidAlive === true ? true : inp.snapshotPidAlive === false ? false
        : inp.snapshot.writtenAt !== null && now - inp.snapshot.writtenAt < o.pluginStaleSec * 1000);
    const snap = sid && inp.snapshot ? followContinuation(inp.snapshot, sid) : null;
    const ls = sid && inp.log ? (_a = inp.log.sessions.get(sid)) !== null && _a !== void 0 ? _a : null : null;
    const db = inp.db;
    const live = (_b = db === null || db === void 0 ? void 0 : db.live) !== null && _b !== void 0 ? _b : null;
    const lastCall = (ls === null || ls === void 0 ? void 0 : ls.calls.length) ? ls.calls[ls.calls.length - 1] : null;
    // ---- status / header
    let status = null;
    let statusProv = 'exact';
    if ((snap === null || snap === void 0 ? void 0 : snap.status) && snapFresh) {
        status = snap.status;
    }
    else if ((snap === null || snap === void 0 ? void 0 : snap.status) && snap.status === 'idle') {
        status = 'idle';
    }
    else if (ls) {
        statusProv = 'estimate';
        const turnOpen = ls.calls.length > ls.turnStart;
        const recent = now - ls.lastAt < 120e3;
        status = turnOpen && recent ? 'thinking' : 'idle';
    }
    const model = (_e = (_d = (_c = snap === null || snap === void 0 ? void 0 : snap.model) !== null && _c !== void 0 ? _c : lastCall === null || lastCall === void 0 ? void 0 : lastCall.model) !== null && _d !== void 0 ? _d : live === null || live === void 0 ? void 0 : live.model) !== null && _e !== void 0 ? _e : null;
    const children = (_f = db === null || db === void 0 ? void 0 : db.children) !== null && _f !== void 0 ? _f : [];
    const turnStartedAt = (_h = (_g = snap === null || snap === void 0 ? void 0 : snap.turn) === null || _g === void 0 ? void 0 : _g.startedAt) !== null && _h !== void 0 ? _h : (ls && ls.calls.length > ls.turnStart ? ls.calls[ls.turnStart].at - ((_j = ls.calls[ls.turnStart].latencyS) !== null && _j !== void 0 ? _j : 0) * 1000 : null);
    const header = {
        model: modelLabel(model), family: modelFamily(model),
        team: modelFamily(model) === 'fable' && (children.length > 0 || ((_k = snap === null || snap === void 0 ? void 0 : snap.subagents.length) !== null && _k !== void 0 ? _k : 0) > 0),
        title: truncate((_l = live === null || live === void 0 ? void 0 : live.title) !== null && _l !== void 0 ? _l : null, 60), status, statusProv,
        turnStartedAt: status && status !== 'idle' ? turnStartedAt : null,
    };
    // ---- activity (#4)
    let activity;
    if (snap && snapFresh) {
        const runningSubs = snap.subagents.filter(a => a.status === 'running').length;
        let text = 'Idle';
        if (snap.waiting) {
            text = snap.waiting.kind === 'approval' ? 'Waiting for your approval' : snap.waiting.kind === 'clarify' ? 'Waiting for your answer' : snap.waiting.kind === 'sudo' ? 'Waiting for a sudo password' : 'Waiting for you';
        }
        else if (snap.currentTool) {
            text = `Running ${snap.currentTool.name}${snap.currentTool.preview ? ': ' + snap.currentTool.preview : ''}`;
        }
        else if (runningSubs) {
            text = `${runningSubs} subagent${runningSubs > 1 ? 's' : ''} working`;
        }
        else if (snap.status === 'thinking') {
            text = 'Thinking';
        }
        else if (snap.status === 'compacting') {
            text = 'Compacting context';
        }
        else if (snap.status === 'error') {
            text = 'Error';
        }
        activity = {
            text, since: (_q = (_o = (_m = snap.waiting) === null || _m === void 0 ? void 0 : _m.since) !== null && _o !== void 0 ? _o : (_p = snap.currentTool) === null || _p === void 0 ? void 0 : _p.startedAt) !== null && _q !== void 0 ? _q : null, prov: 'exact',
            steps: snap.steps.map(s => ({ tool: s.tool, status: s.status, ms: s.ms })),
        };
    }
    else if (ls) {
        activity = {
            text: status === 'idle' ? 'Idle' : 'Working (from agent.log)', since: null, prov: 'estimate',
            steps: ls.steps.map(s => ({ tool: s.tool, status: s.status, ms: s.ms })),
        };
    }
    else {
        activity = { text: null, since: null, prov: 'estimate', steps: [] };
    }
    // ---- context
    let ctxUsed = null;
    let ctxMax = null;
    let ctxProv = 'exact';
    let breakdown = null;
    if ((snap === null || snap === void 0 ? void 0 : snap.context) && snap.context.used !== null) {
        ctxUsed = snap.context.used;
        ctxMax = snap.context.max;
        ctxProv = snap.context.estimated ? 'estimate' : 'exact';
        breakdown = snap.context.breakdown;
    }
    else if ((lastCall === null || lastCall === void 0 ? void 0 : lastCall.prompt) != null) {
        ctxUsed = lastCall.prompt;
        ctxProv = 'estimate';
    }
    if (ctxUsed !== null && !ctxMax) {
        // same-session compressor value only (another session's 200k aux model must not leak in, minor 13)
        ctxMax = (_r = ls === null || ls === void 0 ? void 0 : ls.contextLength) !== null && _r !== void 0 ? _r : o.contextMaxDefault;
    }
    if (!breakdown && (snap === null || snap === void 0 ? void 0 : snap.lastCall) && snap.lastCall.prompt !== null) {
        // tokens by category of the last call's prompt (snapshot): cache read / cache write / uncached
        const cr = (_s = snap.lastCall.cacheRead) !== null && _s !== void 0 ? _s : 0;
        const cw = (_t = snap.lastCall.cacheWrite) !== null && _t !== void 0 ? _t : 0;
        const unc = (_u = snap.lastCall.input) !== null && _u !== void 0 ? _u : Math.max(0, snap.lastCall.prompt - cr - cw);
        breakdown = [{ label: 'cached (read)', tokens: cr }, { label: 'cache write', tokens: cw }, { label: 'uncached input', tokens: unc }].filter(x => x.tokens > 0);
        if (!breakdown.length) {
            breakdown = null;
        }
    }
    const ctxPct = ctxUsed !== null && ctxMax ? Math.min(100, ctxUsed / ctxMax * 100) : null;
    // one source for "calls left" (QA m5): the snapshot's prompt history while it is fresh, else agent.log
    const prompts = snap && snapFresh && snap.context
        ? snap.promptHistory
        : ((_v = ls === null || ls === void 0 ? void 0 : ls.calls) !== null && _v !== void 0 ? _v : []).filter(c => c.prompt !== null).map(c => c.prompt);
    const context = {
        used: ctxUsed, max: ctxMax, pct: ctxPct, prov: ctxProv,
        compressions: (_w = snap === null || snap === void 0 ? void 0 : snap.compressions) !== null && _w !== void 0 ? _w : null,
        callsLeft: callsLeft(prompts, ctxMax), breakdown,
    };
    // ---- cache heartbeat
    const lastAt = (_0 = (_z = (_y = (_x = snap === null || snap === void 0 ? void 0 : snap.lastCall) === null || _x === void 0 ? void 0 : _x.at) !== null && _y !== void 0 ? _y : lastCall === null || lastCall === void 0 ? void 0 : lastCall.at) !== null && _z !== void 0 ? _z : live === null || live === void 0 ? void 0 : live.lastSeen) !== null && _0 !== void 0 ? _0 : null;
    const priceModel = priceFor(model);
    const sessHit = live && (live.input + live.cacheRead + live.cacheWrite) > 0 ? live.cacheRead / (live.input + live.cacheRead + live.cacheWrite) * 100 : null;
    const lastHit = (_1 = lastCall === null || lastCall === void 0 ? void 0 : lastCall.hitPct) !== null && _1 !== void 0 ? _1 : ((snap === null || snap === void 0 ? void 0 : snap.lastCall) && snap.lastCall.prompt ? ((_2 = snap.lastCall.cacheRead) !== null && _2 !== void 0 ? _2 : 0) / snap.lastCall.prompt * 100 : null);
    const cache = {
        lastCallAt: lastAt, ttlSec: o.cacheTtlSec,
        expiresAt: lastAt !== null ? lastAt + o.cacheTtlSec * 1000 : null,
        hitSession: sessHit, hitLast: lastHit,
        recost: priceModel && ctxUsed !== null ? ctxUsed * (priceModel.cacheWrite - priceModel.cacheRead) / 1e6 : null,
    };
    // ---- plan
    const plans = inp.plans ?? (inp.plan ? [inp.plan] : []);
    const plan = plans[0] ?? null;
    const planStale = !!plan && stalePlan(plan, now);
    const planSource = plans.length ? Object.entries(PLAN_NAMES)
        .map(([id, name]) => name + ' ' + planStatus(plans.find(p => p.provider === id), now))
        .join(' / ') : (inp.planError ?? 'n/a');
    const planView = plan ? {
        fetchedAt: plan.fetchedAt, unavailable: plan.unavailable, stale: planStale, details: (_3 = plan.details) !== null && _3 !== void 0 ? _3 : [],
        windows: plan.windows.map(w => {
            // M5: a window whose reset time has passed shows greyed "reset — waiting for refresh"
            const expired = w.resetAt !== null && w.resetAt <= now;
            return {
                label: w.label, pct: w.pct, resetAt: w.resetAt, expired,
                pace: expired || planStale ? null : planPace(w, now, plan.fetchedAt),
                marker: expired ? null : planMarker(w, now),
            };
        }),
    } : null;
    // ---- this turn
    let turn = null;
    const turnCalls = ls ? ls.calls.slice(ls.turnStart) : [];
    const recentCalls = ls ? ls.calls.slice(-20) : [];
    const latencies = recentCalls.filter(c => c.latencyS !== null).map(c => c.latencyS);
    const tpsList = recentCalls.filter(c => c.latencyS && c.output !== null).map(c => c.output / c.latencyS);
    if ((snap === null || snap === void 0 ? void 0 : snap.turn) && (snapFresh || snap.status === 'idle')) {
        const t = snap.turn;
        // "input" = prompt tokens (uncached + cache read + cache write) on both paths (review minor 3)
        const prompt = t.input !== null ? t.input + ((_4 = t.cacheRead) !== null && _4 !== void 0 ? _4 : 0) + ((_5 = t.cacheWrite) !== null && _5 !== void 0 ? _5 : 0) : null;
        turn = {
            calls: t.calls, input: prompt, output: t.output, cacheRead: t.cacheRead, cacheWrite: t.cacheWrite,
            cost: (_6 = t.cost) !== null && _6 !== void 0 ? _6 : (t.input !== null && t.output !== null ? costOf(model, { input: t.input, output: t.output, cacheRead: (_7 = t.cacheRead) !== null && _7 !== void 0 ? _7 : 0, cacheWrite: (_8 = t.cacheWrite) !== null && _8 !== void 0 ? _8 : 0 }) : null),
            prov: 'exact',
        };
    }
    else if (ls) {
        const tc = turnCalls;
        let cost = 0;
        let output = 0;
        let prompt = 0;
        for (const c of tc) {
            const k = callCost(c);
            cost = k === null || cost === null ? null : cost + k;
            output += (_9 = c.output) !== null && _9 !== void 0 ? _9 : 0;
            prompt += (_10 = c.prompt) !== null && _10 !== void 0 ? _10 : 0;
        }
        turn = { calls: tc.length, input: prompt, output, cacheRead: null, cacheWrite: null, cost: tc.length ? cost : null, prov: 'estimate' };
    }
    if (turn) {
        // generation speed: output / (latency - TTFB) when the plugin measured TTFB, else output / latency
        // from agent.log, which includes the time to first byte (review minor 4)
        const lc = snap === null || snap === void 0 ? void 0 : snap.lastCall;
        const gen = lc && lc.output !== null && lc.latencyMs !== null && lc.ttfbMs !== null && lc.latencyMs - lc.ttfbMs > 50
            ? lc.output / ((lc.latencyMs - lc.ttfbMs) / 1000) : null;
        turn.tps = gen !== null && gen !== void 0 ? gen : (tpsList.length ? tpsList[tpsList.length - 1] : null);
        turn.tpsGen = gen !== null;
        turn.latencies = latencies;
        turn.ttfbMs = (_11 = lc === null || lc === void 0 ? void 0 : lc.ttfbMs) !== null && _11 !== void 0 ? _11 : null;
    }
    // ---- session totals
    let session = null;
    if (live) {
        const subCost = children.reduce((a, c) => { var _a; return a + ((_a = c.cost) !== null && _a !== void 0 ? _a : 0); }, 0);
        const p = priceFor(live.model);
        // background/aux spend grouped by task (one line per task, not per model: QA nit 4)
        const byTask = new Map();
        for (const t of ((_12 = db === null || db === void 0 ? void 0 : db.tasks) !== null && _12 !== void 0 ? _12 : []).filter(x => x.task)) {
            const g = (_13 = byTask.get(t.task)) !== null && _13 !== void 0 ? _13 : { task: t.task, cost: 0, calls: 0 };
            g.cost = g.cost === null || t.cost === null ? ((_14 = g.cost) !== null && _14 !== void 0 ? _14 : 0) + ((_15 = t.cost) !== null && _15 !== void 0 ? _15 : 0) : g.cost + t.cost;
            g.calls += t.calls;
            byTask.set(t.task, g);
        }
        const bg = [...byTask.values()];
        session = {
            cost: live.cost, subCost,
            tokens: { uncached: live.input, cacheWrite: live.cacheWrite, cacheRead: live.cacheRead, output: live.output },
            total: sumTokens(live),
            savings: p ? live.cacheRead * (p.input - p.cacheRead) / 1e6 : null,
            tools: live.tools, calls: live.calls,
            background: bg.length ? { cost: bg.reduce((a, t) => { var _a; return a + ((_a = t.cost) !== null && _a !== void 0 ? _a : 0); }, 0), tasks: bg.map(t => ({ task: truncate(t.task, 24), cost: t.cost, calls: t.calls })) } : null,
            continuations: Math.max(0, ((_17 = (_16 = db === null || db === void 0 ? void 0 : db.chain) === null || _16 === void 0 ? void 0 : _16.length) !== null && _17 !== void 0 ? _17 : 1) - 1),
        };
    }
    // ---- R10 agent tree: main agent row + one row per subagent (plugin snapshot first, state.db fallback)
    const sessTok = (x) => x ? { input: x.input, output: x.output, cacheRead: x.cacheRead, cacheWrite: x.cacheWrite } : null;
    const spark = (l) => { var _a; return ((_a = l === null || l === void 0 ? void 0 : l.calls) !== null && _a !== void 0 ? _a : []).slice(-20).map(c => { var _a; return (_a = c.output) !== null && _a !== void 0 ? _a : 0; }); };
    const logStatus = (l) => {
        if (!l) {
            return null;
        }
        return l.calls.length > l.turnStart && now - l.lastAt < 120e3 ? 'thinking' : 'idle';
    };
    const snapTotals = (_18 = snap === null || snap === void 0 ? void 0 : snap.totals) !== null && _18 !== void 0 ? _18 : null;
    const mainTokens = live
        ? { input: live.input, output: live.output, cacheRead: live.cacheRead, cacheWrite: live.cacheWrite }
        : sessTok(snapTotals);
    const mainRow = sid ? {
        id: sid, kind: 'main',
        role: (_19 = snap === null || snap === void 0 ? void 0 : snap.role) !== null && _19 !== void 0 ? _19 : (header.team ? 'administrator' : 'main agent'),
        goal: truncate((_20 = live === null || live === void 0 ? void 0 : live.title) !== null && _20 !== void 0 ? _20 : null, 80),
        model: modelLabel(model), family: modelFamily(model),
        status, prov: statusProv,
        tool: snap && snapFresh && snap.currentTool ? { name: snap.currentTool.name, preview: snap.currentTool.preview, since: snap.currentTool.startedAt } : null,
        waiting: snap && snapFresh && snap.waiting ? snap.waiting : null,
        steps: activity.steps,
        turn: turn ? { input: turn.input, output: turn.output, cacheRead: turn.cacheRead, cacheWrite: turn.cacheWrite, cost: turn.cost, prov: turn.prov } : null,
        tokens: mainTokens,
        cost: (_22 = (_21 = live === null || live === void 0 ? void 0 : live.cost) !== null && _21 !== void 0 ? _21 : snapTotals === null || snapTotals === void 0 ? void 0 : snapTotals.cost) !== null && _22 !== void 0 ? _22 : null,
        calls: (_24 = (_23 = live === null || live === void 0 ? void 0 : live.calls) !== null && _23 !== void 0 ? _23 : snapTotals === null || snapTotals === void 0 ? void 0 : snapTotals.calls) !== null && _24 !== void 0 ? _24 : null,
        tools: (_26 = (_25 = live === null || live === void 0 ? void 0 : live.tools) !== null && _25 !== void 0 ? _25 : snapTotals === null || snapTotals === void 0 ? void 0 : snapTotals.tools) !== null && _26 !== void 0 ? _26 : null,
        ms: (live === null || live === void 0 ? void 0 : live.startedAt) != null ? now - live.startedAt : ((snap === null || snap === void 0 ? void 0 : snap.startedAt) != null ? now - snap.startedAt : null),
        ctxPct, spark: spark(ls),
        procs: procsFor(sid, db === null || db === void 0 ? void 0 : db.chain),
        background: (snap === null || snap === void 0 ? void 0 : snap.background) && snap.background.calls ? snap.background : null,
    } : null;
    function procsFor(id, also) {
        var _a;
        const set = new Set([id, ...(also !== null && also !== void 0 ? also : [])]);
        return ((_a = inp.bgProcs) !== null && _a !== void 0 ? _a : []).filter(p => set.has(p.sessionId) && p.alive !== false).slice(0, 6)
            .map(p => ({ name: p.name, startedAt: p.startedAt, alive: p.alive }));
    }
    const ids = [];
    const addId = (id) => {
        if (id && id !== sid && !ids.includes(id)) {
            ids.push(id);
        }
    };
    const parentIds = new Set([sid, ...((_27 = db === null || db === void 0 ? void 0 : db.chain) !== null && _27 !== void 0 ? _27 : []), snap === null || snap === void 0 ? void 0 : snap.continuedFrom].filter(Boolean));
    if (inp.snapshot && sid) {
        for (const [id, s] of inp.snapshot.sessions) {
            if (s.parentSessionId && parentIds.has(s.parentSessionId) && !s.continuedTo) {
                addId(id);
            }
        }
    }
    for (const a of (_28 = snap === null || snap === void 0 ? void 0 : snap.subagents) !== null && _28 !== void 0 ? _28 : []) {
        addId(a.id);
    }
    for (const c of children) {
        addId(c.id);
    }
    let earlier = 0;
    const subRows = [];
    ids.forEach(id => {
        var _a, _b, _c, _d, _e, _f, _g, _h, _j, _k, _l, _m, _o, _p, _q, _r, _s, _t, _u, _v, _w, _x, _y, _z, _0, _1, _2, _3, _4, _5, _6, _7, _8, _9, _10, _11, _12, _13;
        const sc = (_b = (_a = inp.snapshot) === null || _a === void 0 ? void 0 : _a.sessions.get(id)) !== null && _b !== void 0 ? _b : null;
        const sa = (_c = snap === null || snap === void 0 ? void 0 : snap.subagents.find(x => x.id === id)) !== null && _c !== void 0 ? _c : null;
        const dc = (_d = children.find(x => x.id === id)) !== null && _d !== void 0 ? _d : null;
        const lg = (_f = (_e = inp.log) === null || _e === void 0 ? void 0 : _e.sessions.get(id)) !== null && _f !== void 0 ? _f : null;
        let st = null;
        let prov = 'exact';
        if ((sc === null || sc === void 0 ? void 0 : sc.status) && snapFresh) {
            st = sc.status;
        }
        else if ((sa === null || sa === void 0 ? void 0 : sa.status) && snapFresh) {
            st = sa.status;
        }
        else if (dc) {
            prov = 'estimate';
            st = dc.endedAt === null && dc.lastSeen !== null && now - dc.lastSeen < 90e3 ? 'running' : (logStatus(lg) === 'thinking' ? 'running' : 'done');
        }
        else if (sa === null || sa === void 0 ? void 0 : sa.status) {
            st = sa.status;
        }
        else {
            prov = 'estimate';
            st = logStatus(lg) === 'thinking' ? 'running' : 'done';
        }
        const active = st !== null && !['done', 'idle', 'completed', 'ok', 'error', 'failed', 'interrupted'].includes(st);
        const startedAt = (_j = (_h = (_g = sc === null || sc === void 0 ? void 0 : sc.startedAt) !== null && _g !== void 0 ? _g : sa === null || sa === void 0 ? void 0 : sa.startedAt) !== null && _h !== void 0 ? _h : dc === null || dc === void 0 ? void 0 : dc.startedAt) !== null && _j !== void 0 ? _j : null;
        const endAt = active ? null : ((sa === null || sa === void 0 ? void 0 : sa.startedAt) != null && sa.ms != null ? sa.startedAt + sa.ms : (_m = (_l = (_k = dc === null || dc === void 0 ? void 0 : dc.endedAt) !== null && _k !== void 0 ? _k : dc === null || dc === void 0 ? void 0 : dc.lastSeen) !== null && _l !== void 0 ? _l : lg === null || lg === void 0 ? void 0 : lg.lastAt) !== null && _m !== void 0 ? _m : null);
        if (!active && endAt !== null && now - endAt > 60e3) {
            earlier++;
            return;
        }
        const tok = (_q = (_p = sessTok((_o = sc === null || sc === void 0 ? void 0 : sc.totals) !== null && _o !== void 0 ? _o : null)) !== null && _p !== void 0 ? _p : (dc ? { input: dc.input, output: dc.output, cacheRead: dc.cacheRead, cacheWrite: dc.cacheWrite } : null)) !== null && _q !== void 0 ? _q : (sa ? { input: sa.input, output: sa.output, cacheRead: sa.cacheRead, cacheWrite: sa.cacheWrite } : null);
        const role = (_s = (_r = sc === null || sc === void 0 ? void 0 : sc.role) !== null && _r !== void 0 ? _r : sa === null || sa === void 0 ? void 0 : sa.role) !== null && _s !== void 0 ? _s : null;
        const smodel = (_v = (_u = (_t = sc === null || sc === void 0 ? void 0 : sc.model) !== null && _t !== void 0 ? _t : sa === null || sa === void 0 ? void 0 : sa.model) !== null && _u !== void 0 ? _u : dc === null || dc === void 0 ? void 0 : dc.model) !== null && _v !== void 0 ? _v : ((lg === null || lg === void 0 ? void 0 : lg.calls.length) ? lg.calls[lg.calls.length - 1].model : null);
        subRows.push({
            id, kind: 'sub',
            // Hermes's internal "leaf" role means nothing to the reader (QA nit 6); the goal says what it does.
            // No delegation-goal fallback by index: it attached the wrong goal (review minor 15).
            role: role && role !== 'leaf' ? role : 'subagent',
            goal: (sc === null || sc === void 0 ? void 0 : sc.goal) || (sa === null || sa === void 0 ? void 0 : sa.goal) || truncate((_w = dc === null || dc === void 0 ? void 0 : dc.title) !== null && _w !== void 0 ? _w : null, 80),
            model: modelLabel(smodel), family: modelFamily(smodel),
            status: st, prov, active, fading: !active,
            tool: sc && snapFresh && sc.currentTool ? { name: sc.currentTool.name, preview: sc.currentTool.preview, since: sc.currentTool.startedAt } : null,
            waiting: sc && snapFresh && sc.waiting ? sc.waiting : null,
            procs: procsFor(id),
            steps: (sc === null || sc === void 0 ? void 0 : sc.steps.length) ? sc.steps : ((_x = lg === null || lg === void 0 ? void 0 : lg.steps) !== null && _x !== void 0 ? _x : []).map(s => ({ tool: s.tool, status: s.status, ms: s.ms })),
            tokens: tok,
            cost: (_1 = (_0 = (_z = (_y = sc === null || sc === void 0 ? void 0 : sc.totals) === null || _y === void 0 ? void 0 : _y.cost) !== null && _z !== void 0 ? _z : dc === null || dc === void 0 ? void 0 : dc.cost) !== null && _0 !== void 0 ? _0 : sa === null || sa === void 0 ? void 0 : sa.cost) !== null && _1 !== void 0 ? _1 : null,
            calls: (_4 = (_3 = (_2 = sc === null || sc === void 0 ? void 0 : sc.totals) === null || _2 === void 0 ? void 0 : _2.calls) !== null && _3 !== void 0 ? _3 : dc === null || dc === void 0 ? void 0 : dc.calls) !== null && _4 !== void 0 ? _4 : (lg ? lg.calls.length : null),
            tools: (_8 = (_7 = (_6 = (_5 = sc === null || sc === void 0 ? void 0 : sc.totals) === null || _5 === void 0 ? void 0 : _5.tools) !== null && _6 !== void 0 ? _6 : dc === null || dc === void 0 ? void 0 : dc.tools) !== null && _7 !== void 0 ? _7 : sa === null || sa === void 0 ? void 0 : sa.tools) !== null && _8 !== void 0 ? _8 : null,
            toolsByName: ((_9 = sc === null || sc === void 0 ? void 0 : sc.toolsByName) !== null && _9 !== void 0 ? _9 : []).slice(0, 5),
            ms: (_10 = sa === null || sa === void 0 ? void 0 : sa.ms) !== null && _10 !== void 0 ? _10 : (startedAt !== null ? (endAt !== null && endAt !== void 0 ? endAt : now) - startedAt : null),
            ctxPct: (_12 = (_11 = sc === null || sc === void 0 ? void 0 : sc.context) === null || _11 === void 0 ? void 0 : _11.pct) !== null && _12 !== void 0 ? _12 : (((_13 = sc === null || sc === void 0 ? void 0 : sc.context) === null || _13 === void 0 ? void 0 : _13.used) != null && sc.context.max ? sc.context.used / sc.context.max * 100 : null),
            spark: spark(lg),
        });
    });
    const agents = { main: mainRow, subs: subRows.slice(0, 16), earlier };
    // ---- totals strip: all agents of this session
    const tokSum = (t) => { var _a, _b, _c, _d; return t ? ((_a = t.input) !== null && _a !== void 0 ? _a : 0) + ((_b = t.output) !== null && _b !== void 0 ? _b : 0) + ((_c = t.cacheRead) !== null && _c !== void 0 ? _c : 0) + ((_d = t.cacheWrite) !== null && _d !== void 0 ? _d : 0) : 0; };
    const allChildrenTok = children.reduce((acc, c) => acc + sumTokens(c), 0);
    const totals = {
        tokens: (mainTokens ? tokSum(mainTokens) : 0) + (children.length ? allChildrenTok : subRows.reduce((acc, r) => acc + tokSum(r.tokens), 0)),
        cost: (live === null || live === void 0 ? void 0 : live.cost) != null || children.length
            ? ((_29 = live === null || live === void 0 ? void 0 : live.cost) !== null && _29 !== void 0 ? _29 : 0) + children.reduce((acc, c) => { var _a; return acc + ((_a = c.cost) !== null && _a !== void 0 ? _a : 0); }, 0)
            : ((mainRow === null || mainRow === void 0 ? void 0 : mainRow.cost) != null ? mainRow.cost + subRows.reduce((acc, r) => { var _a; return acc + ((_a = r.cost) !== null && _a !== void 0 ? _a : 0); }, 0) : null),
        calls: ((_30 = mainRow === null || mainRow === void 0 ? void 0 : mainRow.calls) !== null && _30 !== void 0 ? _30 : 0) + (children.length ? children.reduce((acc, c) => acc + c.calls, 0) : subRows.reduce((acc, r) => { var _a; return acc + ((_a = r.calls) !== null && _a !== void 0 ? _a : 0); }, 0)),
        active: (status && status !== 'idle' ? 1 : 0) + subRows.filter(r => r.active).length,
        agents: 1 + Math.max(ids.length, children.length),
    };
    // ---- comprehensive datapoints (main session)
    const sessCalls = (_31 = ls === null || ls === void 0 ? void 0 : ls.calls) !== null && _31 !== void 0 ? _31 : [];
    const lat = sessCalls.filter(c => c.latencyS !== null).map(c => c.latencyS);
    const stats = {
        calls: (_33 = (_32 = live === null || live === void 0 ? void 0 : live.calls) !== null && _32 !== void 0 ? _32 : snapTotals === null || snapTotals === void 0 ? void 0 : snapTotals.calls) !== null && _33 !== void 0 ? _33 : (sessCalls.length || null),
        avgLatencyS: lat.length ? lat.reduce((x, y) => x + y, 0) / lat.length : null,
        ttfbMs: (_35 = (_34 = snap === null || snap === void 0 ? void 0 : snap.lastCall) === null || _34 === void 0 ? void 0 : _34.ttfbMs) !== null && _35 !== void 0 ? _35 : null,
        tps: (_36 = turn === null || turn === void 0 ? void 0 : turn.tps) !== null && _36 !== void 0 ? _36 : null,
        hitPct: sessHit,
        compressions: (_37 = snap === null || snap === void 0 ? void 0 : snap.compressions) !== null && _37 !== void 0 ? _37 : null,
        toolsByName: ((snap === null || snap === void 0 ? void 0 : snap.toolsByName.length) ? snap.toolsByName : (_38 = db === null || db === void 0 ? void 0 : db.toolsByName) !== null && _38 !== void 0 ? _38 : []).slice(0, 5),
        toolsProv: 'exact',
        background: (_39 = session === null || session === void 0 ? void 0 : session.background) !== null && _39 !== void 0 ? _39 : null,
        turns: (_41 = (_40 = snap === null || snap === void 0 ? void 0 : snap.turns) !== null && _40 !== void 0 ? _40 : db === null || db === void 0 ? void 0 : db.turns) !== null && _41 !== void 0 ? _41 : (ls ? ls.turns.length : null),
        elapsedMs: (_42 = mainRow === null || mainRow === void 0 ? void 0 : mainRow.ms) !== null && _42 !== void 0 ? _42 : null,
    };
    // ---- alerts (X1)
    const priorTurnCosts = ((_43 = ls === null || ls === void 0 ? void 0 : ls.turns) !== null && _43 !== void 0 ? _43 : []).map(t => t.cost).filter((x) => x !== null);
    const alerts = buildAlerts({
        // M5: no plan alerts from data older than 15 min or from windows that already reset
        plans: plans.map(p => livePlan(p, now)), contextPct: ctxPct, turnCost: (_44 = turn === null || turn === void 0 ? void 0 : turn.cost) !== null && _44 !== void 0 ? _44 : null, priorTurnCosts,
        status, lastError: (_45 = ls === null || ls === void 0 ? void 0 : ls.lastError) !== null && _45 !== void 0 ? _45 : null, now,
    });
    // ---- history
    let history = null;
    if (o.page === 'history' && inp.history) {
        history = buildHistory(inp.history, inp.blocks, now);
    }
    return {
        v: 1, at: now, page: o.page,
        who: { id: sid, short: sid ? sid.slice(-6) : null, matchedBy: inp.matchedBy },
        sources: {
            plugin: inp.snapshot ? (snapFresh ? 'ok' : 'stale') : ((_46 = inp.snapshotError) !== null && _46 !== void 0 ? _46 : 'n/a'),
            plan: planSource,
            db: inp.dbBusy ? 'db busy' : inp.db ? 'ok' : ((_48 = inp.dbError) !== null && _48 !== void 0 ? _48 : 'n/a'),
            log: inp.log && !inp.logError ? 'ok' : ((_49 = inp.logError) !== null && _49 !== void 0 ? _49 : 'n/a'),
        },
        header, activity, context, cache, plan: planView, turn, session,
        agents, totals, stats,
        alerts, history,
    };
}
function localDay(t) {
    const d = new Date(t);
    return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}
/** The local calendar date `daysAgo` days before `now` (calendar stepping: no DST skips/duplicates, QA nit 7). */
function dayBack(now, daysAgo) {
    const d = new Date(now);
    return localDay(new Date(d.getFullYear(), d.getMonth(), d.getDate() - daysAgo, 12).getTime());
}
function buildHistory(h, blocks, now) {
    var _a, _b;
    const byDay = new Map(h.days.map(d => [d.d, d]));
    const today = dayBack(now, 0);
    const yesterday = dayBack(now, 1);
    const sumRange = (fromDaysAgo, toDaysAgo) => {
        var _a, _b, _c;
        let cost = 0, tokens = 0, sessions = 0, calls = 0, unpriced = 0, estOut = 0;
        for (let i = fromDaysAgo; i < toDaysAgo; i++) {
            const d = byDay.get(dayBack(now, i));
            if (d) {
                cost += d.cost;
                tokens += d.tokens;
                sessions += d.sessions;
                calls += (_a = d.calls) !== null && _a !== void 0 ? _a : 0;
                unpriced += (_b = d.unpriced) !== null && _b !== void 0 ? _b : 0;
                estOut += (_c = d.estOut) !== null && _c !== void 0 ? _c : 0;
            }
        }
        return { cost, tokens, sessions, calls, unpriced, estOut };
    };
    // 12-week heatmap: one column per calendar week (Monday first), one row per weekday, ending today
    const weekday = (new Date(now).getDay() + 6) % 7; // Mon = 0
    const heat = [];
    const cells = 11 * 7 + weekday + 1;
    for (let k = 0; k < cells; k++) {
        const d = dayBack(now, cells - 1 - k);
        heat.push({ d, cost: (_b = (_a = byDay.get(d)) === null || _a === void 0 ? void 0 : _a.cost) !== null && _b !== void 0 ? _b : 0, col: Math.floor(k / 7), row: k % 7 });
    }
    // per-model stacked bars, last 14 days (Sonnet / Haiku: Claude Code sessions, QA n7)
    const families = ['opus', 'fable', 'sonnet', 'haiku', 'other'];
    const models = [];
    for (let i = 13; i >= 0; i--) {
        const d = dayBack(now, i);
        const by = { opus: 0, fable: 0, sonnet: 0, haiku: 0, other: 0 };
        for (const m of h.models) {
            if (m.d === d) {
                const f = modelFamily(m.model);
                by[families.includes(f) ? f : 'other'] += m.cost;
            }
        }
        models.push({ d, by });
    }
    const week = sumRange(0, 7);
    const weekSub = [...Array(7).keys()].reduce((a, i) => { var _a, _b; return a + ((_b = (_a = byDay.get(dayBack(now, i))) === null || _a === void 0 ? void 0 : _a.subCost) !== null && _b !== void 0 ? _b : 0); }, 0);
    return {
        today: Object.assign(Object.assign({}, sumRange(0, 1)), { d: today }),
        yesterday: Object.assign(Object.assign({}, sumRange(1, 2)), { d: yesterday }),
        week, lastWeek: sumRange(7, 14),
        heat, models,
        blocks: blocks.slice(-12),
        top: h.top.slice(0, 5).map((t, i) => {
            var _a, _b, _c, _d, _e, _f;
            return ({
                title: truncate((_a = t.title) !== null && _a !== void 0 ? _a : t.id, 48), cost: t.cost, segments: (_b = t.segments) !== null && _b !== void 0 ? _b : 1,
                // X4: source label (Hermes / VS Code / CLI / Desktop) and the index into the Hermes top list for
                // click-to-copy (null = not copyable); a plain Hermes list keeps its own index
                src: (_c = t.src) !== null && _c !== void 0 ? _c : null, copy: t.copy === undefined ? i : t.copy,
                // X4: calls / unpriced calls / calls with estimated output (Claude Code rows; Hermes rows: 0)
                calls: (_d = t.calls) !== null && _d !== void 0 ? _d : 0, unpriced: (_e = t.unpriced) !== null && _e !== void 0 ? _e : 0, estOut: (_f = t.estOut) !== null && _f !== void 0 ? _f : 0,
            });
        }),
        savings: h.savings,
        subShare: week.cost > 0 ? weekSub / week.cost * 100 : null,
    };
}
/** Remember the peak five-hour % per window (keyed by its reset time) for the History page. */
function updateBlocks(blocks, plan) {
    var _a;
    let changed = false;
    const out = [...blocks];
    for (const w of (_a = plan === null || plan === void 0 ? void 0 : plan.windows) !== null && _a !== void 0 ? _a : []) {
        if (windowLengthMs(w) !== 5 * 3600e3 || w.resetAt === null) {
            continue;
        }
        // reset times jitter by a few seconds between fetches: same window if within 10 min
        const b = out.find(x => Math.abs(x.resetAt - w.resetAt) < 10 * 60e3);
        if (b) {
            if (w.pct > b.peak) {
                b.peak = w.pct;
                changed = true;
            }
        }
        else {
            out.push({ resetAt: w.resetAt, peak: w.pct });
            changed = true;
        }
    }
    out.sort((a, b) => a.resetAt - b.resetAt);
    return { blocks: out.slice(-48), changed };
}
/**
 * Which Hermes session belongs to this island. Habby's "Habby pid" is the island's own Hermes child here
 * (AgentLiveRaw.terminalPid): that pid itself or any descendant (the TUI gateway) is "this island's" session
 * (matchedBy 'habby-child', kept for the ported tests). Otherwise Habby's resolveSession with the island pid
 * (children of the island = other terminals it spawned), then newest live / unverified.
 */
function resolveIslandSession(entries, procs, terminalPid, islandPid) {
    if (terminalPid !== null) {
        const mine = procs ? descendants(procs, terminalPid) : new Set();
        mine.add(terminalPid);
        const own = entries.filter(e => mine.has(e.pid))
            .sort((a, b) => { var _a, _b; return (a.surface === 'tui' ? 0 : 1) - (b.surface === 'tui' ? 0 : 1) || ((_a = b.startedAt) !== null && _a !== void 0 ? _a : 0) - ((_b = a.startedAt) !== null && _b !== void 0 ? _b : 0); });
        if (own[0]) {
            return { entry: own[0], matchedBy: 'habby-child' };
        }
        if (procs) {
            // The island's Hermes TUI usually runs its agent inside the Hermes gateway (no pid link to the
            // terminal): the newest live 'gateway:local' session is the best guess for "this island's".
            const alive = new Set(procs.map(p => p.pid));
            const local = entries.filter(e => e.surface === 'gateway:local' && alive.has(e.pid))
                .sort((a, b) => { var _a, _b; return ((_a = b.startedAt) !== null && _a !== void 0 ? _a : 0) - ((_b = a.startedAt) !== null && _b !== void 0 ? _b : 0); });
            if (local[0]) {
                return { entry: local[0], matchedBy: 'gateway-local' };
            }
        }
    }
    return resolveSession(entries, procs, islandPid);
}
/**
 * The id state.db and the plugin snapshot use for an active_sessions entry: session_id, unless only its
 * metadata.chat_id is known to a snapshot, or it is a local gateway session (routing key ends in chat_id).
 */
function canonicalSessionId(entry, snaps) {
    const chat = entry.chatId;
    if (!chat || chat === entry.sessionId) {
        return entry.sessionId;
    }
    if (snaps.some(s => s === null || s === void 0 ? void 0 : s.sessions.has(entry.sessionId))) {
        return entry.sessionId;
    }
    if (snaps.some(s => s === null || s === void 0 ? void 0 : s.sessions.has(chat))) {
        return chat;
    }
    return entry.platform === 'local' && entry.sessionId.endsWith(':' + chat) ? chat : entry.sessionId;
}
/**
 * No active_sessions match: the most recently updated top-level session (not a subagent) in the newest
 * snapshot files of live Hermes processes. Habby's db-newest, from plugin data instead of state.db.
 */
function newestSnapshotSession(files, alive) {
    var _a, _b;
    let best = null;
    const live = files.filter(f => alive ? alive.has(f.pid) : f.alive).sort((a, b) => { var _a, _b; return ((_a = b.mtimeMs) !== null && _a !== void 0 ? _a : 0) - ((_b = a.mtimeMs) !== null && _b !== void 0 ? _b : 0); }).slice(0, 32);
    for (const f of live) {
        const sessions = isObj(f.data) && isObj(f.data.sessions) ? f.data.sessions : null;
        for (const [id, s] of Object.entries(sessions !== null && sessions !== void 0 ? sessions : {})) {
            if (!isObj(s) || s.platform === 'subagent' || strOr(s.parent_session_id) || strOr(s.continued_to)) {
                continue;
            }
            const at = (_b = (_a = toMs(s.updated_at)) !== null && _a !== void 0 ? _a : toMs(s.first_seen)) !== null && _b !== void 0 ? _b : 0;
            if (!best || at > best.at) {
                best = { sessionId: id, pid: f.pid, at };
            }
        }
    }
    return best && { sessionId: best.sessionId, pid: best.pid };
}
/**
 * Session resolution + plugin files (Habby metrics-reader.ts readSessionAndPlugin) over AgentLiveRaw. Rust
 * already listed and parsed every snapshot-<pid>.json (newest mtime first); the choice is made here.
 * Habby's db-newest fallback is not available (agent_live_raw returns state.db rows only for a requested
 * session id); instead, no active_sessions entry = the newest top-level session in a live snapshot
 * ('snapshot-newest'), and the feed re-requests state.db for it.
 */
function readSessionAndPlugin(raw) {
    var _a, _b, _c, _d;
    const entries = parseActiveSessions(raw.activeSessions);
    const procs = Array.isArray(raw.procs) ? raw.procs : null;
    const resolved = resolveIslandSession(entries, procs, typeof raw.terminalPid === 'number' ? raw.terminalPid : null, raw.islandPid);
    const entry = resolved.entry;
    let matchedBy = resolved.matchedBy;
    const alive = procs ? new Set(procs.map(p => p.pid)) : null;
    const files = (Array.isArray(raw.snapshots) ? raw.snapshots : []).filter(f => isObj(f) && typeof f.pid === 'number');
    let sessionId = null;
    if (entry) {
        const known = files.filter(f => !alive || alive.has(f.pid)).slice(0, 32).map(f => parseSnapshot(f.data));
        sessionId = canonicalSessionId(entry, known);
    }
    else {
        const newest = newestSnapshotSession(files, alive);
        if (newest) {
            sessionId = newest.sessionId;
            matchedBy = 'snapshot-newest';
        }
    }
    let snapshot = null;
    let snapshotPid = null;
    if (entry) {
        const f = files.find(x => x.pid === entry.pid);
        snapshot = f ? parseSnapshot(f.data) : null;
        snapshotPid = snapshot && f ? f.pid : null;
    }
    if (!snapshot && sessionId) {
        // fallback: the newest snapshot files (by mtime) of LIVE processes that know this session id (minor 9)
        let best = null;
        const live = files.filter(f => !alive || alive.has(f.pid)).sort((a, b) => { var _a, _b; return ((_a = b.mtimeMs) !== null && _a !== void 0 ? _a : 0) - ((_b = a.mtimeMs) !== null && _b !== void 0 ? _b : 0); }).slice(0, 32);
        for (const f of live) {
            const s = parseSnapshot(f.data);
            if (s && s.sessions.has(sessionId) && (!best || ((_a = s.writtenAt) !== null && _a !== void 0 ? _a : 0) > ((_b = best.writtenAt) !== null && _b !== void 0 ? _b : 0))) {
                best = s;
                snapshotPid = f.pid;
            }
        }
        snapshot = best;
    }
    let snapshotError = snapshot ? null : (_c = strOr(raw.snapshotError)) !== null && _c !== void 0 ? _c : (files.length ? 'n/a' : 'not installed');
    if (snapshotError === 'not found' || snapshotError === 'plugin not installed') {
        snapshotError = 'not installed';
    }
    const pid = (_d = snapshot === null || snapshot === void 0 ? void 0 : snapshot.pid) !== null && _d !== void 0 ? _d : snapshotPid;
    const snapshotPidAlive = snapshot && alive && pid ? alive.has(pid) : null;
    const plans = (Array.isArray(raw.plan) ? raw.plan : [raw.plan]).map(parsePlan).filter(Boolean);
    // This existing history is keyed by reset time and contains Anthropic peaks.
    const plan = plans.find(p => p.provider === 'anthropic') ?? null;
    const pe = strOr(raw.planError);
    return {
        sessionId, matchedBy, entry, snapshot, snapshotPid, snapshotError, snapshotPidAlive,
        plan, plans, planError: plans.length ? null : (pe === null || pe === 'not found' ? 'not cached' : pe),
    };
}
/** Hermes's background-process checkpoint (processes.json): who started what, still running (QA m4). */
function parseBgProcs(data, procs) {
    var _a, _b, _c, _d;
    if (!Array.isArray(data)) {
        return [];
    }
    const alive = procs ? new Set(procs.map(p => p.pid)) : null;
    const out = [];
    for (const e of data.slice(0, 200)) {
        if (!e || typeof e !== 'object' || typeof e.parent_session_id !== 'string' || !e.parent_session_id) {
            continue;
        }
        // only the program name (first token, basename, no extension): never arguments or paths
        const m = /^\s*(?:"([^"]*)"|'([^']*)'|(\S+))/.exec(String((_a = e.command) !== null && _a !== void 0 ? _a : ''));
        const first = (m && ((_c = (_b = m[1]) !== null && _b !== void 0 ? _b : m[2]) !== null && _c !== void 0 ? _c : m[3])) || '';
        const name = truncate(((_d = first.split(/[\\/]/).pop()) !== null && _d !== void 0 ? _d : '').replace(/\.(exe|cmd|bat|ps1)$/i, '') || 'process', 24);
        const host = e.pid_scope === undefined || e.pid_scope === null || e.pid_scope === 'host';
        out.push({
            sessionId: e.parent_session_id, name, startedAt: toMs(e.started_at),
            alive: alive && host && typeof e.pid === 'number' ? alive.has(e.pid) : null,
        });
    }
    return out;
}
/** Habby config defaults (config.ts): refreshMs 1000, idleRefreshMs 5000, cacheTtlSec 300, contextMax 1M, pluginStaleSec 120 */
const LIVE_REFRESH_MS = 1000;
const IDLE_REFRESH_MS = 5000;
const USAGE_REFRESH_MS = 60e3;
const VIEW_DEFAULTS = { cacheTtlSec: 300, contextMaxDefault: 1000000, pluginStaleSec: 120 };
/** Habby metrics.ts tick(): fast cadence while a turn runs, a call landed < 10 s ago or a subagent is active */
function isActiveView(view, now) {
    var _a, _b, _c, _d;
    const st = (_a = view === null || view === void 0 ? void 0 : view.header) === null || _a === void 0 ? void 0 : _a.status;
    const lastCallAt = (_b = view === null || view === void 0 ? void 0 : view.cache) === null || _b === void 0 ? void 0 : _b.lastCallAt;
    return (!!st && st !== 'idle') || (typeof lastCallAt === 'number' && now - lastCallAt < 10e3) || ((_d = (_c = view === null || view === void 0 ? void 0 : view.agents) === null || _c === void 0 ? void 0 : _c.subs) !== null && _d !== void 0 ? _d : []).some((s) => s.active);
}
function nextDelay(page, active) {
    return page === 'history' ? USAGE_REFRESH_MS : active ? LIVE_REFRESH_MS : IDLE_REFRESH_MS;
}
/**
 * Habby metrics.ts collect(), one call per poll tick: log accumulation, session resolution, M4 last-good
 * state.db rows while the db is busy, 5-hour block bookkeeping (agent_live_blocks instead of
 * habby-metrics-blocks.json), background processes, history kept between Usage polls, buildView.
 * The caller owns the timer (only while the tab is shown) and never runs two ticks at once.
 */
class AgentLiveFeed {
    constructor(deps, opts = VIEW_DEFAULTS) {
        this.deps = deps;
        this.opts = opts;
        this.log = new LogAccumulator();
        this.sessionId = null;
        this.history = null;
        this.historyError = null;
        this.blocks = null;
        this.blocksError = null;
        this.lastDb = null;
        this.bgProcs = null;
    }
    request(sessionId, page) {
        return __awaiter(this, void 0, void 0, function* () {
            const raw = yield this.deps.raw({ sessionId, logCursor: this.log.cursor, history: page === 'history' });
            this.log.feed(raw.log);
            return raw;
        });
    }
    loadBlocks() {
        return __awaiter(this, void 0, void 0, function* () {
            try {
                const r = yield this.deps.blocks({ type: 'get' });
                this.blocks = (Array.isArray(r === null || r === void 0 ? void 0 : r.blocks) ? r.blocks : []).filter(b => typeof (b === null || b === void 0 ? void 0 : b.resetAt) === 'number' && typeof (b === null || b === void 0 ? void 0 : b.peak) === 'number');
                this.blocksError = null;
            }
            catch (err) {
                this.blocks = [];
                this.blocksError = String(err);
            }
        });
    }
    tick(page_1) {
        return __awaiter(this, arguments, void 0, function* (page, current = () => true) {
            var _a, _b, _c, _d, _e, _f, _g, _h, _j;
            const check = () => { if (!current())
                throw new Error('Agent Live read cancelled'); };
            check();
            if (this.blocks === null) {
                yield this.loadBlocks();
                check();
            }
            let asked = this.sessionId;
            let raw = yield this.request(asked, page);
            check();
            let rr = readSessionAndPlugin(raw);
            let requests = 1;
            if (rr.sessionId !== asked && rr.sessionId !== null) {
                // the state.db part belongs to the session we asked for: re-request once (docs/agent-live.md)
                asked = rr.sessionId;
                raw = yield this.request(asked, page);
                check();
                rr = readSessionAndPlugin(raw);
                requests++;
            }
            if (rr.sessionId !== this.sessionId) {
                this.lastDb = null;
            }
            this.sessionId = rr.sessionId;
            const same = rr.sessionId !== null && rr.sessionId === asked;
            let db = same && isObj(raw.db) ? raw.db : null;
            let dbError = same ? (db ? null : (_a = strOr(raw.dbError)) !== null && _a !== void 0 ? _a : 'n/a') : (rr.sessionId ? 'session changed' : 'no live session');
            let dbBusy = false;
            if (same && !db && raw.dbBusy === true && this.lastDb) {
                // M4: keep the last good view, say so in the footer
                dbBusy = true;
                db = this.lastDb;
                dbError = null;
            }
            else if (db) {
                this.lastDb = db;
            }
            if (page === 'history') {
                if (isObj(raw.history)) {
                    this.history = raw.history;
                }
                this.historyError = raw.history ? null : (_b = strOr(raw.historyError)) !== null && _b !== void 0 ? _b : (raw.dbBusy ? 'db busy' : null);
            }
            if (page === 'live') {
                this.bgProcs = parseBgProcs(raw.processes, Array.isArray(raw.procs) ? raw.procs : null);
            }
            const ub = updateBlocks((_c = this.blocks) !== null && _c !== void 0 ? _c : [], rr.plan);
            if (ub.changed) {
                // Await persistence: no detached write may race a later poll or hide.
                check();
                try {
                    const saved = yield this.deps.blocks({ type: 'set', blocks: ub.blocks });
                    this.blocks = saved.blocks;
                    this.blocksError = null;
                }
                catch (err) {
                    this.blocksError = String(err);
                }
                check();
            }
            const now = (_d = numOr(raw.now)) !== null && _d !== void 0 ? _d : Date.now();
            const view = buildView({
                sessionId: rr.sessionId, matchedBy: rr.matchedBy,
                snapshot: rr.snapshot, snapshotError: rr.snapshotError, snapshotPidAlive: rr.snapshotPidAlive,
                plans: rr.plans, planError: rr.planError,
                db, dbError, dbBusy,
                log: this.log.state, logError: this.log.stats.error,
                history: this.history, blocks: (_e = this.blocks) !== null && _e !== void 0 ? _e : [],
                bgProcs: this.bgProcs,
            }, Object.assign(Object.assign({ now }, this.opts), { page }));
            if (view.history === null && page === 'history') {
                view.historyError = (_f = this.historyError) !== null && _f !== void 0 ? _f : 'loading';
            }
            view.sources.sessions = (_g = strOr(raw.activeSessionsError)) !== null && _g !== void 0 ? _g : 'ok';
            view.hermesPid = (_j = (_h = rr.entry) === null || _h === void 0 ? void 0 : _h.pid) !== null && _j !== void 0 ? _j : null;
            return { view, active: isActiveView(view, now), history: this.history, requests };
        });
    }
}
