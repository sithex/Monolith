.pragma library

// Synthetic UI fixture: no account logins, private transcripts, database reads or CLI execution.
function ai(now) {
    const s = now/1000, breakdown = {claude:{costUsd:1.68}, codex:{costUsd:.52}, other:{costUsd:.24}};
    const summary = {estimatedCostUsd:2.44, totalTokens:1530248, cacheReadShare:.82, byProvider:breakdown,
        models:[{name:'Claude Sonnet',family:'claude',estimatedCostUsd:1.68},{name:'GPT Codex',family:'codex',estimatedCostUsd:.52}],
        projects:[{name:'Monolith fixture',family:'claude',estimatedCostUsd:1.68}]};
    const p = {usedSessions:12, pricedSessions:8, includedSessions:4, subagentSessions:3, emptySessions:2, avgCostUsd:.305,
        medianCostUsd:.23,maxCostUsd:.66,costPerCallUsd:.032,cacheHitRate:.82,promptTokens:100000,cacheReadTokens:82000,
        cacheWriteTokens:6000,inputTokens:12000,apiCalls:142,toolCalls:90,messages:240,outputTokens:4200,reasoningTokens:1800,
        avgDurationS:900,totalDurationS:10800,sources:[{name:'tui',sessions:8,costUsd:1.68},{name:'subagent',sessions:4,costUsd:.76}],
        topSessions:[{title:'Sample port investigation',model:'Claude Sonnet',family:'claude',estimatedCostUsd:.66,promptTokens:41412,outputTokens:2104,apiCallCount:12,durationS:940}]};
    const period = {today:summary,week:Object.assign({},summary,{estimatedCostUsd:9.05}),month:Object.assign({},summary,{estimatedCostUsd:24.45})};
    const bucket = (i,startS) => ({startS, date:new Date(startS*1000).toISOString().slice(0,10), estimatedCostUsd:i%7/6, totalTokens:i*2053,sessions:i%4,
        byProvider:{claude:{costUsd:i%3/8},codex:{costUsd:i%5/8},other:{costUsd:i%2/8}}});
    const totals = {cost:2.44, tokens:1530248, sessions:12, calls:142};
    return {account:{accounts:[{provider:'anthropic',plan:'Max',windows:[{label:'Session',used_percent:43,resets_at:new Date(now+9710000).toISOString()},{label:'Weekly',used_percent:36,resets_at:new Date(now+350000000).toISOString()}]},
        {provider:'openai-codex',plan:'Plus',windows:[{label:'Session',used_percent:20,resets_at:new Date(now+14510000).toISOString()},{label:'Weekly',used_percent:49,resets_at:new Date(now+280000000).toISOString()}]}]},
        local:{available:true,dashboard:{periodBasis:'session_started_at',periods:period,hours:Array.from({length:24},(_,i)=>bucket(i,s+(i-23)*3600)),
            days:Array.from({length:91},(_,i)=>bucket(i,s+(i-90)*86400)),activity:{estimatedCostUsd:48,activeDays:58,streak:6,busiestDay:{date:'2026-11-22',costUsd:5.78}},
            active:[{project:'Monolith',model:'Claude Sonnet',family:'claude',startedAtS:s-1480,lastActivityAtS:s-32,outputTokens:4211,costUsd:.66}]},
            insights:{periodBasis:'session_started_at',periods:{today:p,week:p,month:p}}},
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
