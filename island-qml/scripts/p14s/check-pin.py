#!/usr/bin/env python3
"""Measure a burst of native-notch presses against the actor's live mode."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'p13c'))
from bench import AppSession, SharedCompositor, SCRATCH, build_recorder, now_ns, wait_for

PILL = dict(x=490, y=0, width=300, height=32)
INTERVALS_MS = (80, 95, 120, 140, 85, 105, 125, 145, 90, 110, 130, 100,
                80, 95, 120, 140, 85, 105, 125, 145, 90, 110, 130)
FRAME_NS = 17_000_000  # one 60 Hz frame, rounded up


def anchor_fixture(comp):
    outputs = json.loads(subprocess.check_output(['kscreen-doctor', '-j'], env={
        **comp.wl_env, 'QT_QPA_PLATFORM': 'wayland'}, stderr=subprocess.DEVNULL))
    assert len(outputs['outputs']) == 1, outputs
    output = outputs['outputs'][0]
    output['priority'] = 1
    name = output['name']
    screen = dict(x=0, y=0, width=1280, height=800)
    assert output['pos'] == {'x': 0, 'y': 0}, output
    panel = dict(id=7, x=0, y=0, screenX=0, screenY=0, location='top', height=32,
                 widgets=[dict(id=42, type='local.hermes.island.notch3', **PILL)])
    root = comp.root
    (root / 'outputs.json').write_text(json.dumps(outputs))
    (root / 'panels.json').write_text(json.dumps([panel]))
    helpers = root / 'bin'
    helpers.mkdir()
    for helper, filename in [('kscreen-doctor', 'outputs.json'), ('qdbus6', 'panels.json')]:
        file = helpers / helper
        check = 'test "$1" = org.kde.plasmashell || exit 1\n' if helper == 'qdbus6' else ''
        file.write_text(f'#!/bin/sh\n{check}exec /usr/bin/cat "$P14S_FIXTURE/{filename}"\n')
        file.chmod(0o700)
    return dict(PATH=f'{helpers}:/usr/bin:/bin', P14S_FIXTURE=str(root),
                XDG_CURRENT_DESKTOP='KDE', MONOLITH_TEST_ANCHOR_JSON=json.dumps(dict(
                    output=name, panel=7, widget=42, center=640, top=0, panelHeight=32,
                    left=0, screenWidth=1280, screenHeight=800, screen=screen,
                    pill=PILL, pillRadius=16)))


def capture_corners(comp, sess):
    comp.seat('move 1200 790')
    comp.wait_quiet(200, 10, required=True)
    actions = []
    for expected in ('pinned', 'idle'):
        sent, raw = sess.panel('pin 42')
        assert json.loads(raw)['ok']
        wait_for(expected, lambda: sess.status()['mode'] == expected, step=.002)
        comp.wait_quiet(250, 10, required=True, after_ns=sent)
        actions.append(dict(mode=expected, sent=sent, end=now_ns()))
    (comp.out / 'actions.json').write_text(json.dumps(actions, indent=2))


def run(comp, args, fixture):
    sess = AppSession(comp, args.app, args.binary.resolve(), 100, 'catppuccin-mocha', 'pin')
    socket_dir = 'appdata' if args.app == 'tauri' else 'runtime'
    stamp = now_ns()
    notch = comp.spawn('notch', [str(fixture), str(sess.sdir / socket_dir / 'panel.sock')],
                       {**comp.wl_env, 'QT_QPA_PLATFORM': 'wayland'})
    comp.wait_new_output_after(stamp)
    try:
        sess.start(extra_env=anchor_fixture(comp))
        status = sess.status()
        print(f'initial anchor status: {status}', flush=True)
        assert status.get('anchor', {}).get('native') is True, status
        if args.corners:
            capture_corners(comp, sess)
            return
        comp.seat('move 640 16')
        comp.wait_new_output_after(stamp)
        presses, samples, transitions = [], [], []
        current = status['mode']
        next_press = now_ns()
        for i in range(len(INTERVALS_MS) + 1):
            # Burst cadence is the input stimulus, never a wait-for-animation heuristic.
            time.sleep(max(0, next_press - now_ns()) / 1e9)
            before = now_ns()
            ack = comp.seat('press')
            comp.seat('release')
            presses.append((before, ack))
            next_press = before + INTERVALS_MS[min(i, len(INTERVALS_MS) - 1)] * 1_000_000
            while now_ns() < next_press:
                request, reply = sess.panel('status')
                mode = json.loads(reply)['mode']
                observed = now_ns()
                samples.append((request, observed, mode))
                if mode != current:
                    transitions.append((observed, mode))
                    current = mode
                time.sleep(min(0.001, max(0, next_press - now_ns()) / 1e9))
        delivered = [int(t) for t in re.findall(r'^PRESS (\d+)$',
                     (comp.out / 'notch.log').read_text(), re.M)]
        (comp.out / 'events.json').write_text(json.dumps(dict(
            seat=presses, notch=delivered, actor=transitions, samples=samples), indent=2))
        assert notch.poll() is None, 'notch fixture exited'
        assert len(delivered) == len(presses), f'delivered {len(delivered)}/{len(presses)} presses'
        failures, latencies = [], []
        for i, ((sent, ack), at_notch) in enumerate(zip(presses, delivered)):
            limit = presses[i + 1][0] if i + 1 < len(presses) else next_press
            changes = [(t, m) for t, m in transitions if sent <= t < limit]
            expected = 'idle' if i % 2 else 'pinned'
            delay = (changes[0][0] - sent) if changes else None
            if delay is not None:
                latencies.append(delay / 1e6)
            print(f'#{i + 1:02} ack={(ack - sent) / 1e6:.2f}ms '
                  f'notch={(at_notch - sent) / 1e6:.2f}ms '
                  f'actor={delay / 1e6 if delay is not None else None}ms '
                  f'modes={[m for _, m in changes]} expected={expected}')
            if [m for _, m in changes] != [expected] or delay is None or delay > FRAME_NS:
                failures.append(i + 1)
        print(f'{len(presses) - len(failures)}/{len(presses)} within one frame; '
              f'max actor observed latency={max(latencies, default=0):.2f}ms', flush=True)
        if failures:
            raise SystemExit(f'failed press indices: {failures}')
    finally:
        if notch.poll() is None:
            notch.terminate()
            notch.wait(timeout=5)
        sess.stop()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--app', choices=('tauri', 'qml'), required=True)
    parser.add_argument('--binary', type=Path, required=True)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--corners', action='store_true', help='capture settled open/close at the compositor')
    args = parser.parse_args()
    build_recorder()
    fixture = SCRATCH / 'p14s-notch-fixture'
    flags = subprocess.check_output(['pkg-config', '--cflags', '--libs', 'Qt6Gui', 'Qt6Network'], text=True).split()
    subprocess.run(['c++', '-O2', '-Wall', '-Wextra', str(Path(__file__).with_name('notch-fixture.cpp')),
                    '-o', str(fixture), '-lLayerShellQtInterface', *flags], check=True)
    comp = SharedCompositor(args.out, 'pin', args.out / 'frames' if args.corners else None,
                            prefix='p14s')
    try:
        comp.start()
        run(comp, args, fixture)
    finally:
        comp.stop()


if __name__ == '__main__':
    main()
