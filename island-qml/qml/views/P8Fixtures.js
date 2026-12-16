.pragma library

// Synthetic UI fixture: no account logins, private transcripts, database reads or CLI execution.
function ai(now) {
    const s = now/1000, breakdown = {claude:{costUsd:1.68}, codex:{costUsd:.52}, other:{costUsd:.24}};
    const totals = {cost:2.44, tokens:1530248, sessions:12, calls:142};
    return {account:{accounts:[{provider:'anthropic',plan:'Max',windows:[{label:'Session',used_percent:43,resets_at:new Date(now+9710000).toISOString()},{label:'Weekly',used_percent:36,resets_at:new Date(now+350000000).toISOString()}]},
        {provider:'openai-codex',plan:'Plus',windows:[{label:'Session',used_percent:20,resets_at:new Date(now+14510000).toISOString()},{label:'Weekly',used_percent:49,resets_at:new Date(now+280000000).toISOString()}]}]},
        local:{available:true,usage:usage(now)},
        live:{blocks:[21,42,68,84,46,31].map((peak,i)=>({peak,resetAt:now-(6-i)*18000000})),
            view:{header:{model:'Claude Sonnet',family:'sonnet',title:'Sample QML port',status:'tool',statusProv:'exact',turnStartedAt:now-48000},
                who:{id:'p8-fixture',short:'p8-fixture'},activity:{text:'Comparing theme captures',prov:'exact',since:now-3500,steps:[{tool:'Inspect Monitor',status:'ok'},{tool:'Render previews',status:'running'}]},
                context:{used:23173,max:200000,pct:11.6,compressions:0,callsLeft:54,breakdown:[{label:'Tools',tokens:5310},{label:'Messages',tokens:17863}],prov:'exact'},
                cache:{hitSession:81,hitLast:89,expiresAt:now+96000,lastCallAt:now-12000,recost:.12},
                turn:{calls:4,cost:.105,input:35300,output:1300,tps:56,ttfbMs:1150,latencies:[1100,890,1210,1000],prov:'estimate'},
                session:{cost:.66,subCost:.04,savings:.51,total:68110,tools:16},stats:{calls:12,turns:3,avgLatencyS:1.3},
                agents:{main:{role:'Hermes',status:'tool',model:'Claude Sonnet',cost:.66},subs:[{role:'review',status:'done',model:'Claude Sonnet',cost:.04}]},
                sources:{plugin:'ok',db:'ok',log:'ok'},history:{today:totals,week:Object.assign({},totals,{cost:9.05}),yesterday:Object.assign({},totals,{cost:1.9}),lastWeek:Object.assign({},totals,{cost:7.05}),
                    top:[{title:'Sample QML port',src:'Hermes',cost:2.44}]}}},
        claude:{at:now,more:false,progress:{pct:100},live:{idleHideMin:20,sessions:[{id:'p8-cc-fixture',short:'p8-cc',src:'VS Code',project:'Monolith',model:'Sonnet',status:'working',statusProv:'exact',tool:'Read',since:now-34000,ctx:{pct:14,used:28000,max:200000},cost:.31},{id:'p8-cc-alt',short:'p8-alt',src:'CLI',project:'Theme preview',model:'Opus',status:'waiting',waitingFor:'approval',since:now-64000,ctx:{pct:7.4},cost:.05,outEstimated:true}]}}};
}

// Synthetic `local.usage` (core/src/services/ai_usage/local/usage.rs shape): 90 day bins, 24 hour bins, no real titles.
function usage(now) {
    const s = Math.floor(now / 1000), day0 = Math.floor(s / 86400) * 86400;
    const days = Array.from({length: 90}, (_, i) => ({date: new Date((day0 + (i - 89) * 86400) * 1000).toISOString().slice(0, 10), startS: day0 + (i - 89) * 86400}));
    const hours = Array.from({length: 24}, (_, i) => s - (24 - i) * 3600);
    const specs = [
        {env: 'hermes', provider: 'claude', model: 'claude-sonnet-5-5', cost: 1, price: true},
        {env: 'cli', provider: 'claude', model: 'claude-opus-5', cost: 3, price: true},
        {env: 'hermes', provider: 'codex', model: 'gpt-codex', cost: 0, price: false, included: true},
        {env: 'desktop', provider: 'claude', model: 'claude-haiku-5-5', cost: 0, price: false}
    ];
    const row = (b, sp, k) => {
        const n = 1 + (b + k) % 3, base = 1000 * (1 + (b * 7 + k * 3) % 9);
        return {b, env: sp.env, provider: sp.provider, model: sp.model, sessions: n, calls: n * 5,
            input: base, cacheRead: base * 20, cacheWrite: base * 2, output: base / 2, reasoning: 0,
            costUsd: sp.price ? sp.cost * n * 0.1 * (1 + b % 4) : null, priced: sp.price ? n : 0, included: sp.included ? n : 0,
            cacheSavingsUsd: sp.price ? sp.cost * n * 0.05 : null};
    };
    const daily = [], hourly = [];
    for (let b = 0; b < 90; ++b) specs.forEach((sp, k) => { if ((b + k) % 5 !== 4) daily.push(row(b, sp, k)); });
    for (let b = 0; b < 24; ++b) specs.forEach((sp, k) => { if ((b + k) % 4 === 0) hourly.push(row(b, sp, k)); });
    const sessions = Array.from({length: 12}, (_, i) => ({startedAtS: s - i * 7200, env: specs[i % 4].env, provider: specs[i % 4].provider,
        model: specs[i % 4].model, title: 'Fixture session ' + (i + 1), project: 'fixture-project', costUsd: i % 4 === 3 ? null : 0.2 + i / 10,
        input: 1000, output: 500, cacheRead: 20000, cacheWrite: 2000, calls: 6, durationS: 600 + i * 30}));
    return {basis: 'session_started_at', generatedAtS: s, hours, days, hourly, daily, sessions, sessionsTruncated: false, rowsTruncated: false,
        sessionCount: sessions.length, emptySessions: 0, note: ''};
}
