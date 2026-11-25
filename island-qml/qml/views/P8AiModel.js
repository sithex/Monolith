.pragma library

// Project the JSON passthrough exactly as the Tauri dashboard does; never treat missing data as free.
function obj(v) { return v && typeof v === 'object' && !Array.isArray(v) ? v : {}; }
function list(v) { return Array.isArray(v) ? v.slice(0, 200) : []; }
function num(v) { return typeof v === 'number' && Number.isFinite(v) && v >= 0 ? v : null; }
function str(v) { return typeof v === 'string' && v.length <= 4096 ? v : null; }
function family(v) { return v === 'claude' || v === 'codex' ? v : 'other'; }
function money(v, digits) { return num(v) === null ? '—' : '$' + v.toFixed(digits ?? 2); }
function tokens(v) {
    if (num(v) === null) return '—';
    for (const [d, suffix] of [[1e9, 'B'], [1e6, 'M'], [1e3, 'K']])
        if (v >= d) return String(Math.round(v / d * 10) / 10) + suffix;
    return String(v);
}
function duration(s) {
    if (num(s) === null) return '—';
    const m = Math.round(s / 60);
    return m >= 1440 ? Math.floor(m/1440)+'d '+(Math.floor(m/60)%24)+'h' : m >= 60 ? Math.floor(m/60)+'h '+m%60+'m' : m+'m';
}
function resetTime(reset, now) {
    const t = Date.parse(reset);
    return isNaN(t) ? '—' : duration(Math.max(0, Math.ceil((t - now) / 60000)) * 60);
}
function parts(v) {
    const p = obj(v);
    return ['claude', 'codex', 'other'].map(k => num(obj(p[k]).costUsd));
}
function bucket(v) {
    const b = obj(v);
    return {key: str(b.date) ?? num(b.startS), cost: num(b.estimatedCostUsd), tokens: num(b.totalTokens),
        sessions: num(b.sessions) ?? 0, parts: parts(b.byProvider)};
}
function shares(v) {
    return list(v).slice(0, 3).map(raw => {
        const r = obj(raw);
        return {name: str(r.name) ?? 'Unknown', family: family(r.family), cost: num(r.estimatedCostUsd)};
    });
}
function dashboard(usage, period, now) {
    if (!usage) return null;
    const local = obj(usage.local), account = obj(usage.account);
    const d = local.available === true ? obj(local.dashboard) : {};
    const a = obj(d.activity), p = obj(obj(d.periods)[period]);
    const rows = Array.isArray(account.accounts) ? list(account.accounts).map(obj) : [account];
    const accounts = ['anthropic', 'openai-codex'].map(id => {
        const row = rows.find(r => r.provider === id) ?? {};
        const claude = id === 'anthropic';
        return {id, name: claude ? 'Claude' : 'Codex', family: claude ? 'claude' : 'codex', plan: str(row.plan),
            windows: list(row.windows).slice(0, 2).map(w => {
                w = obj(w);
                const label = str(w.label) ?? 'Window', reset = str(w.resets_at), used = num(w.used_percent);
                const length = /week/i.test(label) ? 604800 : /^session$/i.test(label) ? 18000 : null;
                const seconds = (Date.parse(reset) - now) / 1000;
                return {label: /^weekly$/i.test(label) ? 'Week' : label, reset, used: used === null ? null : Math.min(100, used),
                    pace: length && Number.isFinite(seconds) ? Math.max(0, Math.min(1, 1-seconds/length)) : null};
            })};
    });
    const days = list(d.days).map(bucket), busiest = obj(a.busiestDay);
    return {accounts, days, buckets: period === 'today' ? list(d.hours).map(bucket) : days.slice(period === 'week' ? -7 : -30),
        cost: num(p.estimatedCostUsd), partial: p.partialCost === true, tokens: num(p.totalTokens), cache: num(p.cacheReadShare),
        split: parts(p.byProvider), models: shares(p.models), projects: shares(p.projects),
        total: num(a.estimatedCostUsd), activeDays: num(a.activeDays), streak: num(a.streak),
        busiest: str(busiest.date) ? busiest.date + ' · ' + money(num(busiest.costUsd)) : '—',
        cohort: d.periodBasis === 'session_started_at',
        running: list(d.active).map(obj).filter(r => num(r.lastActivityAtS) !== null && num(r.startedAtS) !== null
            && now/1000-r.lastActivityAtS <= 180 && now/1000 >= r.lastActivityAtS).map(r => ({
            project: str(r.project) ?? 'Unknown project', model: str(r.model) ?? 'Unknown model', family: family(r.family),
            start: r.startedAtS, output: num(r.outputTokens), cost: num(r.costUsd)}))};
}
function insights(usage, period) {
    if (!usage) return {reason: 'AI usage has not been read'};
    const local = obj(usage.local), details = obj(local.insights);
    if (local.available !== true) return {reason: str(local.unavailableReason) ?? 'Local usage is unavailable'};
    if (details.periodBasis !== 'session_started_at') return {reason: 'Session details are unavailable'};
    const p = obj(obj(details.periods)[period]), n = k => num(p[k]), count = k => n(k) ?? 0;
    const paid = v => money(v, v < 1 ? 3 : 2);
    const hit = n('cacheHitRate');
    const names = {tui:'Terminal UI',cli:'CLI',local:'Desktop app',gui:'GUI',desktop:'Desktop',oneshot:'One-shot',subagent:'Subagents',a2a:'A2A peers',cron:'Cron'};
    return {used: count('usedSessions'), average: paid(n('avgCostUsd')), cache: hit === null ? '—' : (Math.min(1, hit)*100).toFixed(hit >= .995 || hit < .1 ? 1 : 0)+'%',
        prompt: tokens(n('promptTokens')), parts: [n('cacheReadTokens'), n('cacheWriteTokens'), n('inputTokens')],
        per: [['Median', paid(n('medianCostUsd'))], ['Priciest', paid(n('maxCostUsd'))], ['Per API call', paid(n('costPerCallUsd'))]],
        session: [['Priced (API value)', count('pricedSessions')], ['Subscription included', count('includedSessions')],
            ...(count('unpricedSessions') ? [['Unpriced', count('unpricedSessions')]] : []), ['Subagents', count('subagentSessions')],
            ...(count('emptySessions') ? [['Opened, no calls', count('emptySessions')]] : [])],
        workload: [['API calls', tokens(n('apiCalls'))], ['Tool calls',tokens(n('toolCalls'))], ['Messages', tokens(n('messages'))],
            ['Calls / session', n('apiCalls') !== null && p.usedSessions > 0 ? (p.apiCalls/p.usedSessions).toFixed(0) : '—'],
            ['Output written',tokens(n('outputTokens'))], ['Reasoning',tokens(n('reasoningTokens'))],
            ['Avg length',duration(n('avgDurationS'))], ['Total active span',duration(n('totalDurationS'))]],
        sources: list(p.sources).slice(0,8).map(obj).map(r => ({name: Object.prototype.hasOwnProperty.call(names, r.name) ? names[r.name] : str(r.name) ?? 'Unknown', sessions: num(r.sessions) ?? 0, cost: num(r.costUsd)})),
        top: list(p.topSessions).slice(0,6).map(obj).map(r => ({title: (str(r.title) ?? 'Untitled session').slice(0,80),
            family: family(r.family), cost: num(r.estimatedCostUsd), detail: (str(r.model) ?? 'Unknown model') + (r.subagent === true ? ' · subagent' : '')
                + ' · '+tokens(r.promptTokens)+' in · '+tokens(r.outputTokens)+' out · '+(num(r.apiCallCount) ?? '—')+' calls · '+duration(num(r.durationS))}))};
}
