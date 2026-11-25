// Run: node island-qml/qml/notices/NoticeModel.test.mjs   (pure logic only; no Qt needed)
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const src = readFileSync(fileURLToPath(new URL('./NoticeModel.js', import.meta.url)), 'utf8')
  .replace(/^\.pragma library\s*$/m, '');
const M = new Function(`${src}; return { revBefore, revNewer, acceptState, nextPreviewEvent, previewTarget,
  previewLabel, previewSubtitle, errorMessage, createStore, find, count, applyReceived, applyClosed,
  applySnapshot, ERROR_MS, NOTIFICATION_CAPACITY };`)();

const n = (id, rev, extra = {}) => ({ id, rev, title: `t${id}`, appName: 'App', receivedAt: rev, ...extra });
const st = (rev, mode = 'still', hoverCause = null) => ({ rev, mode, hoverCause, terminalStarted: false });
const tests = [];
const test = (name, fn) => tests.push([name, fn]);

test('constants match Tauri', () => {
  assert.equal(M.ERROR_MS, 8000);
  assert.equal(M.NOTIFICATION_CAPACITY, 200);
});

test('state only advances to a strictly newer rev, wrapping u32', () => {
  const a = st(5);
  assert.equal(M.acceptState(a, st(5)), a);
  assert.equal(M.acceptState(a, st(4)), a);
  assert.equal(M.acceptState(a, st(6)).rev, 6);
  assert.equal(M.acceptState(null, st(1)).rev, 1);
  assert.equal(M.acceptState(st(0xffffffff), st(0)).rev, 0); // wraps forward
  assert.equal(M.acceptState(a, null), a);
});

test('preview event follows notification cause and clears on leaving hover', () => {
  let ev = M.nextPreviewEvent(null, st(1, 'hover', { type: 'notification', id: 'a' }));
  assert.deepEqual(ev, { type: 'notification', id: 'a' });
  ev = M.nextPreviewEvent(ev, st(2, 'hover', { type: 'pointer' }));
  assert.deepEqual(ev, { type: 'notification', id: 'a' }); // kept, as the Tauri ref
  ev = M.nextPreviewEvent(ev, st(3, 'hover', { type: 'notification', id: 'b' }));
  assert.equal(ev.id, 'b');
  assert.equal(M.nextPreviewEvent(ev, st(4, 'large')), null);
  assert.equal(M.nextPreviewEvent(ev, st(4, 'still')), null);
});

test('preview target, label and subtitle', () => {
  assert.equal(M.previewTarget(null), 'terminal');
  assert.equal(M.previewTarget({ appName: 'Agents' }), 'agents');
  assert.equal(M.previewTarget({ appName: 'Firefox' }), 'notifications');
  assert.equal(M.previewLabel(null, false), 'Open terminal');
  assert.equal(M.previewLabel(null, true), 'Resume terminal');
  assert.equal(M.previewLabel({ title: 'Hi' }, true), 'Hi');
  assert.equal(M.previewSubtitle(null), 'Your session, one click away \u2197');
  assert.equal(M.previewSubtitle({ appName: 'Agents' }), 'Agents \u2197');
});

test('error message matches Error.message / String(error)', () => {
  assert.equal(M.errorMessage({ code: 'internal', message: 'boom' }), 'boom');
  assert.equal(M.errorMessage('plain'), 'plain');
  assert.equal(M.errorMessage(null), 'null');
  assert.equal(M.errorMessage(42), '42');
});

test('received: stale or tombstoned rows never win; newer replaces', () => {
  const s = M.createStore();
  assert.ok(M.applyReceived(s, n('a', 5)));
  assert.ok(!M.applyReceived(s, n('a', 5)));
  assert.ok(!M.applyReceived(s, n('a', 4)));
  assert.ok(M.applyReceived(s, n('a', 6, { title: 'new' })));
  assert.equal(M.find(s, 'a').title, 'new');
  assert.ok(M.applyClosed(s, { id: 'a', rev: 7 }));
  assert.equal(M.find(s, 'a'), null);
  assert.ok(!M.applyReceived(s, n('a', 6))); // no resurrection
  assert.ok(M.applyReceived(s, n('a', 8)));
});

test('closed: older close does not remove a newer row', () => {
  const s = M.createStore();
  M.applyReceived(s, n('a', 10));
  assert.ok(!M.applyClosed(s, { id: 'a', rev: 9 }));
  assert.ok(M.find(s, 'a'));
});

test('snapshot replaces the ring and gates older events', () => {
  const s = M.createStore();
  M.applyReceived(s, n('old', 1));
  assert.ok(M.applySnapshot(s, { rev: 20, items: [n('x', 15), n('y', 18)] }));
  assert.equal(M.find(s, 'old'), null);
  assert.ok(M.find(s, 'x') && M.find(s, 'y'));
  assert.ok(!M.applyReceived(s, n('z', 19)));
  assert.ok(M.applyReceived(s, n('z', 21)));
  assert.ok(!M.applySnapshot(s, { rev: 20, items: [] }));
});

test('capacity evicts the oldest receivedAt', () => {
  const s = M.createStore();
  for (let i = 0; i < M.NOTIFICATION_CAPACITY + 3; i++) M.applyReceived(s, n(`n${i}`, i + 1));
  assert.equal(M.count(s), M.NOTIFICATION_CAPACITY);
  assert.equal(M.find(s, 'n0'), null);
  assert.ok(M.find(s, 'n202'));
});

let failed = 0;
for (const [name, fn] of tests) {
  try { fn(); console.log(`ok   ${name}`); } catch (e) { failed++; console.log(`FAIL ${name}\n${e.stack}`); }
}
process.exit(failed ? 1 : 0);
