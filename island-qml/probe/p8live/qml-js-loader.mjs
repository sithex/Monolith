// Loads the QML-side JS models (P8AgentLiveModel.js / P8ClaudeCodeModel.js) in node for the
// model tests. `.pragma library` / `.import` are QML-only directives.
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import vm from 'node:vm'
const views = fileURLToPath(new URL('../../qml/views/', import.meta.url))
const cache = new Map()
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
