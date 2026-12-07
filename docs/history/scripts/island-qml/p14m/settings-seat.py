#!/usr/bin/env python3
"""Private SettingsView hover regression. Run via private.sh QML_DIR seat."""
import json
import os
from pathlib import Path
import select
import subprocess as sp
import sys
import time


def main():
    root, imports = map(Path, sys.argv[1:])
    assert os.environ['WAYLAND_DISPLAY'] == 'p14m-wl'
    assert Path(os.environ['XDG_RUNTIME_DIR']) == root / 'r' and root.name.startswith('p14m-')
    src = Path(__file__).resolve().parents[1] / 'p5-seat.c'
    seat = src.read_text().replace('"p5-virtual-", 11', '"p14m-wl", 7').replace('"p5-qml.", 7', '"r", 2')
    (root / 'seat.c').write_text(seat)
    xml = '/usr/share/plasma-wayland-protocols/fake-input.xml'
    for mode, dst in [('client-header', 'fake-input-client.h'), ('private-code', 'fake-input.c')]:
        sp.run(['wayland-scanner', mode, xml, root / dst], check=True)
    sp.run(['cc', root / 'seat.c', root / 'fake-input.c', '-lwayland-client', '-o', root / 'p14m-seat'], check=True)

    def lines(proc, marker, log):
        assert proc.stdout is not None
        deadline = time.monotonic() + 12
        while time.monotonic() < deadline:
            if not select.select([proc.stdout], [], [], max(0, deadline - time.monotonic()))[0]:
                break
            line = proc.stdout.readline()
            if not line:
                break
            log.write(line)
            log.flush()
            if marker in line:
                return line.split(marker, 1)[1].decode().strip()
        raise RuntimeError(f'missing {marker!r}; see {log.name}')

    with (root / 'seat.log').open('wb') as seatlog, (root / 'results.log').open('wb') as applog:
        procs = []
        try:
            ptr = sp.Popen([root / 'p14m-seat'], stdin=sp.PIPE, stdout=sp.PIPE, stderr=sp.STDOUT, bufsize=0)
            procs.append(ptr)
            assert lines(ptr, b'P5_SEAT_ACK ', seatlog) == '0'
            stdin = ptr.stdin
            assert stdin is not None
            seq = 0

            def move(x, y):
                nonlocal seq
                t = time.time_ns() // 1_000_000
                stdin.write(f'move {x} {y}\n'.encode())
                seq += 1
                assert lines(ptr, b'P5_SEAT_ACK ', seatlog) == str(seq)
                return t

            move(10, 10)
            qml = sp.Popen(['/usr/lib/qt6/bin/qml', '-I', imports, root / 'tests/settings-seat.qml'],
                           stdout=sp.PIPE, stderr=sp.STDOUT, bufsize=0)
            procs.append(qml)
            failures = []
            for n in range(16):
                target = json.loads(lines(qml, b'P14M_TARGET ', applog))
                assert target['n'] == n and 0 <= target['x'] < 1280 and 0 <= target['y'] < 800
                input_ms = move(target['x'], target['y'])
                first = lines(qml, b'P14M_SEAT_FRAME ', applog)
                latency = int(first.split()[1]) - input_ms
                motion = json.loads(lines(qml, b'P14M_SEAT_DONE ', applog))
                ok = (motion['n'] == n and abs(motion['dt'] - motion['expected']) <= 17 and
                      motion['frames'] >= 15 and motion['outside'] <= .5 and motion['error'] <= .1 and
                      (target['h'], target['size']) == ((30, 16) if target['narrow'] else (36, 20)))
                print(json.dumps({**target, **motion, 'inputToFirstSampleMs': latency, 'pass': ok}), flush=True)
                if not ok:
                    failures.append(n)
                move(10, 10)
            assert not failures, failures
        finally:
            for p in reversed(procs):
                p.terminate()
                try:
                    p.wait(timeout=3)
                except sp.TimeoutExpired:
                    p.kill()
                    p.wait()


if __name__ == '__main__':
    main()
