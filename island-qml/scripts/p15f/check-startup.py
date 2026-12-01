#!/usr/bin/env python3
"""Probe five real cold Wayland starts, ending each at native surface/region readiness."""
import argparse
import json
import os
from pathlib import Path
import re
import sys

from private_kwin import LaneCompositor, bench, build_recorder

WT, now_ns, wait_for = bench.WT, bench.now_ns, bench.wait_for


def startup(root, comp, binary, idx):
    tag = f'cold{idx}'
    runtime = root / f'{tag}-rt'
    runtime.mkdir(mode=0o700)
    env = {**comp.wl_env, 'QT_QPA_PLATFORM': 'wayland', 'WAYLAND_DEBUG': 'client',
           'RUST_LOG': 'info', 'XDG_CURRENT_DESKTOP': 'p15f-fixture',
           'MONOLITH_REPO_ROOT': str(WT), 'MONOLITH_DATA_DIR': str(root / f'{tag}-data'),
           'MONOLITH_CONFIG_DIR': str(root / f'{tag}-cfg'), 'MONOLITH_RUNTIME_DIR': str(runtime)}
    comp._assert_private_env(env)
    at = now_ns()
    p = comp.spawn(tag, [str(binary), '--ui', 'island'], env)
    log = comp.out / f'{tag}.log'
    def ready():
        assert p.poll() is None, f'{tag} exited early; see {log}'
        text = log.read_text(errors='replace')
        # A real standalone pill has a nonempty input region; do not accept a
        # transparent first buffer, or a panel socket opened before Qt's exec.
        for surface in re.findall(r'get_layer_surface\(new id zwlr_layer_surface_v1#\d+, (wl_surface#\d+), .*"hermes-island"\)', text):
            mask = re.search(rf'{re.escape(surface)}\.set_input_region\(wl_region#\d+\)', text)
            if mask and f'{surface}.commit(' in text[mask.end():] and (runtime / 'panel.sock').is_socket():
                return text
        return None
    try:
        text = wait_for(f'{tag}: first committed input mask and panel.sock', ready, 30)
        return {'cold': idx, 'ready_ms': (now_ns() - at) / 1e6,
                'timeout': 'region apply timed out' in text}
    finally:
        if p.poll() is None:
            p.terminate()
            p.wait(timeout=10)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--binary', type=Path, required=True)
    ap.add_argument('--out', type=Path, required=True)
    args = ap.parse_args()
    assert 'MONOLITH_SCRATCH' in os.environ, 'set isolated MONOLITH_SCRATCH'
    build_recorder()
    comp = LaneCompositor(args.out, 'startup')
    try:
        comp.start()
        results = [startup(comp.root, comp, args.binary.resolve(), i) for i in range(1, 6)]
        (comp.out / 'cold-results.json').write_text(json.dumps(results, indent=2) + '\n')
        bad = sum(r['timeout'] for r in results)
        print(f'region timeouts: {bad}/{len(results)}; {results}', flush=True)
        return int(bad != 0)
    finally:
        comp.stop()


if __name__ == '__main__':
    sys.exit(main())
