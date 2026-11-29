// Compare recorded in-frame QML property values to the Tauri dependency's actual generator.
// Usage: node island-qml/scripts/p14n/compare-swatch.mjs PROBE_LOG [...]
import fs from 'node:fs';
import assert from 'node:assert/strict';
import { spring } from '../../../island-tauri/node_modules/motion-dom/dist/es/animation/generators/spring.mjs';

assert(process.argv.length >= 3, 'pass one or more probe logs');
for (const path of process.argv.slice(2)) {
  const rows = [...fs.readFileSync(path, 'utf8').matchAll(/P14N FRAME (.*)/g)].map(match => JSON.parse(match[1]));
  const scale = spring({ stiffness: 420, damping: 22, keyframes: [.45, 1] });
  const radius = spring({ stiffness: 420, damping: 22, keyframes: [28, 16] });
  assert(rows.length >= 10, 'too few observed frames');
  assert(rows.some(([, s]) => s > 1.04), 'missing spring overshoot');
  assert.deepEqual(rows.at(-1).slice(1), [1, 16, 1], 'did not reach the end pose');
  const errors = rows.map(([t, s, r]) => [Math.abs(s - scale.next(t).value), Math.abs(r - radius.next(t).value)]);
  const [ds, dr] = [0, 1].map(i => Math.max(...errors.map(e => e[i])));
  console.log(`${path}: ${rows.length} frames, max scale error ${ds}, max radius error ${dr}px`);
  assert(ds <= .005 && dr <= .5, 'spring outside Motion rest tolerances');
}
