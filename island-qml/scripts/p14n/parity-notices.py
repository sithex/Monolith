#!/usr/bin/env python3
"""Use the existing parity-tauri driver with notification fixtures (no edits to Tauri)."""
import importlib.util
import json
from pathlib import Path
import sys

scripts = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(scripts))
spec = importlib.util.spec_from_file_location('parity_tauri', scripts / 'parity-tauri.py')
assert spec and spec.loader
parity = importlib.util.module_from_spec(spec)
spec.loader.exec_module(parity)


def note(uid, app, title, body, *, source='system', urgency='normal', actions=()):
    return dict(id=uid, appName=app, title=title, body=body, iconPng=None, source=source,
                urgency=urgency, actions=[dict(key=k, label=v) for k, v in actions],
                progress=None, receivedAt=1796006000000, canInvokeActions=bool(actions), rev=1)


def popup(n, remaining=None):
    return dict(notification=n, ttlMs=6500, remainingMs=remaining, paused=remaining is not None)


COLOUR = popup(note('c', 'Colour picker', 'Copied #12ab34', 'The colour is on your clipboard.', source='alert', urgency='low'))
PLAIN = popup(note('m', 'Mail', 'New message from Sam', 'First line\nSecond line', actions=(('open','Open'),('inline-reply','Reply'))), 4200)
CRITICAL = popup(note('s', 'Calendar', 'Standup in 5 minutes', None, urgency='critical'))
FAILURE = popup(note('f', 'Colour picker', "Couldn't pick a colour", 'Fixture picker failure', source='alert', urgency='low'), 4000)
FIXTURES = {'colour': [COLOUR], 'plain': [PLAIN], 'critical': [CRITICAL], 'picker_failure': [FAILURE],
            'stack': [COLOUR, PLAIN, CRITICAL, FAILURE], 'banner': [PLAIN, CRITICAL]}


class NotificationRunner(parity.Runner):
    def set_popups(self, rows):
        self.fixture_rev += 1
        envelope = json.dumps(dict(event='notification-popups', payload=dict(rev=self.fixture_rev, items=rows)))
        assert self.ev(f"window.__TAURI_INTERNALS__.invoke('plugin:event|emit', {envelope}).then(() => true)") is True

    def capture_notices(self, st):
        name = st['id']
        rows = FIXTURES[name]
        self.set_popups([])
        if name == 'banner':
            self.open_view('launcher')
        else:
            self.dispatch({'type': 'collapse'})
            self.set_popups(rows)
            self.dispatch({'type': 'pointerEnter'})
        if name == 'banner':
            self.set_popups(rows)
        selectors = ('[data-testid=notification-toast]', '[data-testid=notification-banner]',
                     '.colour-card-swatch', '.colour-card-copy button', '.notification-card-head',
                     '.notification-content', '.notification-timer', '.notification-overflow')
        # Wait on React + Motion's actual committed geometry; only then capture the X11 drawable.
        sel = selectors[1 if name == 'banner' else 0]
        count = 1 if name == 'banner' else min(3, len(rows))
        js = '''new Promise((resolve, reject) => {
          let stable = 0, previous = '', deadline = performance.now() + 5000;
          function frame() {
            const el = document.querySelector('.island');
            const nodes = [...document.querySelectorAll(SEL)];
            const rects = Object.fromEntries(SELECTORS.map(s => [s, [...document.querySelectorAll(s)].map(e => {
              const r = e.getBoundingClientRect(), c = getComputedStyle(e);
              return {rect: [r.x, r.y, r.width, r.height], radius: c.borderRadius, color: c.color, background: c.backgroundColor};
            })]));
            const r = el.getBoundingClientRect(), key = JSON.stringify([r.width,r.height,rects]);
            stable = nodes.length === COUNT && el.dataset.state === MODE && key === previous ? stable + 1 : 0;
            previous = key;
            if (stable >= 4) resolve(rects);
            else if (performance.now() > deadline) reject('notification rects never settled');
            else requestAnimationFrame(frame);
          }
          requestAnimationFrame(frame);
        })'''.replace('SELECTORS', json.dumps(selectors)).replace('SEL', json.dumps(sel)).replace('COUNT', str(count)).replace('MODE', json.dumps('large' if name == 'banner' else 'hover'))
        rects = self.ev(js)
        if not isinstance(rects, dict) or len(rects.get(sel, ())) != count:
            raise AssertionError(f'{name}: {rects}')
        # GTK can remap/repaint after DOM geometry has settled. A full-width
        # black drawable is not a reference, even if all rects were correct.
        frame = None
        for _ in range(12):
            candidate = self.grab.grab()
            if parity.valid_morph_frame(candidate) and candidate.getcolors(16) is None:
                frame = candidate
                break
            self.ev('new Promise(r => requestAnimationFrame(() => r(true)))')
        if frame is None:
            self.meta[name] = {'error': 'X11 drawable did not paint the settled DOM', 'rects': rects}
        else:
            self.record(name, frame, True, self.island_rect(), rects=rects)
        self.set_popups([])
        if name != 'banner':
            self.dispatch({'type': 'pointerLeave'})

    def measure(self):
        return {}


for name in FIXTURES:
    setattr(NotificationRunner, 'state_' + name, NotificationRunner.capture_notices)
parity.Runner = NotificationRunner

if __name__ == '__main__':
    parity.main()
