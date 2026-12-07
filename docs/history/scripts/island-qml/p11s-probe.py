#!/usr/bin/env python3
"""Lane S regression: one persistent fake seat, real QML and Rust tiles service.
Run with --bin an instrumented baseline or candidate and --out a new p11s-* dir.
The dummy ScreenSaver D-Bus implementation is only on this invocation's bus.
"""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess as sp
import sys
import time

import numpy as np
from PIL import Image

from parity_fixture import SETTINGS, layout

HERE = Path(__file__).resolve().parent


def reveal_error(frames):
    """Fit one frame epoch to both Tauri reveal curves at speed 125.

    Island.tsx:154–158; WebKit applies effect easing before keyframe
    offsets for native opacity. Framer's JS scale eases per segment.
    """
    wall = np.array([f['wall'] - frames[0]['wall'] for f in frames])
    mask = wall <= 260
    wall = wall[mask]
    opacity = np.array([f['opacity'] for f in frames])[mask]
    zoom = (np.array([f['contentScale'] for f in frames])[mask] - .94) / .06
    assert len(wall) >= 8, 'not enough rendered opening samples'
    u = np.linspace(0., 1., 1001)
    x = 3 * (1-u)**2 * u * .23 + 3 * (1-u) * u**2 * .32 + u**3
    y = 1 - (1-u)**3
    elapsed = (wall[None, :] - np.arange(-32, 33)[:, None]) / 240
    expected_opacity = np.maximum(0, (np.interp(elapsed, x, y) - .25) / .75)
    expected_zoom = np.interp((elapsed - .25) / .75, x, y)
    return float(np.sqrt(np.min(np.mean((opacity-expected_opacity)**2 + (zoom-expected_zoom)**2, axis=1) / 2)))


def screensaver():
    from gi.repository import Gio, GLib
    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    iface = Gio.DBusNodeInfo.new_for_xml('''<node><interface name="org.freedesktop.ScreenSaver">
      <method name="Inhibit"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="u" direction="out"/></method>
      <method name="UnInhibit"><arg type="u" direction="in"/></method>
      </interface></node>''').interfaces[0]

    def call(_c, _sender, _path, _iface, method, params, invocation):
        if method == 'Inhibit':
            print('INHIBIT', flush=True)
            invocation.return_value(GLib.Variant('(u)', (42,)))
        elif method == 'UnInhibit' and params.unpack() == (42,):
            print('UNINHIBIT 42', flush=True)
            invocation.return_value(None)
        else:
            invocation.return_dbus_error('org.freedesktop.DBus.Error.InvalidArgs', 'Unexpected cookie')

    bus.register_object('/org/freedesktop/ScreenSaver', iface, call, None, None)
    reply = bus.call_sync('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus',
                          'RequestName', GLib.Variant('(su)', ('org.freedesktop.ScreenSaver', 4)),
                          None, Gio.DBusCallFlags.NONE, 1000, None)
    assert reply.unpack() == (1,)
    print('SCREENSAVER_READY', flush=True)
    GLib.MainLoop().run()


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--bin', type=Path, required=True)
    p.add_argument('--out', type=Path, required=True)
    p.add_argument('--scheme', choices=('skin', 'catppuccin-latte'), default='skin')
    a = p.parse_args()
    out = a.out.resolve()
    assert out.name.startswith('p11s-') and not str(out).startswith('/run/')
    out.mkdir(mode=0o700)
    run = out / 'r'
    for name in ('r', 'config', 'data', 'home', 'state', 'cache'):
        (out / name).mkdir(mode=0o700)
    sock = f'p11s-wl-{os.getpid()}'
    assert len(os.fsencode(run / sock)) <= 107
    config = out / 'config'
    home = out / 'home'
    stub = home / '.hermes/hermes-agent'
    for folder in (stub / '.hermes/bin', stub / 'pm', stub / 'hermes_cli', home / '.hermes/skins'):
        folder.mkdir(parents=True)
    (stub / '.hermes/bin/hermes').write_text('exec /usr/bin/python3\n')
    (stub / 'pm/environments.py').write_text('def selected_venv(root): return root\ndef site_packages(venv): return []\n')
    (stub / 'hermes_cli/config.py').write_text('def load_config_readonly(): return {}\n')
    (stub / 'hermes_cli/skin_engine.py').write_text('class Skin:\n name="scratch"\n def get_color(self,key,default): return default\ndef init_skin_from_config(cfg): pass\ndef get_active_skin(): return Skin()\n')
    import copy
    settings = dict(copy.deepcopy(SETTINGS), animationSpeed=125, hoverDelay=1200, displayBackend='wayland')
    for module in settings['moduleRegistry']['modules']:
        if module['id'] == 'system-tiles':
            module['enabled'] = True
    lay = layout({'width': 760, 'height': 640})
    lay['buttons'][0].update(id='caffeine', action='keepAwake')
    for name, value in [('settings', settings), ('layout', lay), ('appearance', a.scheme)]:
        (config / f'{name}.json').write_text(json.dumps(value))
    env = dict(PATH='/usr/bin:/bin', HOME=str(out / 'home'), LANG='C.UTF-8', TMPDIR=str(run),
               XDG_RUNTIME_DIR=str(run), XDG_CONFIG_HOME=str(config), XDG_DATA_HOME=str(out / 'data'),
               XDG_STATE_HOME=str(out / 'state'), XDG_CACHE_HOME=str(out / 'cache'),
               DBUS_SESSION_BUS_ADDRESS=f'unix:path={run}/bus', DBUS_SYSTEM_BUS_ADDRESS=f'unix:path={run}/none',
               PULSE_SERVER=f'unix:{run}/no-pulse', PIPEWIRE_REMOTE='no-pipewire', ALSA_CONFIG_PATH='/dev/null',
               MONOLITH_RUNTIME_DIR=str(run), MONOLITH_CONFIG_DIR=str(config), MONOLITH_DATA_DIR=str(out / 'data'),
               MONOLITH_REPO_ROOT=str(HERE.parent.parent), HERMES_ISLAND_TEST='1', QT_FORCE_STDERR_LOGGING='1')
    env['HERMES_ISLAND_CONTROLS_SESSION_BUS'] = env['DBUS_SESSION_BUS_ADDRESS']
    procs = []

    def start(log, cmd, extra=None, stdin=False):
        with (out / log).open('wb') as f:
            proc = sp.Popen(cmd, env=dict(env, **(extra or {})), cwd=out, stdout=f, stderr=sp.STDOUT,
                            stdin=sp.PIPE if stdin else sp.DEVNULL)
        procs.append(proc)
        return proc

    def wait(kind, path, marker=None, timeout=15):
        deadline = time.monotonic() + float(timeout)
        p = Path(path)
        pat = re.compile(marker) if marker else None
        while time.monotonic() < deadline:
            if kind == 'file' and p.exists():
                return True
            if kind == 'log' and p.is_file() and pat.search(p.read_text(errors='replace')):
                return True
            time.sleep(0.05)
        return False

    app_log = out / 'app.log'

    def event(name, timeout=12):
        if not wait('log', app_log, f'P11S_{name}($| )', timeout):
            return None
        lines = app_log.read_text(errors='replace').splitlines()
        return next(line.split(f'P11S_{name}', 1)[1].strip() for line in lines if f'P11S_{name}' in line)

    try:
        source = (HERE / 'p5-seat.c').read_text().replace('"p5-virtual-", 11', '"p11s-wl-", 8').replace(
            '"p5-qml.", 7', '"r", 2')
        (out / 'seat.c').write_text(source)
        xml = '/usr/share/plasma-wayland-protocols/fake-input.xml'
        for mode, dst in [('client-header', 'fake-input-client.h'), ('private-code', 'fake-input.c')]:
            sp.run(['wayland-scanner', mode, xml, out / dst], check=True)
        seat_bin = out / 'p11s-seat'
        sp.run(['cc', out / 'seat.c', out / 'fake-input.c', '-lwayland-client', '-o', seat_bin], check=True)
        start('bus.log', ['dbus-daemon', '--session', f'--address={env["DBUS_SESSION_BUS_ADDRESS"]}', '--nofork', '--nosyslog'])
        assert wait('file', run / 'bus')
        start('kwin.log', ['kwin_wayland', '--virtual', '--socket', sock, '--width', '1280', '--height', '800',
                           '--no-lockscreen', '--no-global-shortcuts', '--no-kactivities'], {'QT_QPA_PLATFORM': 'offscreen'})
        assert wait('file', run / sock)
        start('inhibitor.log', ['/usr/bin/python3', __file__, '--screensaver'])
        assert wait('log', out / 'inhibitor.log', '^SCREENSAVER_READY$')
        wayland = {'WAYLAND_DISPLAY': sock, 'QT_QPA_PLATFORM': 'wayland'}
        seat = start('seat.log', [seat_bin], wayland, stdin=True)
        assert wait('log', out / 'seat.log', '^P5_SEAT_ACK 0$')
        import shutil
        probe = HERE.parent / 'qml' / 'P11SProbe.qml'
        shutil.copyfile(probe, out / probe.name)
        start('app.log', [a.bin.resolve(), '--test-instance', '--data-dir', out / 'data',
                          '--fixture-pty', '--ui', 'island', '--test-mode', 'p11s-probe'], wayland)
        seq = 0

        def input_(command):
            nonlocal seq
            seat.stdin.write((command + '\n').encode())
            seat.stdin.flush()
            seq += 1
            assert wait('log', out / 'seat.log', f'^P5_SEAT_ACK {seq}$', 5), command

        ready = json.loads(event('READY') or 'null')
        assert ready and ready['speed'] == 125, ready
        input_(f'move {ready["x"]} {ready["y"]}')
        input_('press')
        click_ms = time.time_ns() // 1_000_000
        input_('release')
        rest = json.loads(event('REST') or 'null')
        assert rest, 'no interactive caffeine disc after real click'
        input_(f'move {rest["x"]} {rest["y"]}')
        hover = event('HOVER') is not None
        input_('press')
        press = event('DOWN') is not None
        input_('release')
        lit = event('LIT', 4) is not None
        unlit = inhibited = released = False
        if lit:
            inhibited = wait('log', out / 'inhibitor.log', '^INHIBIT$', 3)
            input_('press')
            input_('release')
            unlit = event('UNLIT', 4) is not None
            released = wait('log', out / 'inhibitor.log', '^UNINHIBIT 42$', 3)
        raw = app_log.read_text(errors='replace')
        frames = [json.loads(row) for row in re.findall(r'P11S_FRAME (\{[^\n]+\})', raw)]
        feedback = [json.loads(row) for row in re.findall(r'P11S_FEEDBACK (\{[^\n]+\})', raw)]
        changed = next(f for f in frames if abs(f['w'] - ready['w']) > 1 or abs(f['h'] - ready['h']) > 1)
        im = np.asarray(Image.open(out / 'p11s-rest.png').convert('RGBA'))
        cx, cy = rest['cx'], rest['cy']
        l, t = int(cx - 13), int(cy - 13)
        crop = im[t:t + 26, l:l + 26]
        # Estimate ink from RGB difference against the opaque center region, not the disc border.
        bg = np.median(crop[:, :, :3], axis=(0, 1))
        y, x = np.where(np.max(abs(crop[:, :, :3] - bg), axis=2) > 70)
        offset = [l + (int(x.min()) + int(x.max()) + 1) / 2 - cx,
                  t + (int(y.min()) + int(y.max()) + 1) / 2 - cy]
        reveal_rmse = reveal_error(frames)
        report = dict(firstChangedMs=changed['wall'] - click_ms, inkOffsetPx=offset,
                      revealRmse=round(reveal_rmse, 4), revealMatches=reveal_rmse <= .075,
                      caffeine=lit and unlit and inhibited and released,
                      iconFeedback=hover and press and any(abs(r['pose'][2]) > 5 for r in feedback),
                      frames=frames, feedback=feedback)
        (out / 'report.json').write_text(json.dumps(report, indent=2))
        print({k: v for k, v in report.items() if k not in ('frames', 'feedback')}, flush=True)
        return 0 if max(map(abs, offset)) <= .5 and all(report[k] for k in ('caffeine', 'iconFeedback', 'revealMatches')) else 1
    finally:
        for process in reversed(procs):
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(4)
                except sp.TimeoutExpired:
                    process.kill()
                    process.wait()


if __name__ == '__main__':
    if sys.argv[1:] == ['--screensaver']:
        screensaver()
    else:
        sys.exit(main())
