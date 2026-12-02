#!/usr/bin/env python3
"""Run view component tests on a private KWin, never on the desktop.

Pass --views to test the same assertions with views from a different commit.
"""
import argparse
import os
from pathlib import Path
import shutil
import subprocess as sp
import tempfile
import time

HERE = Path(__file__).resolve().parent


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('test', nargs='?', default='tst_music.qml')
    parser.add_argument('--views', type=Path, default=HERE.parents[1] / 'views')
    args = parser.parse_args()
    scratch = Path(os.environ['MONOLITH_SCRATCH']).resolve()
    scratch.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='p12m-', dir=scratch) as tmp:
        base = Path(tmp)
        runtime = base / 'r'
        home = base / 'home'
        runtime.mkdir(mode=0o700)
        home.mkdir()
        sock = 'p12m-wl'
        assert len(os.fsencode(runtime / sock)) <= 107
        env = dict(PATH=os.environ['PATH'], HOME=str(home), LANG='C.UTF-8',
                   XDG_RUNTIME_DIR=str(runtime), XDG_CONFIG_HOME=str(home / 'config'),
                   XDG_STATE_HOME=str(home / 'state'), XDG_DATA_HOME=str(home / 'data'),
                   XDG_CACHE_HOME=str(home / 'cache'), ALSA_CONFIG_PATH='/dev/null',
                   PULSE_SERVER=f'unix:{runtime}/no-pulse', PIPEWIRE_REMOTE='no-pipewire',
                   DBUS_SESSION_BUS_ADDRESS=f'unix:path={runtime}/bus',
                   DBUS_SYSTEM_BUS_ADDRESS=f'unix:path={runtime}/none')
        test_dir = base / 'qml' / 'tests' / 'p11m'
        test_dir.mkdir(parents=True)
        shutil.copyfile(HERE / args.test, test_dir / args.test)
        shutil.copytree(args.views, base / 'qml' / 'views')
        for js in HERE.parents[1].glob('*.js'):  # shared JS libraries views import as "../X.js" (IconMotion.js, ThemeCache.js)
            shutil.copyfile(js, base / 'qml' / js.name)
        def wait_file(path, timeout):
            deadline = time.monotonic() + float(timeout)
            p = Path(path)
            while not p.exists():
                if time.monotonic() >= deadline:
                    raise TimeoutError(f'timed out waiting for {path}')
                time.sleep(0.05)

        with sp.Popen(['dbus-daemon', '--session', '--nofork', '--nosyslog',
                       f'--address={env["DBUS_SESSION_BUS_ADDRESS"]}'], env=env) as bus:
            try:
                wait_file(runtime / 'bus', 10)
                with (base / 'kwin.log').open('wb') as log, sp.Popen(
                    ['kwin_wayland', '--virtual', '--socket', sock, '--width', '1280', '--height', '800',
                     '--no-lockscreen', '--no-global-shortcuts', '--no-kactivities'],
                    env=dict(env, QT_QPA_PLATFORM='offscreen'), stdout=log, stderr=sp.STDOUT,
                ) as kwin:
                    try:
                        wait_file(runtime / sock, 15)
                        return sp.run(['/usr/lib/qt6/bin/qmltestrunner', '-input', test_dir / args.test, '-import', HERE / 'imports'],
                                      env=dict(env, WAYLAND_DISPLAY=sock, QT_QPA_PLATFORM='wayland'), timeout=60).returncode
                    finally:
                        kwin.terminate()
            finally:
                bus.terminate()


if __name__ == '__main__':
    raise SystemExit(main())
