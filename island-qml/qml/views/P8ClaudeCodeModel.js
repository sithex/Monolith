.pragma library
.import "P8AgentLiveModel.js" as AL
// Generated from island-tauri/ui/views/claude-code-model.ts (ES2016 downlevel, ES exports stripped), then hand-ported.
// Shares the Agent Live pure helpers exactly as the TS model does.
var buildHistory = AL.buildHistory, costOf = AL.costOf, isObj = AL.isObj, modelFamily = AL.modelFamily, modelLabel = AL.modelLabel, numOr = AL.numOr, priceFor = AL.priceFor, strOr = AL.strOr, toMs = AL.toMs, truncate = AL.truncate;
var __awaiter = (this && this.__awaiter) || function (thisArg, _arguments, P, generator) {
    function adopt(value) { return value instanceof P ? value : new P(function (resolve) { resolve(value); }); }
    return new (P || (P = Promise))(function (resolve, reject) {
        function fulfilled(value) { try { step(generator.next(value)); } catch (e) { reject(e); } }
        function rejected(value) { try { step(generator["throw"](value)); } catch (e) { reject(e); } }
        function step(result) { result.done ? resolve(result.value) : adopt(result.value).then(fulfilled, rejected); }
        step((generator = generator.apply(thisArg, _arguments || [])).next());
    });
};
// Claude Code's own registry/transcript facts, ported from 5448e1b's Habby metrics-vscode model.
// No filesystem or message content here. Reuses current Hermes prices and History builder.
const RECENT_MAX = 4096;
const FALLBACK_LIVE_MS = 120e3;
const STALE_BUSY_MS = 10 * 60e3;
const TOK_PER_CHAR = 0.44;
const TOK_PER_SIG_CHAR = 0.21;
const MAX_LIVE_ROWS = 8;
const DEFAULT_CONTEXT_MAX = 1000000;
const IDLE_HIDE_MIN = 30;
const MORE_DELAY_MS = 50;
const SRC_LABEL = { vscode: 'VS Code', cli: 'CLI', desktop: 'Desktop' };
function srcOf(entrypoint) {
    return entrypoint === 'claude-vscode' ? 'vscode' : entrypoint === 'claude-desktop' ? 'desktop' : 'cli';
}
function liveSrcLabel(entrypoint, kind) {
    const base = entrypoint === 'claude-vscode' ? 'VS Code' : entrypoint === 'cli' ? 'CLI' : entrypoint === 'claude-desktop' ? 'Desktop' : 'Claude';
    return kind === 'bg' ? base + ' (bg)' : base;
}
const KNOWN_EP = new Set(['claude-vscode', 'cli', 'claude-desktop']);
function projectSlug(cwd) { return cwd.replace(/[^A-Za-z0-9]/g, '-'); }
function safeToolName(x) {
    return typeof x !== 'string' || !x ? null : /^[\w.:-]{1,64}$/.test(x) ? x : 'tool';
}
function safeWord(x) { return typeof x === 'string' && /^[A-Za-z][\w .:-]{0,39}$/.test(x) ? x : null; }
function projectName(cwd) {
    if (typeof cwd !== 'string' || !cwd.trim())
        return null;
    return truncate(cwd.replace(/[\\/]+$/, '').split(/[\\/]/).pop() || cwd, 40);
}
function localDay(t) {
    const d = new Date(t);
    return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}
function contextFor(model, configured) {
    if (configured !== DEFAULT_CONTEXT_MAX || !model || /\[1m\]/i.test(model))
        return configured;
    return /haiku|sonnet-4(?!-6)|sonnet-3/i.test(model) ? 200000 : configured;
}
// Null-prototype maps: model names and on-disk ids are untrusted keys.
const dict = () => Object.create(null);
const modelAgg = () => ({ calls: 0, input: 0, output: 0, cacheRead: 0, cacheWrite: 0, cost: 0, unpriced: 0 });
const dayAgg = () => ({ calls: 0, tokens: 0, cost: 0, unpriced: 0, estOut: 0, models: dict() });
function emptyAgg() { return Object.assign(Object.assign({}, modelAgg()), { estOut: 0, byModel: dict() }); }
function addTo(a, c, sign) {
    a.calls += sign;
    a.input += sign * c.input;
    a.output += sign * c.output;
    a.cacheRead += sign * c.cacheRead;
    a.cacheWrite += sign * c.cacheWrite;
    if (c.cost === null)
        a.unpriced += sign;
    else
        a.cost += sign * c.cost;
}
function aggAdd(agg, c, sign) {
    var _a;
    var _b, _c;
    addTo(agg, c, sign);
    if (c.est)
        agg.estOut += sign;
    const m = (_a = (_b = agg.byModel)[_c = c.model]) !== null && _a !== void 0 ? _a : (_b[_c] = modelAgg());
    addTo(m, c, sign);
    if (m.calls <= 0)
        delete agg.byModel[c.model];
}
function dayAdd(days, c, sign) {
    var _a, _b, _c, _d;
    var _e, _f;
    const k = (_a = c.d) !== null && _a !== void 0 ? _a : '', d = (_b = days[k]) !== null && _b !== void 0 ? _b : (days[k] = dayAgg());
    const tokens = c.input + c.output + c.cacheRead + c.cacheWrite;
    d.calls += sign;
    d.tokens += sign * tokens;
    if (c.cost === null)
        d.unpriced += sign;
    else
        d.cost += sign * c.cost;
    if (c.est)
        d.estOut += sign;
    const m = (_c = (_e = d.models)[_f = c.model]) !== null && _c !== void 0 ? _c : (_e[_f] = { cost: 0, tokens: 0 });
    m.cost += sign * ((_d = c.cost) !== null && _d !== void 0 ? _d : 0);
    m.tokens += sign * tokens;
    if (d.calls <= 0)
        delete days[k];
}
function sumAggs(aggs) {
    var _a;
    var _b;
    const out = emptyAgg();
    for (const a of aggs) {
        out.calls += a.calls;
        out.input += a.input;
        out.output += a.output;
        out.cacheRead += a.cacheRead;
        out.cacheWrite += a.cacheWrite;
        out.cost += a.cost;
        out.unpriced += a.unpriced;
        out.estOut += a.estOut;
        for (const [k, m] of Object.entries(a.byModel)) {
            const t = (_a = (_b = out.byModel)[k]) !== null && _a !== void 0 ? _a : (_b[k] = modelAgg());
            t.calls += m.calls;
            t.input += m.input;
            t.output += m.output;
            t.cacheRead += m.cacheRead;
            t.cacheWrite += m.cacheWrite;
            t.cost += m.cost;
            t.unpriced += m.unpriced;
        }
    }
    return out;
}
function contribOf(model, u, stop, chars, sig, d = null) {
    const input = numOr(u.input, 0), cacheRead = numOr(u.cacheRead, 0), cacheWrite = numOr(u.cacheWrite, 0);
    const cw1h = Math.min(cacheWrite, numOr(u.cw1h, 0)), recorded = numOr(u.output, 0);
    let output = recorded, est = false;
    if (!stop) {
        const guess = Math.round(TOK_PER_CHAR * chars + TOK_PER_SIG_CHAR * sig);
        if (guess > recorded) {
            output = guess;
            est = true;
        }
    }
    return { model, input, output, cacheRead, cacheWrite,
        cost: costOf(model, { input, output, cacheRead, cacheWrite: cacheWrite - cw1h, cacheWrite1h: cw1h }, u.fast === true), est, d };
}
class TranscriptScan {
    constructor(key, isSub, o = {}) {
        var _a, _b, _c, _d;
        this.key = key;
        this.isSub = isSub;
        this.ino = null;
        this.offset = 0;
        this.size = 0;
        this.mtimeMs = 0;
        this.statted = false;
        this.behind = false;
        this.agg = emptyAgg();
        this.days = dict();
        this.recent = new Map();
        this.keys = new Set();
        this.firstAt = null;
        this.lastAt = null;
        this.entrypoint = null;
        this.project = null;
        this.cwd = null;
        this.model = null;
        this.ctx = null;
        this.tool = null;
        this.last = null;
        this.compactions = 0;
        this.error = null;
        this.stats = { facts: 0, skippedHuge: 0, badLines: 0, resets: 0, crossDup: 0 };
        this.sessionKey = (_a = o.sessionKey) !== null && _a !== void 0 ? _a : key;
        this.sessionId = (_b = o.sessionId) !== null && _b !== void 0 ? _b : ((_c = key.split('/').pop()) !== null && _c !== void 0 ? _c : key).replace(/\.jsonl$/, '');
        this.claims = (_d = o.claims) !== null && _d !== void 0 ? _d : null;
    }
    get caughtUp() { return this.statted && !this.behind && !this.error; }
    get progress() { return this.size > 0 ? Math.min(1, this.offset / this.size) : 1; }
    releaseClaims() {
        if (this.claims)
            for (const k of this.keys)
                if (this.claims.get(k) === this.key)
                    this.claims.delete(k);
        this.keys.clear();
    }
    reset() {
        this.offset = 0;
        this.agg = emptyAgg();
        this.days = dict();
        this.recent.clear();
        this.releaseClaims();
        this.firstAt = this.lastAt = null;
        this.entrypoint = this.cwd = this.project = this.model = null;
        this.ctx = this.tool = this.last = null;
        this.compactions = 0;
        this.stats.resets++;
    }
    apply(f, more = false) {
        if (f.reset) {
            if (this.statted || this.offset > 0)
                this.reset();
        }
        else if ((this.statted && f.ino !== this.ino) || f.from !== this.offset)
            return false;
        for (const x of Array.isArray(f.facts) ? f.facts : [])
            this.onFact(x);
        this.ino = f.ino;
        this.offset = numOr(f.next, this.offset);
        this.size = numOr(f.size, 0);
        this.mtimeMs = numOr(f.mtimeMs, 0);
        this.error = strOr(f.error);
        this.stats.skippedHuge += numOr(f.skippedHuge, 0);
        this.stats.badLines += numOr(f.badLines, 0);
        this.statted = true;
        this.behind = more && this.offset < this.size;
        return true;
    }
    onFact(x) {
        if (!isObj(x))
            return;
        this.stats.facts++;
        const at = numOr(x.at);
        if (x.t === 'a')
            this.assistant(x, at);
        else if (x.t === 'compact') {
            this.seen(at);
            this.ctx = null;
            this.compactions++;
            this.last = { kind: 'compact', at };
        }
        else if (x.t === 'turnEnd') {
            this.seen(at);
            this.last = { kind: 'turnEnd', at };
        }
        else if (x.t === 'sys')
            this.seen(at);
        else if (x.t === 'user') {
            this.seen(at);
            if (!x.meta)
                this.last = { kind: x.interrupt ? 'interrupt' : 'user', at };
        }
    }
    seen(at) {
        if (at === null)
            return;
        if (this.firstAt === null || at < this.firstAt)
            this.firstAt = at;
        if (this.lastAt === null || at > this.lastAt)
            this.lastAt = at;
    }
    assistant(o, at) {
        var _a, _b, _c, _d;
        const model = strOr(o.model);
        if (!model || model === '<synthetic>' || !isObj(o.u))
            return;
        this.seen(at);
        const chars = numOr(o.chars, 0), sig = numOr(o.sig, 0), toolName = safeToolName(o.tool), key = (_a = strOr(o.key)) !== null && _a !== void 0 ? _a : '|';
        if (this.claims) {
            const owner = this.claims.get(key);
            if (owner !== undefined && owner !== this.key) {
                this.stats.crossDup++;
                return;
            }
            this.claims.set(key, this.key);
        }
        this.keys.add(key);
        const prev = this.recent.get(key);
        if (prev) {
            aggAdd(this.agg, prev.c, -1);
            dayAdd(this.days, prev.c, -1);
            this.recent.delete(key);
        }
        const stop = strOr(o.stop), sumChars = ((_b = prev === null || prev === void 0 ? void 0 : prev.chars) !== null && _b !== void 0 ? _b : 0) + chars, sumSig = ((_c = prev === null || prev === void 0 ? void 0 : prev.sig) !== null && _c !== void 0 ? _c : 0) + sig;
        const c = contribOf(model, o.u, stop, sumChars, sumSig, at !== null ? localDay(at) : (_d = prev === null || prev === void 0 ? void 0 : prev.c.d) !== null && _d !== void 0 ? _d : null);
        aggAdd(this.agg, c, 1);
        dayAdd(this.days, c, 1);
        this.recent.set(key, { c, chars: sumChars, sig: sumSig });
        if (this.recent.size > RECENT_MAX)
            this.recent.delete(this.recent.keys().next().value);
        if (!this.entrypoint && typeof o.ep === 'string')
            this.entrypoint = o.ep;
        const side = this.isSub || o.side === true;
        if (side && !this.isSub)
            return;
        this.model = model;
        if (!side) {
            if (typeof o.cwd === 'string' && o.cwd !== this.cwd) {
                this.cwd = o.cwd;
                this.project = projectName(o.cwd);
            }
            const used = c.input + c.cacheRead + c.cacheWrite;
            this.ctx = { used, model, at, hit: used > 0 ? c.cacheRead / used * 100 : null };
        }
        if (toolName)
            this.tool = { name: toolName, at };
        this.last = { kind: stop === 'end_turn' || stop === 'stop_sequence' ? 'reply' : (toolName || stop === 'tool_use') ? 'tool' : 'think', at };
    }
}
function numStr(x) { return typeof x === 'string' ? x.trim() : typeof x === 'number' && isFinite(x) ? String(Math.round(x)) : null; }
function parseRegEntry(fileName, data, mtimeMs) {
    const m = /^(\d{1,10})\.json$/.exec(fileName);
    if (!m || !isObj(data))
        return null;
    const sessionId = strOr(data.sessionId);
    if (!sessionId || !/^[\w-]{1,80}$/.test(sessionId))
        return null;
    const upd = [toMs(data.updatedAt), toMs(data.statusUpdatedAt)].filter((x) => x !== null);
    return { pid: Number(m[1]), sessionId, cwd: strOr(data.cwd), entrypoint: strOr(data.entrypoint), status: strOr(data.status),
        kind: strOr(data.kind), startedAt: toMs(data.startedAt), mtimeMs, procStart: numStr(data.procStart),
        updatedAt: upd.length ? Math.max(...upd) : null, waitingFor: safeWord(data.waitingFor),
        // Unlike the fork, no session titles are retained; Rust excludes them too.
        name: null };
}
function pidIdentity(e, now) {
    if (now === null || !e.procStart || !/^\d{1,20}$/.test(e.procStart) || !/^\d{1,20}$/.test(now.trim()))
        return 'unverified';
    return e.procStart === now.trim() ? 'ok' : 'reused';
}
function readRegistry(files, error = null) {
    const skipped = { dead: 0, reused: 0, daemon: 0, invalid: 0 }, entries = [], known = [];
    for (const f of (Array.isArray(files) ? files : []).slice(0, 200)) {
        const e = isObj(f) && typeof f.file === 'string' ? parseRegEntry(f.file, f.data, numOr(f.mtimeMs, 0)) : null;
        if (!e) {
            skipped.invalid++;
            continue;
        }
        known.push(e.sessionId);
        if (e.kind === 'daemon' || e.kind === 'daemon-worker')
            skipped.daemon++;
        else if (f.alive !== true)
            skipped.dead++;
        else if (pidIdentity(e, strOr(f.procStart)) === 'reused')
            skipped.reused++;
        else
            entries.push(e);
    }
    return { entries, known, skipped, error };
}
const CLAUDE_VIEW_DEFAULTS = { idleHideMin: IDLE_HIDE_MIN, contextMax: DEFAULT_CONTEXT_MAX };
function mapStatus(s) {
    return s === 'busy' || s === 'shell' || s === 'compacting' ? 'working' : s === 'waiting' ? 'waiting' : s === 'idle' ? 'idle' : null;
}
function inferStatus(last, activityMs, now) {
    if (now - activityMs > FALLBACK_LIVE_MS)
        return { status: 'idle', prov: 'quiet' };
    const k = last === null || last === void 0 ? void 0 : last.kind;
    return { status: k === 'tool' || k === 'think' || k === 'user' ? 'working' : 'idle', prov: 'estimate' };
}
function liveStatus(reg, main, activityMs, now) {
    var _a, _b, _c;
    if (reg) {
        const mapped = mapStatus(reg.status);
        if (mapped === null)
            return { status: 'idle', prov: 'unknown', raw: (_a = safeWord(reg.status)) !== null && _a !== void 0 ? _a : '?', waitingFor: null };
        const regAt = Math.max(reg.mtimeMs, (_b = reg.updatedAt) !== null && _b !== void 0 ? _b : 0);
        if (mapped === 'working' && now - Math.max(activityMs, regAt) > STALE_BUSY_MS)
            return { status: 'idle', prov: 'stale', raw: null, waitingFor: null };
        return { status: mapped, prov: 'exact', raw: reg.status === 'compacting' ? 'compacting' : null, waitingFor: mapped === 'waiting' ? reg.waitingFor : null };
    }
    const s = inferStatus((_c = main === null || main === void 0 ? void 0 : main.last) !== null && _c !== void 0 ? _c : null, activityMs, now);
    return Object.assign(Object.assign({}, s), { raw: null, waitingFor: null });
}
function costOrNull(a) { return a.calls > 0 && a.unpriced === a.calls ? null : a.cost; }
function buildLiveSession(b) {
    var _a, _b, _c, _d, _e, _f, _g, _h, _j, _k, _l, _m, _o, _p, _q, _r, _s, _t, _u, _v;
    const st = (_a = b.st) !== null && _a !== void 0 ? _a : { status: (_b = b.status) !== null && _b !== void 0 ? _b : 'idle', prov: (_c = b.statusProv) !== null && _c !== void 0 ? _c : 'estimate', raw: null, waitingFor: null };
    const subFiles = (_d = b.subFiles) !== null && _d !== void 0 ? _d : b.subs.length;
    const since = b.since !== undefined ? b.since : (Math.max(0, ...[b.main, ...b.subs].map(s => { var _a; return (_a = s === null || s === void 0 ? void 0 : s.mtimeMs) !== null && _a !== void 0 ? _a : 0; })) || null);
    const main = b.main, all = [main, ...b.subs].filter((x) => !!x);
    const total = sumAggs(all.map(s => s.agg)), subAgg = sumAggs(b.subs.map(s => s.agg)), ctxUsed = (_f = (_e = main === null || main === void 0 ? void 0 : main.ctx) === null || _e === void 0 ? void 0 : _e.used) !== null && _f !== void 0 ? _f : null;
    const ctxMax = contextFor((_j = (_h = (_g = main === null || main === void 0 ? void 0 : main.ctx) === null || _g === void 0 ? void 0 : _g.model) !== null && _h !== void 0 ? _h : main === null || main === void 0 ? void 0 : main.model) !== null && _j !== void 0 ? _j : null, b.contextMax);
    const reading = all.length < 1 + subFiles || all.some(s => !s.caughtUp && !s.error);
    const bytes = all.reduce((x, s) => x + s.size, 0), done = all.reduce((x, s) => x + Math.min(s.size, s.offset), 0);
    const tool = (st.status === 'working' || st.status === 'waiting') && ((_k = main === null || main === void 0 ? void 0 : main.last) === null || _k === void 0 ? void 0 : _k.kind) === 'tool' ? (_m = (_l = main.tool) === null || _l === void 0 ? void 0 : _l.name) !== null && _m !== void 0 ? _m : null : null;
    return { id: b.sessionId, short: b.sessionId.slice(0, 8), src: b.src, project: (_p = (_o = projectName(b.cwd)) !== null && _o !== void 0 ? _o : main === null || main === void 0 ? void 0 : main.project) !== null && _p !== void 0 ? _p : null, name: null,
        model: modelLabel((_q = main === null || main === void 0 ? void 0 : main.model) !== null && _q !== void 0 ? _q : null), modelId: (main === null || main === void 0 ? void 0 : main.model) ? truncate(main.model, 64) : null, family: modelFamily((_r = main === null || main === void 0 ? void 0 : main.model) !== null && _r !== void 0 ? _r : null),
        status: st.status, statusProv: st.prov, statusRaw: st.raw, waitingFor: st.waitingFor, tool, since,
        ctx: ctxUsed !== null ? { used: ctxUsed, max: ctxMax, pct: Math.min(100, ctxUsed / ctxMax * 100) } : null,
        tokens: { input: total.input, output: total.output, cacheRead: total.cacheRead, cacheWrite: total.cacheWrite },
        cost: costOrNull(total), costPartial: total.unpriced > 0 && total.unpriced < total.calls,
        outEstimated: total.estOut > 0, calls: total.calls, hitLast: (_t = (_s = main === null || main === void 0 ? void 0 : main.ctx) === null || _s === void 0 ? void 0 : _s.hit) !== null && _t !== void 0 ? _t : null,
        subagents: subFiles, subCost: subFiles ? costOrNull(subAgg) : null, compactions: (_u = main === null || main === void 0 ? void 0 : main.compactions) !== null && _u !== void 0 ? _u : 0,
        indexing: reading ? (bytes > 0 ? Math.floor(done / bytes * 100) : 0) : null, error: (_v = main === null || main === void 0 ? void 0 : main.error) !== null && _v !== void 0 ? _v : null };
}
function claudeHistoryRaw(sessions, src, now) {
    var _a, _b, _c, _d, _e;
    const days = new Map();
    const dayRow = (d) => {
        let r = days.get(d);
        if (!r) {
            r = { d, sessions: 0, tokens: 0, cost: 0, subCost: 0, calls: 0, unpriced: 0, estOut: 0 };
            days.set(d, r);
        }
        return r;
    };
    const models = new Map();
    let savings = 0;
    const top = [];
    for (const s of sessions) {
        if (src && s.src !== src)
            continue;
        dayRow(localDay(s.startAt)).sessions++;
        for (const [d, x] of Object.entries(s.days)) {
            const r = dayRow(d);
            r.tokens += x.tokens;
            r.cost += x.cost;
            r.subCost += x.subCost;
            r.calls = ((_a = r.calls) !== null && _a !== void 0 ? _a : 0) + x.calls;
            r.unpriced = ((_b = r.unpriced) !== null && _b !== void 0 ? _b : 0) + x.unpriced;
            r.estOut = ((_c = r.estOut) !== null && _c !== void 0 ? _c : 0) + x.estOut;
            for (const [model, m] of Object.entries(x.models)) {
                const k = d + '|' + model, row = (_d = models.get(k)) !== null && _d !== void 0 ? _d : { d, model, cost: 0, tokens: 0 };
                row.cost += m.cost;
                row.tokens += m.tokens;
                models.set(k, row);
            }
        }
        for (const [model, m] of Object.entries(s.agg.byModel)) {
            const p = priceFor(model);
            if (p)
                savings += m.cacheRead * (p.input - p.cacheRead) / 1e6;
        }
        if (s.lastAt >= now - 7 * 86400e3 && s.agg.calls > 0)
            top.push({ id: s.id,
                title: `${(_e = s.project) !== null && _e !== void 0 ? _e : 'session'} · ${s.id.slice(0, 8)}`, cost: s.agg.cost, src: SRC_LABEL[s.src], copy: null,
                calls: s.agg.calls, unpriced: s.agg.unpriced, estOut: s.agg.estOut });
    }
    top.sort((a, b) => b.cost - a.cost);
    return { days: [...days.values()], models: [...models.values()], top: top.slice(0, 10), savings };
}
function mergeHistoryRaw(parts) {
    var _a, _b, _c, _d, _e, _f, _g;
    const days = new Map(), models = [], top = [];
    let savings = null;
    for (const { raw, src } of parts) {
        for (const d of raw.days) {
            const t = (_a = days.get(d.d)) !== null && _a !== void 0 ? _a : { d: d.d, sessions: 0, tokens: 0, cost: 0, subCost: 0, calls: 0, unpriced: 0, estOut: 0 };
            t.sessions += d.sessions;
            t.tokens += d.tokens;
            t.cost += d.cost;
            t.subCost += d.subCost;
            t.calls = ((_b = t.calls) !== null && _b !== void 0 ? _b : 0) + ((_c = d.calls) !== null && _c !== void 0 ? _c : 0);
            t.unpriced = ((_d = t.unpriced) !== null && _d !== void 0 ? _d : 0) + ((_e = d.unpriced) !== null && _e !== void 0 ? _e : 0);
            t.estOut = ((_f = t.estOut) !== null && _f !== void 0 ? _f : 0) + ((_g = d.estOut) !== null && _g !== void 0 ? _g : 0);
            days.set(d.d, t);
        }
        models.push(...raw.models);
        raw.top.forEach((t, i) => { var _a; return top.push(Object.assign(Object.assign({}, t), { src: (_a = t.src) !== null && _a !== void 0 ? _a : src, copy: t.copy === undefined ? i : t.copy })); });
        if (raw.savings !== null)
            savings = (savings !== null && savings !== void 0 ? savings : 0) + raw.savings;
    }
    top.sort((a, b) => b.cost - a.cost);
    return { days: [...days.values()], models, top, savings };
}
const HISTORY_SOURCES = [['all', 'All'], ['hermes', 'Hermes'], ['desktop', 'Desktop'], ['vscode', 'VS Code'], ['cli', 'CLI']];
function buildHistoryVariants(hermes, sessions, blocks, now) {
    const out = { all: null, hermes: null, vscode: null, cli: null, desktop: null };
    const parts = [];
    if (hermes) {
        out.hermes = buildHistory(mergeHistoryRaw([{ raw: hermes, src: 'Hermes' }]), blocks, now);
        parts.push({ raw: hermes, src: 'Hermes' });
    }
    for (const src of ['vscode', 'cli', 'desktop']) {
        if (!(sessions !== null && sessions !== void 0 ? sessions : []).some(s => s.src === src))
            continue;
        const raw = claudeHistoryRaw(sessions, src, now);
        out[src] = buildHistory(raw, blocks, now);
        parts.push({ raw, src: SRC_LABEL[src] });
    }
    out.all = parts.length ? buildHistory(mergeHistoryRaw(parts), blocks, now) : null;
    return out;
}
class ClaudeCodeFeed {
    constructor(opts = CLAUDE_VIEW_DEFAULTS) {
        this.opts = opts;
        this.scans = new Map();
        this.claims = new Map();
        this.registry = [];
        this.registryError = null;
        this.registered = new Set();
        this.gen = 0;
        this.histCache = null;
        this.loaded = false;
        this.more = false;
        this.now = 0;
        this.claudeDir = null;
        this.folderMissing = false;
        this.error = null;
        this.hiddenRows = 0;
        this.stats = { calls: 0, files: 0, indexed: 0, facts: 0, skippedHuge: 0, badLines: 0, readErrors: 0, crossDup: 0, estOutCalls: 0, desyncs: 0, registry: 'n/a', mode: 'registry' };
    }
    request(budgetBytes = null) {
        const cursors = [];
        for (const s of this.scans.values())
            if (s.statted && s.ino !== null)
                cursors.push({ key: s.key, ino: s.ino, off: s.offset });
        return { cursors, budgetBytes };
    }
    claimsFor(sk) {
        let c = this.claims.get(sk);
        if (!c) {
            c = new Map();
            this.claims.set(sk, c);
        }
        return c;
    }
    dropScan(key) {
        const s = this.scans.get(key);
        if (s) {
            s.releaseClaims();
            this.scans.delete(key);
            this.gen++;
        }
    }
    ingest(raw) {
        var _a, _b, _c, _d;
        this.stats.calls++;
        this.loaded = true;
        this.now = (_a = numOr(raw === null || raw === void 0 ? void 0 : raw.now)) !== null && _a !== void 0 ? _a : Date.now();
        this.claudeDir = strOr(raw === null || raw === void 0 ? void 0 : raw.claudeDir);
        this.folderMissing = (raw === null || raw === void 0 ? void 0 : raw.folderMissing) === true;
        this.error = strOr(raw === null || raw === void 0 ? void 0 : raw.error);
        this.more = (raw === null || raw === void 0 ? void 0 : raw.more) === true;
        const r = readRegistry(raw === null || raw === void 0 ? void 0 : raw.registry, strOr(raw === null || raw === void 0 ? void 0 : raw.registryError));
        this.registry = r.entries;
        this.registryError = r.error;
        for (const id of r.known)
            this.registered.add(id);
        const sk = r.skipped, parts = [sk.dead && `${sk.dead} dead`, sk.reused && `${sk.reused} pid reused`, sk.daemon && `${sk.daemon} daemon`].filter(Boolean);
        this.stats.registry = (_b = r.error) !== null && _b !== void 0 ? _b : `${r.entries.length} live` + (parts.length ? `, skipped: ${parts.join(', ')}` : '');
        const listed = new Set();
        for (const f of Array.isArray(raw === null || raw === void 0 ? void 0 : raw.files) ? raw.files : []) {
            if (!isObj(f) || typeof f.key !== 'string' || typeof f.sessionId !== 'string')
                continue;
            listed.add(f.key);
            let s = this.scans.get(f.key);
            if (!s) {
                const slug = (_d = (_c = strOr(f.slug)) !== null && _c !== void 0 ? _c : f.key.split('/')[0]) !== null && _d !== void 0 ? _d : '', sessionKey = `${slug}/${f.sessionId}.jsonl`;
                s = new TranscriptScan(f.key, f.sub === true, { sessionKey, sessionId: f.sessionId, claims: this.claimsFor(sessionKey) });
                this.scans.set(f.key, s);
            }
            const before = s.offset;
            if (!s.apply(f, this.more)) {
                this.stats.desyncs++;
                this.dropScan(f.key);
                this.more = true;
                continue;
            }
            if (s.offset !== before || f.reset || (Array.isArray(f.facts) && f.facts.length))
                this.gen++;
        }
        if (!this.error && (this.claudeDir !== null || this.folderMissing))
            for (const k of [...this.scans.keys()])
                if (!listed.has(k))
                    this.dropScan(k);
        // Release empty per-session maps as files disappear; retain known registry ids to avoid ghost fallback.
        const sessions = new Set([...this.scans.values()].map(s => s.sessionKey));
        for (const key of this.claims.keys())
            if (!sessions.has(key))
                this.claims.delete(key);
        let indexed = 0, facts = 0, skipped = 0, bad = 0, errors = 0, cross = 0, est = 0;
        for (const s of this.scans.values()) {
            if (s.caughtUp)
                indexed++;
            if (s.error)
                errors++;
            facts += s.stats.facts;
            skipped += s.stats.skippedHuge;
            bad += s.stats.badLines;
            cross += s.stats.crossDup;
            est += s.agg.estOut;
        }
        Object.assign(this.stats, { files: this.scans.size, indexed, facts, skippedHuge: skipped, badLines: bad, readErrors: errors, crossDup: cross, estOutCalls: est });
    }
    tick(raw_1) {
        return __awaiter(this, arguments, void 0, function* (raw, budgetBytes = null) {
            this.ingest(yield raw(this.request(budgetBytes)));
            return this.more;
        });
    }
    findMain(sessionId, cwd) {
        let best = null;
        const slug = cwd ? projectSlug(cwd) : null;
        for (const s of this.scans.values()) {
            if (s.isSub || s.sessionId !== sessionId)
                continue;
            if (slug && s.key.startsWith(slug + '/'))
                return s;
            if (!best || s.mtimeMs > best.mtimeMs)
                best = s;
        }
        return best;
    }
    subsOf(main) { return [...this.scans.values()].filter(s => s.isSub && s.sessionKey === main.sessionKey); }
    liveView(now = this.now) {
        var _a, _b, _c, _d, _e, _f, _g, _h, _j, _k, _l;
        const o = this.opts, idleHide = o.idleHideMin * 60e3, live = [], seen = new Set();
        for (const e of this.registry) {
            if (seen.has(e.sessionId))
                continue;
            seen.add(e.sessionId);
            live.push({ sessionId: e.sessionId, reg: e, main: this.findMain(e.sessionId, e.cwd) });
        }
        const window = Math.max(idleHide, FALLBACK_LIVE_MS);
        for (const s of this.scans.values())
            if (!s.isSub && now - s.mtimeMs < window && !seen.has(s.sessionId) && !this.registered.has(s.sessionId)) {
                seen.add(s.sessionId);
                live.push({ sessionId: s.sessionId, reg: null, main: s });
            }
        this.stats.mode = this.registryError ? 'fallback (' + this.registryError + ')' : (live.some(l => !l.reg) ? 'registry + fallback' : 'registry');
        const rows = [];
        for (const l of live) {
            const main = l.main;
            if (!l.reg && (!main || (main.entrypoint === null && !main.caughtUp)))
                continue;
            const regEp = (_b = (_a = l.reg) === null || _a === void 0 ? void 0 : _a.entrypoint) !== null && _b !== void 0 ? _b : null, ep = regEp && KNOWN_EP.has(regEp) ? regEp : (_c = main === null || main === void 0 ? void 0 : main.entrypoint) !== null && _c !== void 0 ? _c : regEp;
            const subs = main ? this.subsOf(main) : [], activity = Math.max(0, (_d = main === null || main === void 0 ? void 0 : main.mtimeMs) !== null && _d !== void 0 ? _d : 0, ...subs.map(s => s.mtimeMs));
            const st = liveStatus(l.reg, main, activity, now), since = activity || ((_e = l.reg) === null || _e === void 0 ? void 0 : _e.startedAt) || ((_f = l.reg) === null || _f === void 0 ? void 0 : _f.mtimeMs) || null;
            const row = buildLiveSession({ sessionId: l.sessionId, src: liveSrcLabel(ep, (_h = (_g = l.reg) === null || _g === void 0 ? void 0 : _g.kind) !== null && _h !== void 0 ? _h : null), cwd: (_l = (_k = (_j = l.reg) === null || _j === void 0 ? void 0 : _j.cwd) !== null && _k !== void 0 ? _k : main === null || main === void 0 ? void 0 : main.cwd) !== null && _l !== void 0 ? _l : null, st,
                main, subs, subFiles: subs.length, since, contextMax: o.contextMax });
            if (row.status === 'idle' && row.since !== null && now - row.since > idleHide)
                continue;
            rows.push(row);
        }
        const rank = (s) => s === 'waiting' ? 0 : s === 'working' ? 1 : 2;
        rows.sort((a, b) => { var _a, _b; return rank(a.status) - rank(b.status) || ((_a = b.since) !== null && _a !== void 0 ? _a : 0) - ((_b = a.since) !== null && _b !== void 0 ? _b : 0); });
        this.hiddenRows = Math.max(0, rows.length - MAX_LIVE_ROWS);
        return { sessions: rows.slice(0, MAX_LIVE_ROWS), more: this.hiddenRows, mode: this.stats.mode, idleHideMin: o.idleHideMin,
            noFolder: this.folderMissing, unavailable: this.error, registry: this.stats.registry };
    }
    busy(live) { return !!live && live.sessions.some(s => s.status !== 'idle'); }
    progress() {
        let bytes = 0, read = 0;
        for (const s of this.scans.values()) {
            bytes += s.size;
            read += Math.min(s.size, s.offset);
        }
        return { files: this.scans.size, indexed: this.stats.indexed,
            pct: !this.more ? 100 : bytes > 0 ? Math.min(99, Math.floor(read / bytes * 100)) : 0, readErrors: this.stats.readErrors };
    }
    sessions() {
        var _a, _b, _c, _d, _e, _f, _g, _h, _j, _k, _l, _m, _o, _p;
        var _q;
        if (this.histCache && this.histCache.gen === this.gen)
            return this.histCache.sessions;
        const byMain = new Map();
        for (const s of this.scans.values()) {
            const g = (_a = byMain.get(s.sessionKey)) !== null && _a !== void 0 ? _a : { main: null, subs: [] };
            if (s.isSub)
                g.subs.push(s);
            else
                g.main = s;
            byMain.set(s.sessionKey, g);
        }
        const out = [];
        for (const g of byMain.values()) {
            const all = [g.main, ...g.subs].filter((x) => !!x);
            const startAt = (_c = (_b = g.main) === null || _b === void 0 ? void 0 : _b.firstAt) !== null && _c !== void 0 ? _c : Math.min(...all.map(s => { var _a; return (_a = s.firstAt) !== null && _a !== void 0 ? _a : Infinity; }));
            if (!isFinite(startAt))
                continue;
            const agg = sumAggs(all.map(s => s.agg));
            if (agg.calls <= 0)
                continue;
            const startDay = localDay(startAt), days = dict();
            for (const s of all)
                for (const [k, x] of Object.entries(s.days)) {
                    const d = k || startDay, t = (_d = days[d]) !== null && _d !== void 0 ? _d : (days[d] = Object.assign(Object.assign({}, dayAgg()), { subCost: 0 }));
                    t.calls += x.calls;
                    t.tokens += x.tokens;
                    t.cost += x.cost;
                    t.unpriced += x.unpriced;
                    t.estOut += x.estOut;
                    if (s.isSub)
                        t.subCost += x.cost;
                    for (const [model, m] of Object.entries((_e = x.models) !== null && _e !== void 0 ? _e : {})) {
                        const tm = (_f = (_q = t.models)[model]) !== null && _f !== void 0 ? _f : (_q[model] = { cost: 0, tokens: 0 });
                        tm.cost += m.cost;
                        tm.tokens += m.tokens;
                    }
                }
            const lastAt = Math.max(startAt, ...all.map(s => { var _a; return (_a = s.lastAt) !== null && _a !== void 0 ? _a : 0; })), first = all[0];
            out.push({ id: first.sessionId, src: srcOf((_k = (_h = (_g = g.main) === null || _g === void 0 ? void 0 : _g.entrypoint) !== null && _h !== void 0 ? _h : (_j = g.subs.find(s => s.entrypoint)) === null || _j === void 0 ? void 0 : _j.entrypoint) !== null && _k !== void 0 ? _k : null),
                project: (_p = (_m = (_l = g.main) === null || _l === void 0 ? void 0 : _l.project) !== null && _m !== void 0 ? _m : (_o = g.subs.find(s => s.project)) === null || _o === void 0 ? void 0 : _o.project) !== null && _p !== void 0 ? _p : null, startAt, lastAt, agg, sub: sumAggs(g.subs.map(s => s.agg)), days });
        }
        this.histCache = { gen: this.gen, sessions: out };
        return out;
    }
}
