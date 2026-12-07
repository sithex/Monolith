// Loads the QML-side JS models (P8AgentLiveModel.js / P8ClaudeCodeModel.js) in node so the existing
// Tauri model tests can run against them unchanged. `.pragma library` / `.import` are QML-only directives.
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import vm from 'node:vm'
const views = fileURLToPath(new URL('../../qml/views/', import.meta.url))
const cache = new Map()
const MAP = { 'ui/views/agent-live-model.ts': 'P8AgentLiveModel.js', 'ui/views/claude-code-model.ts': 'P8ClaudeCodeModel.js' }
export function loadQmlJs (name, source) {
  if (source === undefined && cache.has(name)) return cache.get(name)
  let src = source ?? readFileSync(views + name, 'utf8')
  const imports = [...src.matchAll(/^\.import "([^"]+)" as (\w+)$/gm)]
  src = src.replace(/^\.(pragma|import) .*$/gm, '')
  const names = [...src.matchAll(/^(?:async function|function\*?|class|const|let|var) (\w+)/gm)].map(m => m[1])
  const ctx = {}
  for (const [, file, alias] of imports) ctx[alias] = loadQmlJs(file)
  const keys = Object.keys(ctx)
  const fn = vm.runInThisContext(`(function(${keys.join(',')}){${src}\nreturn {${names.join(',')}}})`, { filename: name })
  const exp = fn(...keys.map(k => ctx[k]))
  if (source === undefined) cache.set(name, exp)
  return exp
}
export function load (path) {
  if (!MAP[path]) throw new Error('qml-js-loader: no QML port for ' + path)
  return loadQmlJs(MAP[path])
}
