// Preserve the existing model assertions across the raw/compact boundary. The
// ignored Rust unit-test entry point invokes the same shaper as the live command.
import { spawnSync } from 'node:child_process'
import { loadQmlJs } from './qml-js-loader.mjs'

const model = loadQmlJs('P8AgentLiveModel.js')

function probe(op, input) {
  const binary = process.env.AGENT_LIVE_PROBE
  if (!binary) throw new Error('Run the model tests with run-model-tests.sh')
  const result = spawnSync(binary, [
    '--exact', 'services::agent_live::parity::model_probe', '--ignored', '--nocapture',
  ], { input: JSON.stringify({ op, input }), encoding: 'utf8' })
  const line = result.stdout?.match(/^AGENT_LIVE_PROBE:(.*)$/m)
  if (result.status !== 0 || !line) {
    throw new Error(`Rust model probe ${op} failed: ${result.stderr}\n${result.stdout}`, { cause: result.error })
  }
  return JSON.parse(line[1])
}

class LogState {
  constructor() {
    this.events = []
    this.sessions = new Map()
  }

  apply(event) {
    this.events.push(event)
    const { sessions, ...state } = probe('state', this.events)
    Object.assign(this, state)
    for (const id of this.sessions.keys()) if (!Object.hasOwn(sessions, id)) this.sessions.delete(id)
    for (const [id, row] of Object.entries(sessions)) {
      if (this.sessions.has(id)) Object.assign(this.sessions.get(id), row)
      else this.sessions.set(id, row)
    }
  }
}

// Stub the now-typed IPC envelope for old tests that exercise malformed mock
// chunks or observe the pre-parser lines. Parsing and state changes run in Rust.
class LogAccumulator {
  constructor(onLine) {
    this.onLine = onLine
    this.state = new LogState()
    this.cursor = null
    this.stats = { rotations: 0, lines: 0 }
  }

  feed(chunk) {
    if (!chunk) return 'agent.log n/a'
    if (typeof chunk.cursor === 'string') this.cursor = chunk.cursor
    if (chunk.rotated) this.stats.rotations++
    for (const raw of chunk.lines) {
      if (typeof raw !== 'string') continue
      const line = raw.replace(/\r$/, '')
      this.stats.lines++
      this.onLine(line)
      const event = probe('parse', line)
      if (event) this.state.apply(event)
    }
    return chunk.error
  }
}

function resolveIslandSession(entries, procs, terminalPid, islandPid) {
  const raw = entries.map(e => ({
    pid: e.pid, session_id: e.sessionId, surface: e.surface, started_at: e.startedAt === null ? null : e.startedAt / 1000,
    metadata: { chat_id: e.chatId, platform: e.platform },
  }))
  return probe('resolve', { entries: raw, procs, terminalPid, islandPid })
}

function parseSnapshot(raw) {
  const shaped = probe('snapshot', raw)
  if (shaped) {
    // Pure model tests supply the object in insertion order. On the real wire,
    // Rust's raw reply had already sorted these object keys before QML saw them.
    shaped.sessions = Object.fromEntries(Object.keys(raw.sessions ?? {})
      .filter(id => Object.hasOwn(shaped.sessions, id)).map(id => [id, shaped.sessions[id]]))
  }
  return model.formatSnapshot(shaped)
}

export const liveModelProbe = {
  ...model,
  LogState,
  LogAccumulator,
  parseLogLine: line => probe('parse', line),
  parseActiveSessions: entries => probe('entries', entries),
  resolveIslandSession,
  resolveSession: (entries, procs, islandPid) => resolveIslandSession(entries, procs, null, islandPid),
  parseSnapshot,
  parsePlan: raw => model.formatPlan(probe('plan', raw)),
  readSessionAndPlugin: raw => {
    const shaped = probe('shape', {
      now: 0, hermesHome: '/fixture/hermes', islandPid: 1, terminalPid: null, procs: null,
      activeSessions: null, processes: null, snapshots: [], snapshotError: null, plan: null,
      planError: null, log: { cursor: '', lines: [], rotated: false, error: null }, dbBusy: false,
      ...raw,
    })
    return {
      ...shaped, ...model.readPlans(shaped.plan, shaped.planError),
      snapshot: model.formatSnapshot(shaped.snapshot),
    }
  },
  parseBgProcs: (data, procs) => model.parseBgProcs(data, procs?.map(p => p.pid) ?? null),
}
