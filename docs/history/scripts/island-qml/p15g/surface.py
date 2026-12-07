#!/usr/bin/env python3
"""P14-S native corner probes + P13-C presented timing on alternating binaries."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess

import numpy as np

from ab import SCRIPTS, build_recorder, load, p13c, trace

PIN = load('p14s_pin', SCRIPTS / 'p14s/check-pin.py')
SCENE = re.compile(r'^(\d+\.\d+) .*frame rendered in (\d+)ms, sync=(\d+), render=(\d+), swap=(\d+)', re.M)
GPU = re.compile(r'^(\d+\.\d+) .*last retrieved GPU frame time was (\d+\.\d+) ms', re.M)


def measure(comp, sess, mode):
    t0, reply = sess.panel('pin 42')
    if not json.loads(reply)['ok']:
        raise RuntimeError(reply)
    p13c.wait_for(mode, lambda: sess.status()['mode'] == mode, step=.002)
    comp.wait_quiet(500, 12, required=True, after_ns=t0)
    end = p13c.now_ns()
    rows = trace(comp, t0, end)
    if len(rows) < 3:
        raise RuntimeError(f'no presented {mode} motion')
    t = (rows[:, 0] - t0) / 1e6
    # Unlike the standalone tool, the native notch remains visible after
    # the island hands off. Stop counting gaps before that remap.
    h = rows[:, 3]
    settling = np.flatnonzero(abs(h - h[-1]) > 2)
    if not len(settling) or settling[-1] + 1 >= len(rows):
        raise RuntimeError(f'unresolved {mode} endpoints: {h.tolist()}')
    size_last = int(settling[-1] + 1)
    gaps = np.diff(t[:size_last + 1])
    return {'mode': mode, 'sent': t0, 'end': end, 'present_gaps_ms': gaps.tolist(),
            'missed_refresh_slots': int(np.maximum(0, np.rint(gaps / (1000 / 60)) - 1).sum()),
            'height_curve': np.column_stack((t, h)).tolist(), 'first_present_ns': int(rows[0, 0]),
            'size_settle_ns': int(rows[size_last, 0])}


def run(comp, binary, fixture, env, tag, dump):
    sess = p13c.AppSession(comp, 'qml', binary, 100, 'catppuccin-mocha', tag)
    notch = comp.spawn(f'notch-{tag}', [str(fixture), str(sess.sdir / 'runtime/panel.sock')],
                       {**comp.wl_env, 'QT_QPA_PLATFORM': 'wayland'})
    try:
        comp.wait_new_output_after(p13c.now_ns() - 100_000_000)
        sess.start(extra_env={**env, 'QSG_RENDER_TIMING': '1', 'QSG_RHI_PROFILE': '1',
                              'QSG_INFO': '1', 'QT_MESSAGE_PATTERN': '%{time boot} %{category}: %{message}'})
        if not sess.status().get('anchor', {}).get('native'):
            raise RuntimeError('not a native anchored session')
        comp.seat('move 1200 790')
        comp.wait_quiet(200, 10, required=True)
        actions = [measure(comp, sess, mode) for mode in ('pinned', 'idle')]
        log = sess.log_path.read_text()
        qsg = [(float(x[0]) * 1e9, *(int(y) for y in x[1:])) for x in SCENE.findall(log)]
        gpu = [(float(t) * 1e9, float(ms)) for t, ms in GPU.findall(log)]
        for action in actions:
            # Query readback lags submission; it is a phase-level statistic,
            # not a claim of per-present alignment with KWin.
            times = [row[3] for row in qsg if action['sent'] <= row[0] <= action['size_settle_ns']]
            gpu_times = [ms for t, ms in gpu if action['sent'] <= t <= action['size_settle_ns']]
            if not times or not gpu_times:
                raise RuntimeError('no scenegraph or GPU query measurements in motion time window')
            action['qsg_render_ms'] = times
            action['qsg_p95_ms'] = float(np.percentile(times, 95))
            action['gpu_ms'] = gpu_times
            action['gpu_p95_ms'] = float(np.percentile(gpu_times, 95))
        if dump:
            target = comp.out / tag
            (target / 'frames').mkdir(parents=True)
            output = (line.split()[:8] for line in comp.output_tsv.read_text().splitlines())
            (target / 'output.tsv').write_text(''.join(' '.join(row) + '\n' for row in output))
            for file in (comp.out / 'frames').glob('frame_*.bmp'):
                stamp = int(file.stem.removeprefix('frame_'))
                if any(a['sent'] <= stamp <= a['end'] for a in actions):
                    os.link(file, target / 'frames' / file.name)
            (target / 'actions.json').write_text(json.dumps(actions, indent=2))
        return actions
    finally:
        try:
            if notch.poll() is None:
                notch.terminate()
                notch.wait(timeout=5)
        finally:
            sess.stop()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--base', type=Path, required=True)
    parser.add_argument('--candidate', type=Path, required=True)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--pairs', type=int, default=3)
    parser.add_argument('--dump', action='store_true', help='capture pixels separately from latency runs')
    args = parser.parse_args()
    build_recorder()
    fixture = p13c.SCRATCH / 'p15g-notch-fixture'
    flags = subprocess.check_output(['pkg-config', '--cflags', '--libs', 'Qt6Gui', 'Qt6Network'], text=True).split()
    subprocess.run(['c++', '-O2', '-Wall', '-Wextra', str(SCRIPTS / 'p14s/notch-fixture.cpp'),
                    '-o', str(fixture), '-lLayerShellQtInterface', *flags], check=True)
    comp = p13c.SharedCompositor(args.out, 'scene', args.out / 'frames' if args.dump else None, prefix='p15g')
    try:
        comp.start()
        env = PIN.anchor_fixture(comp)
        for n in range(1, args.pairs + 1):
            for label, binary in (('A', args.base), ('B', args.candidate)):
                tag = f'{label}{n}'
                actions = run(comp, binary.resolve(), fixture, env, tag, args.dump)
                (comp.out / f'{tag}.json').write_text(json.dumps(actions, indent=2))
                for a in actions:
                    print(f"{tag} {a['mode']} QSG p95={a['qsg_p95_ms']:.2f} ms, "
                          f"GPU p95={a['gpu_p95_ms']:.4f} ms, missed={a['missed_refresh_slots']}", flush=True)
    finally:
        try:
            comp.stop()
        finally:
            p13c.check_portal_mount()


if __name__ == '__main__':
    main()
