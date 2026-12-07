#!/usr/bin/env python3
"""P4's native and generic assertions with one persistent fake-input seat per private KWin."""
import argparse
import importlib.util
from pathlib import Path
import subprocess
from types import SimpleNamespace

from private_kwin import LaneCompositor, SCRIPTS, bench, build_recorder


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('kind', choices=('native', 'generic'))
    ap.add_argument('--binary', type=Path, required=True)
    ap.add_argument('--out', type=Path, required=True)
    args = ap.parse_args()
    src = SCRIPTS / 'verify-p4.py'
    spec = importlib.util.spec_from_file_location('verify_p4', src)
    assert spec is not None and spec.loader is not None
    p4 = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(p4)
    probe = SCRIPTS.parent / 'probe/target/debug/monolith-qml-probe'
    assert probe.is_file(), 'build the P4 probe first'
    build_recorder()
    comp = LaneCompositor(args.out, args.kind)
    try:
        comp.start()
        # KWin's fullscreen benchmark backdrop otherwise stacks above the P4
        # underlay and receives the very clicks this probe is checking.
        backdrop = next(proc for name, proc in comp.procs if name == 'backdrop')
        backdrop.terminate()
        backdrop.wait(timeout=5)
        sess = bench.AppSession(comp, 'qml', args.binary.resolve(), 100, 'catppuccin-mocha', 'p4')
        home = sess._seed_hermes_stub()
        for directory in ('runtime', 'state', 'data', 'config', 'cache'):
            (sess.sdir / directory).mkdir(mode=0o700)
        underlay = sess.sdir / f'underlay-{args.kind}.log'
        p4.os = SimpleNamespace(**{**vars(p4.os), 'environ': {
            **comp.wl_env, 'HOME': str(home), 'XDG_CONFIG_HOME': str(sess.sdir / 'config'),
            'XDG_DATA_HOME': str(sess.sdir / 'data'), 'XDG_STATE_HOME': str(sess.sdir / 'state'),
            'XDG_CACHE_HOME': str(sess.sdir / 'cache'), 'QT_QPA_PLATFORM': 'wayland',
        }})

        def run(argv, **kwargs):
            if argv[0] != str(probe):
                return subprocess.run(argv, **kwargs)
            verb, payload = argv[1:]
            if verb == '--key-inject':
                comp.seat(f'key {int(payload)}')
            elif verb == '--pointer-inject':
                for item in payload.split(';'):
                    label, coords = item.split(':')
                    x, y = map(int, coords.split(','))
                    count = underlay.read_text().count('UNDERLAY_PRESS')
                    comp.seat(f'move {x} {y}')
                    comp.seat('press')
                    comp.seat('release')
                    if label in ('outside', 'native_pill', 'corner'):
                        bench.wait_for(f'{label} reached underlay',
                                       lambda: underlay.read_text().count('UNDERLAY_PRESS') == count + 1)
            else:
                raise RuntimeError(f'unexpected P4 input {verb}')
            return subprocess.CompletedProcess(argv, 0)

        p4.subprocess = SimpleNamespace(**{**vars(subprocess), 'run': run})
        # The one fixed post-injection delay is redundant with the observable
        # underlay delivery checked above. Keep P4's bounded polling untouched.
        sleep = p4.time.sleep
        p4.time = SimpleNamespace(**{**vars(p4.time), 'sleep': lambda t: sleep(t) if t != 0.25 else None})
        try:
            p4.verify_kwin_suite(args.kind, str(sess.sdir), str(args.binary.resolve()), str(probe), str(bench.WT))
        finally:
            for log in sess.sdir.glob('*.log'):
                (comp.out / log.name).write_bytes(log.read_bytes())
    finally:
        comp.stop()


if __name__ == '__main__':
    main()
