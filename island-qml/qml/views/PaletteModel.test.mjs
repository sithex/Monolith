// Run: node --test island-qml/qml/views/PaletteModel.test.mjs   (pure logic only; no Qt needed)
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const src = readFileSync(fileURLToPath(new URL('./PaletteModel.js', import.meta.url)), 'utf8')
  .replace(/^\.pragma library\s*$/m, '');
const M = new Function(`${src}; return { TIER, parseDuration, formatDuration, calculate, commandRow, match, rank,
  rowsFor, templateItems, indexOfId, step, markup };`)();

const MIN = 60000;
const idle = { countdownStatus: 'idle', pomodoroStatus: 'idle', stopwatchStatus: 'idle' };
const ctx = (extra = {}) => ({
  timer: idle,
  mixer: { available: true, defaultSink: 'b', sinks: [{ name: 'a', description: 'HDMI' }, { name: 'b', description: 'Headphones', muted: false }] },
  brightness: { available: true, displays: [{ name: 'eDP-1', label: 'Laptop', percent: 40 }, { name: 'DP-1', label: 'Desk', percent: null }] },
  scratchpad: { available: true, notes: [] },
  newNoteId: 'nabc',
  clipsReady: true,
  clips: [
    { id: 'c1', kind: 'text', preview: 'hello  world', sourceApp: 'Firefox' },
    { id: 'c2', kind: 'text', preview: 'Discord invite', sourceApp: 'Kate' },
    { id: 'c3', kind: 'text', preview: 'older', sourceApp: 'Discord' },
  ],
  ...extra,
});
const ops = (row) => row.calls.map((c) => c.args.op);
const item = (id, label, extra = {}) => ({ id, label, group: 'Pages', kind: 'view', ...extra });
const ids = (rows) => rows.map((r) => r.item.id);

test('durations', () => {
  const good = { '15m': 15 * MIN, '90s': 90000, '1h30': 90 * MIN, '1h30m': 90 * MIN, '1h 5m 10s': 3910000, '1.5h': 90 * MIN,
    15: 15 * MIN, '2 hours': 120 * MIN, '15 min': 15 * MIN, '1M30': 90000, '0m': 0 };
  for (const [text, ms] of Object.entries(good)) assert.equal(M.parseDuration(text), ms, text);
  for (const bad of ['', 'abc', '15x', '5m1h', '10s5', '1m2m', '-5m', '1:30', '15m soon', '1..5h', '.', '1'.repeat(60) + '!']) assert.equal(M.parseDuration(bad), null, bad);
  assert.equal(M.formatDuration(15 * MIN), '15 minutes');
  assert.equal(M.formatDuration(3661000), '1 hour 1 minute 1 second');
});

test('calculator: precedence, brackets, decimals, percent', () => {
  const sums = { '128*4': '512', '2+3*4': '14', '(2+3)*4': '20', '10-4-3': '3', '100/10/2': '5', '-3+5': '2', '2*-3': '-6',
    '--4': '4', '0.1+0.2': '0.3', '0.1+0.2-0.3': '0', '.5*4': '2', '5.*2': '10', '1/3': '0.333333333333333', '50%': '0.5', '200*10%': '20',
    '200+10%': '220', '200-10%': '180', '10%+5': '5.1', '-(2+1)*2': '-6', '3x4': '12', '3 x (4)': '12', '6÷2×5': '15', '9−4': '5',
    '((1))': '1', '0*-1': '0', '9007199254740991': '9007199254740991' };
  for (const [text, want] of Object.entries(sums)) {
    const got = M.calculate(text);
    assert.equal(got.ok ? got.text : got.error, want, text);
  }
});

test('calculator: errors are named, nothing is evaluated', () => {
  const bad = { '1/0': /zero/, '5/(3-3)': /zero/, '128*': /Finish/, '(1+2': /bracket/, '1+2)': /too many/, '2(3)': /before \(/, '1,5+2': /point/,
    '1..2': /before/, 'alert(1)': /Use numbers/, '2**3': /near \*/, '1e5': /Use numbers/, '': /Finish/ };
  for (const [text, want] of Object.entries(bad)) {
    const got = M.calculate(text);
    assert.equal(got.ok, false, text);
    assert.match(got.error, want, text);
  }
  assert.match(M.calculate(Array(40).fill('9999999999').join('*')).error, /too large/);
});

test('timer sets and starts, and cancels what is in the way', () => {
  const row = M.commandRow('timer 15m', ctx());
  assert.equal(row.kind, 'command');
  assert.equal(row.label, 'Start a timer for 15 minutes');
  assert.deepEqual(ops(row), [{ type: 'setCountdown', durationMs: 15 * MIN }, { type: 'start', kind: 'countdown' }]);
  for (const status of ['running', 'paused', 'finished']) {
    const busy = M.commandRow('TIMER 90s', ctx({ timer: { ...idle, countdownStatus: status } }));
    assert.deepEqual(ops(busy)[0], { type: 'cancel', kind: 'countdown' });
    assert.equal(busy.detail !== '', status !== 'finished');
  }
  for (const bad of ['timer ', 'timer soon', 'timer 0s', 'timer 25h', 'timer 5m 1h']) assert.equal(M.commandRow(bad, ctx()).kind, 'hint', bad);
  assert.equal(M.commandRow('timer', ctx()), null);
});

test('focus configures only when it can', () => {
  const row = M.commandRow('focus 45m', ctx());
  assert.deepEqual(ops(row), [
    { type: 'configurePomodoro', focusMs: 45 * MIN, shortBreakMs: 5 * MIN, longBreakMs: 15 * MIN, rounds: 4, autoStart: false },
    { type: 'start', kind: 'pomodoro' },
  ]);
  const again = M.commandRow('focus 1h', ctx({ timer: { ...idle, pomodoroStatus: 'running' } }));
  assert.deepEqual(ops(again)[0], { type: 'cancel', kind: 'pomodoro' });
  assert.match(M.commandRow('focus 45m', ctx({ timer: { ...idle, countdownStatus: 'paused' } })).label, /Stop the timer/);
  assert.match(M.commandRow('focus 45m', ctx({ timer: { ...idle, stopwatchStatus: 'running' } })).label, /Stop the stopwatch/);
  for (const bad of ['focus 30s', 'focus 5h', 'focus x']) assert.equal(M.commandRow(bad, ctx()).kind, 'hint', bad);
});

test('volume and brightness are held to what the services accept', () => {
  assert.deepEqual(ops(M.commandRow('vol 35', ctx())), [{ type: 'sinkVolume', name: 'b', percent: 35 }]);
  assert.deepEqual(ops(M.commandRow('volume 34.6%', ctx())), [{ type: 'sinkVolume', name: 'b', percent: 35 }]);
  const loud = M.commandRow('vol 900', ctx());
  assert.equal(ops(loud)[0].percent, 150);
  assert.match(loud.label, /150%/);
  assert.deepEqual(ops(M.commandRow('brightness 300', ctx())), [
    { type: 'drag', name: 'eDP-1', percent: 100 }, { type: 'release', name: 'eDP-1' }]);
  for (const bad of ['vol loud', 'vol -5', 'vol 3 5', 'brightness ', 'brightness +1']) assert.equal(M.commandRow(bad, ctx()).kind, 'hint', bad);
  assert.match(M.commandRow('vol 5', ctx({ mixer: null })).label, /No sound output/);
  assert.match(M.commandRow('brightness 5', ctx({ brightness: null })).label, /No screen/);
});

test('note, calc and clip', () => {
  assert.deepEqual(ops(M.commandRow('note  buy coffee ', ctx())), [{ type: 'create', id: 'nabc' }, { type: 'edit', id: 'nabc', body: 'buy coffee' }]);
  assert.equal(M.commandRow('note ', ctx()).kind, 'hint');
  assert.equal(M.commandRow('note x', ctx({ scratchpad: null })).kind, 'hint');
  for (const text of ['calc 128*4', '128*4', ' 128 * 4 ']) {
    assert.deepEqual(M.commandRow(text, ctx()).calls, [{ command: 'terminal_copy', args: { text: '512' } }], text);
  }
  assert.match(M.commandRow('128*', ctx()).label, /Finish/);
  assert.match(M.commandRow('5/0', ctx()).label, /zero/);
  for (const search of ['1080', '-5', '50%', 'constructor x', 'music']) assert.equal(M.commandRow(search, ctx()), null, search);
  assert.deepEqual(M.commandRow('clip discord', ctx()).calls, [{ command: 'clipboard_copy', args: { id: 'c2' } }]);
  assert.match(M.commandRow('clip nothing', ctx()).label, /No clip contains/);
  assert.match(M.commandRow('clip discord', ctx({ clipsReady: false })).label, /Loading/);
  assert.deepEqual(ids(M.rowsFor('clip discord', [item('clip:c2', 'Discord invite', { kind: 'clip', clipId: 'c2' }),
    item('clip:c3', 'older', { kind: 'clip', clipId: 'c3', detail: 'Discord' })], [], ctx(), 12)), ['command:clip', 'clip:c3']);
});

test('match tiers and matched letters', () => {
  const tier = (label, q, extra = '') => M.match(label, extra, q)?.tier;
  assert.equal(tier('Timer', 'timer'), M.TIER.exact);
  assert.equal(tier('Timer sound', 'tim'), M.TIER.prefix);
  assert.equal(tier('Start a timer', 'tim'), M.TIER.phrase);
  assert.equal(tier('Lock screen clock', 'clo loc'), M.TIER.wordStarts);
  assert.equal(tier('Brightness', 'right'), M.TIER.inside);
  assert.equal(tier('Caffeine', 'keep', 'keep awake'), M.TIER.extra);
  assert.equal(tier('Do Not Disturb', 'dnd'), M.TIER.scattered);
  assert.equal(tier('Calendar', 'xyz'), undefined);
  assert.equal(M.match('Calendar', '', '  '), null);
  assert.deepEqual(M.match('Do Not Disturb', '', 'dnd').ranges, [[0, 1], [3, 4], [7, 8]]);
  assert.deepEqual(M.match('Café menu', '', 'cafe').ranges, [[0, 4]]);
  assert.deepEqual(M.match('ﬁle menu', '', 'menu').ranges, [[4, 8]]);
});

test('ranking: exact, prefix, then scattered; usage only breaks ties', () => {
  const items = [item('open:monitor', 'Monitor'), item('scatter', 'Main user screen icon'), item('open:music', 'Music'), item('m2', 'Music quality')];
  assert.deepEqual(ids(M.rank(items, 'music', [])), ['open:music', 'm2', 'scatter']);
  assert.deepEqual(ids(M.rank(items, 'm', [{ id: 'm2', count: 3 }])).slice(0, 3), ['m2', 'open:monitor', 'scatter']);
  assert.deepEqual(ids(M.rank(items, 'music', [{ id: 'm2', count: 90 }])), ['open:music', 'm2', 'scatter']);
  const shared = [item('a', 'Sound one'), item('b', 'Sound two'), item('c', 'Sound three')];
  for (const q of ['s', 'so', 'soun', 'sound']) assert.deepEqual(ids(M.rank(shared, q, [])), ['a', 'b', 'c'], q);
});

test('rows: a typed command first, a hint never hides a named result', () => {
  const items = [...M.templateItems(), item('open:timer', 'Timer'), item('setting:timerSound', 'Timer sound', { kind: 'setting' }), item('clip:x', 'timer 500x', { kind: 'clip' })];
  assert.equal(ids(M.rowsFor('timer 15m', items, [], ctx(), 12))[0], 'command:timer');
  const withTemplates = items.concat(M.templateItems());
  assert.equal(ids(M.rowsFor('timer 15m', withTemplates, [], ctx(), 12)).filter(id => id === 'command:timer').length, 1);
  assert.ok(!M.rowsFor('timer 500x', withTemplates, [], ctx(), 12).some(r => r.item.kind === 'template'));
  assert.equal(ids(M.rowsFor('timer', items, [], ctx(), 12))[0], 'open:timer');
  assert.equal(ids(M.rowsFor('timer sou', items, [], ctx(), 12))[0], 'setting:timerSound');
  assert.equal(ids(M.rowsFor('timer 500x', items, [], ctx(), 12))[0], 'hint');
  assert.deepEqual(M.rowsFor('zzzz', items, [], ctx(), 12), []);
});

test('empty search: used items first, often used holds against one newer use', () => {
  const items = [item('open:music', 'Music'), item('open:timer', 'Timer'), item('note:1', 'secret', { searchOnly: true }), ...M.templateItems()];
  assert.equal(ids(M.rowsFor('', items, [], ctx(), 12))[0], 'command:timer');
  assert.deepEqual(ids(M.rowsFor(' ', items, [{ id: 'open:timer', count: 1 }, { id: 'open:music', count: 9 }, { id: 'gone', count: 9 }], ctx(), 12)).slice(0, 2),
    ['open:music', 'open:timer']);
  assert.ok(!ids(M.rowsFor('', items, [], ctx(), 99)).includes('note:1'));
  assert.equal(M.rowsFor('', items, [], ctx(), 3).length, 3);
});

test('selection and markup', () => {
  assert.equal(M.step(0, -1, 5), 4);
  assert.equal(M.step(4, 1, 5), 0);
  assert.equal(M.step(0, 1, 0), 0);
  assert.equal(M.indexOfId([{ item: { id: 'a' } }], 'b'), -1);
  assert.equal(M.markup('a<b>&c', [[1, 3]], '#fff'), 'a<font color="#fff">&lt;b</font>&gt;&amp;c');
});
