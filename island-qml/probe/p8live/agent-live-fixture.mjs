// Synthetic input at the raw command boundary. No user data is used.
import { readFileSync, writeFileSync } from 'node:fs'
import { execFileSync } from 'node:child_process'
import { performance } from 'node:perf_hooks'
import { loadQmlJs } from './qml-js-loader.mjs'

const mode = process.argv[2]
const baseline = mode === 'capture' || mode === 'benchmark'
const source = baseline
  ? execFileSync('git', ['show', 'cebb53b:island-qml/qml/views/P8AgentLiveModel.js'], { cwd: new URL('../../../', import.meta.url), encoding: 'utf8' })
  : undefined
const model = loadQmlJs('P8AgentLiveModel.js', source)
const golden = new URL('../../../core/tests/fixtures/agent_live/views.json', import.meta.url)
const now = Date.UTC(2026, 10, 4, 12)
const timestamp = at => new Date(at).toISOString().slice(0, -1).replace('T', ' ').replace('.', ',')
const linesFor = (i, at, sid = 'fixture-main') => [
  `${timestamp(at)} INFO [${sid}] agent.conversation_loop: API call #${i}: model=claude-opus-5-5 provider=anthropic in=${12345 + i} out=500 total=${12845 + i} latency=1.5s cache=12000/${12345 + i} (97%) write=123 id=msg_${i}`,
  `${timestamp(at + 1)} INFO [${sid}] agent.tool_executor: Tool fixture.read completed (0.25s)`,
  `${timestamp(at + 2)} INFO [${sid}] agent.conversation_loop: Turn ended: reason=complete`,
]
const full = Array.from({ length: 15000 }, (_, i) =>
  linesFor(i, now - (15000 - i) * 1000, i % 3 ? 'fixture-main' : `fixture-${i % 250}`)).flat()
const wholeLog = full.join('\n') + '\n'
// The benchmark also measures the actual first-open tail budget.
const tail = Buffer.from(wholeLog).subarray(-512 * 1024).toString().split('\n').slice(1, -1)
const main = {
  status: 'tool', model: 'claude-opus-5-5', updated_at: now,
  started_at: now - 5e6,
  turn: { started_at: now - 30e3, calls: 3, input: 100, output: 2000, cache_read: 80000, cache_write: 5000, cost_usd: 0.5 },
  current_tool: { name: 'fixture.read', preview: 'fixture\u0007\n' + 'é'.repeat(49) + '🚀 checklist', started_at: now - 5e3 },
  steps: [{ tool: 'read', status: 'ok', ms: 40 }, { tool: 'review', status: 'running' }],
  last_call: { in: 100, out: 300, cache_read: 80000, cache_write: 5000, prompt: 85100, ttfb_ms: 900, latency_ms: 4000, at: now - 2e3 },
  context: { used: 85100, max: 1000000, pct: 8.51, breakdown: { system: 100, tool_results: 85000 } },
  prompt_history: [59000, 70000, 85100],
  tools_by_name: { read: 9, review: 4 },
  session: { calls: 5, input: 10, output: 900, cache_read: 40000, cache_write: 3000, cost_usd: 0.04, tools: 4 },
  subagents: [{ id: 'fixture-child', goal: 'Review 仮'.repeat(12), role: 'reviewer', status: 'running', started_at: now - 60e3 }],
}
const snapshots = Array.from({ length: 8 }, (_, i) => {
  const pid = 101 + i
  const sessions = Object.fromEntries(Array.from({ length: 60 }, (_, j) => [`fixture-${i}-${j}`, { ...main, status: 'idle', updated_at: now - 10e3 }]))
  if (!i) Object.assign(sessions, {
    'fixture-main': { ...main, continued_to: 'fixture-cont' },
    'fixture-cont': { ...main, continued_from: 'fixture-main' },
    'fixture-child': { ...main, parent_session_id: 'fixture-main', status: 'idle', role: 'reviewer', goal: 'Review output' },
  })
  return { pid, alive: true, mtimeMs: now - i * 10, data: { pid, written_at: now, sessions } }
})
const active = (sid, pid = 101) => ({ entries: [{ pid, session_id: sid, surface: 'tui', started_at: now - 10e3 }] })
const row = id => ({
  id, title: 'Fixture 東京\u0007summary', model: 'claude-opus-5-5', calls: 20,
  input: 44, output: 13641, cacheRead: 877934, cacheWrite: 117175, cost: 1.03, tools: 17,
  startedAt: now - 3600e3, endedAt: null, lastActivityAt: now - 5e3, lastSeen: now - 5e3,
})
const dbFor = id => ({
  live: row(id), chain: [id], children: [row('fixture-child')],
  tasks: [{ task: 'background_review', model: 'claude-opus-5-5', calls: 4, cost: 0.18 }],
  delegations: [{ id: 'd1', state: 'running', dispatchedAt: now - 120e3, completedAt: null, goals: ['Review fixture'] }],
  newestTopLevel: null, toolsByName: [{ name: 'fixture.read', n: 9 }], turns: 6,
})
const plan = (pct, fetchedAt = now) => [{
  provider: 'anthropic', fetched_at: fetchedAt,
  windows: [{ label: 'Current session', used_percent: pct, reset_at: now + 1800e3, scope: 'session' }],
}, {
  provider: 'openai-codex', fetched_at: fetchedAt,
  windows: [{ label: 'Weekly', used_percent: 80, reset_at: now + 86400e3 }],
}]
const procs = [{ pid: 100, ppid: 50, exe: 'fixture-terminal' },
  ...snapshots.map(s => ({ pid: s.pid, ppid: 100, exe: 'fixture-python' })),
  ...Array.from({ length: 250 }, (_, i) => ({ pid: 1000 + i, ppid: 1, exe: 'fixture-sleep' }))]
const emptyLog = { cursor: 'fixture:tail', lines: [], rotated: false, error: null }
const base = {
  now, hermesHome: '/fixture/hermes', islandPid: 50, terminalPid: 100, procs,
  activeSessions: active('fixture-main'), activeSessionsError: null,
  processes: [{ parent_session_id: 'fixture-main', pid: 1001, command: '"/fixture/my worker.exe" args', started_at: now - 6000 }],
  snapshots, snapshotError: null, plan: plan(83), planError: null, log: emptyLog,
  db: null, dbError: null, dbBusy: false, history: null, historyError: null,
}
const other = { activeSessions: active('fixture-1-0', 102) }
const history = {
  days: [{ d: '2026-11-04', sessions: 3, tokens: 1000, cost: 2, subCost: 0.5 }],
  models: [{ d: '2026-11-04', model: 'claude-opus-5-5', cost: 2, tokens: 1000 }],
  top: [{ id: 'fixture-main', title: 'Fixture 東京', cost: 2, segments: 2 }], savings: 12,
}
const chunk = (cursor, lines, rotated = false) => ({ ...emptyLog, cursor, lines, rotated })
const missing = {
  ...base, now: now + 9000, activeSessions: null, procs: null, processes: null, snapshots: [],
  activeSessionsError: 'not found', snapshotError: 'not found', plan: null, planError: 'not found',
  log: { ...emptyLog, cursor: '', error: 'agent.log not found' }, dbError: 'state.db not found',
}
// Exercise ranking across live surfaces and timestamp units. Replace the
// retained main session's completed turn costs with a price-sensitive sample.
const pricedActive = { entries: [
  { pid: 103, session_id: 'fixture-gateway', surface: 'gateway:local', started_at: (now + 3000) / 1000 },
  { pid: 102, session_id: 'fixture-older-tui', surface: 'tui', started_at: now + 1000 },
  { pid: 101, session_id: 'fixture-main', surface: 'tui', started_at: (now + 2000) / 1000 },
] }
const pricedLog = Array.from({ length: 50 }, (_, i) => i).flatMap(i => {
  const [call, , end] = linesFor(15001 + i, now + 10020 + i * 10)
  return [call.replace(/in=.* latency=/, 'in=100 out=0 total=100 latency=')
    .replace(/ cache=.* id=/, ' cache=100/100 (100%) write=100 id='), end]
})
pricedLog.push(linesFor(15051, now + 11e3)[0]
  .replace(/in=.* latency=/, 'in=500 out=0 total=500 latency=')
  .replace(/ cache=.* id=/, ' id='))
const rankedSnapshot = {
  pid: 101, alive: true, mtimeMs: now, data: { pid: 101, written_at: now / 1000, sessions: {
    'fixture-older': { updated_at: now - 10e3, status: 'idle' },
    'fixture-newest': { first_seen: now / 1000, status: 'thinking', model: main.model },
    'fixture-sub': { parent_session_id: 'fixture-newest', updated_at: now + 1000, status: 'idle' },
  } },
}
const ticks = [
  ['cold', 'live', [
    { ...base, log: chunk('fixture:tail', tail) },
    { ...base, now: now + 1, db: dbFor('fixture-main') },
  ]],
  ['incremental', 'live', [{ ...base, now: now + 1000, log: chunk('fixture:next', linesFor(15000, now + 10).slice(0, 2)), db: dbFor('fixture-main') }]],
  ['busy-last-good', 'live', [{ ...base, now: now + 2000, log: chunk('fixture:next', []), dbBusy: true, dbError: 'db busy' }]],
  ['switch-and-re-request', 'live', [
    { ...base, ...other, now: now + 3000, log: chunk('fixture:next', []), db: dbFor('fixture-main') },
    { ...base, ...other, now: now + 3001, log: chunk('fixture:next', []), db: dbFor('fixture-1-0') },
  ]],
  ['history-and-peak', 'history', [{ ...base, ...other, now: now + 4000, log: chunk('fixture:next', []), plan: plan(95), history, db: dbFor('fixture-1-0') }]],
  ['history-busy', 'history', [{ ...base, ...other, now: now + 5000, log: chunk('fixture:next', []), plan: plan(95), dbBusy: true, historyError: 'db busy' }]],
  ['stale-plan', 'live', [{ ...base, ...other, now: now + 6000, log: chunk('fixture:next', []), plan: plan(95, now - 30 * 60e3), db: dbFor('fixture-1-0') }]],
  ['rotate', 'live', [{
    ...base, ...other, now: now + 7000, snapshots: [], log: chunk('fixture:rotated', [
      ...linesFor(1777, now + 6000, 'fixture-1-0'),
      `${timestamp(now + 6500)} WARNING [fixture-1-0] agent.conversation_loop: Retrying API call: 429 rate limit`,
      linesFor(1, now + 6800, 'fixture-1-0')[0],
    ], true), db: dbFor('fixture-1-0'),
  }]],
  ['missing', 'live', [missing]],
  ['cursor-reset', 'live', [
    { ...base, ...other, now: now + 10000, snapshots: [], log: chunk('fixture:new', linesFor(2, now + 9000, 'fixture-1-0').slice(0, 1)) },
    { ...base, ...other, now: now + 10001, snapshots: [], log: chunk('fixture:new', []), db: dbFor('fixture-1-0') },
  ]],
  ['mixed-timestamps-and-priced-turns', 'live', [
    { ...base, now: now + 12000, activeSessions: pricedActive, snapshots: [], log: chunk('fixture:priced', pricedLog) },
    { ...base, now: now + 12001, activeSessions: pricedActive, snapshots: [], log: chunk('fixture:priced', []), db: dbFor('fixture-main') },
  ]],
  ['snapshot-recency-without-active-session', 'live', [
    { ...base, now: now + 13000, activeSessions: null, snapshots: [rankedSnapshot], log: chunk('fixture:priced', []) },
    { ...base, now: now + 13001, activeSessions: null, snapshots: [rankedSnapshot], log: chunk('fixture:priced', []) },
  ]],
]

// The bridge serializes sorted object keys with serde_json before QML parses them.
function wire(value) {
  if (Array.isArray(value)) return value.map(wire)
  if (value && typeof value === 'object') return Object.fromEntries(Object.keys(value).sort().map(k => [k, wire(value[k])]))
  return value
}

async function views(inputs = ticks) {
  let pending
  let blocks = []
  const feed = new model.AgentLiveFeed({
    [baseline ? 'raw' : 'poll']: async () => {
      if (!pending.length) throw new Error('unexpected request')
      return wire(pending.shift())
    },
    blocks: async op => {
      if (op.type === 'set') blocks = structuredClone(op.blocks)
      return { blocks: structuredClone(blocks) }
    },
  })
  const result = []
  for (const [name, page, requests] of inputs) {
    pending = [...requests]
    const { view, active, requests: count } = await feed.tick(page)
    if (pending.length) throw new Error(`unused requests in ${name}`)
    result.push({ name, view, active, requests: count, blocks: structuredClone(blocks) })
  }
  return result
}

function benchmark() {
  const steady = { ...base, log: chunk('fixture:steady', linesFor(15000, now + 10)), db: dbFor('fixture-main') }
  const normalized = model.readSessionAndPlugin(wire(steady))
  const log = new model.LogAccumulator()
  log.feed({ ...emptyLog, lines: tail })
  const input = { ...normalized, log: log.state, db: steady.db, blocks: [], bgProcs: model.parseBgProcs(base.processes, procs) }
  const opts = { ...model.VIEW_DEFAULTS, now, page: 'live' }
  // Session identification is a subset of the combined snapshot/plan/session stage.
  const stages = {
    coldWholeLog: () => new model.LogAccumulator().feed({ ...emptyLog, lines: full }),
    coldTailLog: () => new model.LogAccumulator().feed({ ...emptyLog, lines: tail }),
    steadyLog: () => log.feed(steady.log),
    resolve: () => model.resolveIslandSession(model.parseActiveSessions(base.activeSessions), procs, 100, 50),
    resolveAndNormalize: () => model.readSessionAndPlugin(base),
    bgAndBlocks: () => {
      model.parseBgProcs(base.processes, procs)
      model.updateBlocks([], normalized.plan)
    },
    buildView: () => model.buildView(input, opts),
    decodeColdTail: () => JSON.parse(coldJson),
    decodeSteady: () => JSON.parse(steadyJson),
  }
  const coldJson = JSON.stringify(ticks[0][2][0])
  const steadyJson = JSON.stringify(steady)
  console.log(`log ${Buffer.byteLength(wholeLog)} bytes, ${full.length} lines; tail ${tail.length} lines; steady ${steady.log.lines.length} lines; JSON cold ${Buffer.byteLength(coldJson)} B, steady ${Buffer.byteLength(steadyJson)} B`)
  measure(stages, { coldWholeLog: 1, coldTailLog: 5 })
}

function measure(stages, batches = {}) {
  for (const [name, stage] of Object.entries(stages)) {
    const batch = batches[name] ?? 40
    const samples = []
    for (let i = 0; i < 25; i++) {
      const start = performance.now()
      for (let j = 0; j < batch; j++) stage()
      if (i >= 4) samples.push((performance.now() - start) / batch)
    }
    samples.sort((a, b) => a - b)
    console.log(`${name.padEnd(21)} median ${samples[10].toFixed(4)} ms  p95 ${samples[19].toFixed(4)} ms`)
  }
}

function benchmarkCompact({ replies, stress }) {
  const cold = replies[0][2][0]
  const steady = replies[1][2][0]
  const coldJson = JSON.stringify(cold)
  const steadyJson = JSON.stringify(steady)
  const plan = model.readPlans(steady.plan, steady.planError)
  const input = {
    ...steady, ...plan, snapshot: model.formatSnapshot(steady.snapshot),
    log: model.decodeLogSessions(steady.logSessions), blocks: [],
    bgProcs: model.parseBgProcs(steady.processes, steady.processPids),
  }
  const opts = { ...model.VIEW_DEFAULTS, now, page: 'live' }
  console.log(`JSON cold ${Buffer.byteLength(coldJson)} B, steady ${Buffer.byteLength(steadyJson)} B`)
  measure({
    coldWholeLog: () => model.decodeLogSessions(stress.logSessions),
    coldTailLog: () => model.decodeLogSessions(cold.logSessions),
    steadyLog: () => model.decodeLogSessions(steady.logSessions),
    normalize: () => {
      model.formatSnapshot(steady.snapshot)
      model.readPlans(steady.plan, steady.planError)
    },
    bgAndBlocks: () => {
      model.parseBgProcs(steady.processes, steady.processPids)
      model.updateBlocks([], plan.plan)
    },
    buildView: () => model.buildView(input, opts),
    decodeColdTail: () => JSON.parse(coldJson),
    decodeSteady: () => JSON.parse(steadyJson),
  })
}

switch (mode) {
  case 'capture':
    writeFileSync(golden, JSON.stringify(await views(), null, 2) + '\n')
    break
  case 'inputs':
    process.stdout.write(JSON.stringify(wire(ticks)))
    break
  case 'inputs-stress':
    process.stdout.write(JSON.stringify(wire([['cold', 'live', [{
      ...ticks[0][2][0], log: chunk('fixture:stress', full),
    }]]])))
    break
  case 'benchmark':
    benchmark()
    break
  case 'benchmark-compact':
    benchmarkCompact(JSON.parse(readFileSync(0, 'utf8')))
    break
  case 'compare': {
    const { deepStrictEqual } = await import('node:assert/strict')
    const expected = JSON.parse(readFileSync(golden, 'utf8'))
    const actual = await views(JSON.parse(readFileSync(0, 'utf8')))
    // `view.picker` (the Live session picker) is post-port: the golden predates it, and core
    // `picker_lists_recent_open_chats_and_honours_a_pin_until_it_closes` covers its content.
    for (const { name, view } of actual) {
      if (!view.picker || !Array.isArray(view.picker.candidates)) throw new Error(`${name}: view.picker missing`)
      delete view.picker
    }
    deepStrictEqual(JSON.parse(JSON.stringify(actual)), expected)
    console.log(`Agent Live parity: ${actual.length} ticks deep-equal to the pre-port views`)
    break
  }
  default:
    throw new Error('expected capture, inputs, inputs-stress, benchmark, benchmark-compact or compare')
}
