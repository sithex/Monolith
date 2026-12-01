#!/usr/bin/env python3
"""Neutral-pointer P14-M capture using the parity renderer drivers and P13-M fixture."""
import ctypes as c
import importlib.util
import json
from pathlib import Path
import os
import re
import selectors
import subprocess as sp
from types import ModuleType
from typing import Any

HERE = Path(__file__).resolve().parent
PARENT = HERE.parent
spec = importlib.util.spec_from_file_location('p13m', PARENT / 'p13m-capture.py')
assert spec and spec.loader
cap: Any = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cap)
original_load = cap.load
OUTPUTS = ['DP-1']


def output_fixture(root):
    """Both capture apps must read the same monitors, not Xvfb/KWin defaults."""
    helpers = root / 'p14m-bin'
    helpers.mkdir()
    helper = helpers / 'kscreen-doctor'
    data = json.dumps({'outputs': [dict(name=name, connected=True, enabled=True) for name in OUTPUTS]})
    helper.write_text(f'#!/bin/sh\n[ "$#" = 1 ] && [ "$1" = -j ] || exit 2\nprintf \'%s\\n\' \'{data}\'\n')
    helper.chmod(0o700)
    return f'{helpers}:/usr/bin:/bin'


def start_neutral_seat(env, procs):
    runtime = Path(env['XDG_RUNTIME_DIR'])
    assert runtime.parent.name.startswith('p14m-q-')
    assert env['WAYLAND_DISPLAY'].startswith('p14m-wl-')
    source = (PARENT / 'p5-seat.c').read_text().replace('"p5-virtual-", 11', '"p14m-wl-", 8')
    name = runtime.name
    (runtime / 'seat.c').write_text(source.replace('"p5-qml.", 7', f'"{name}", {len(name) + 1}'))
    xml = '/usr/share/plasma-wayland-protocols/fake-input.xml'
    for mode, dst in [('client-header', 'fake-input-client.h'), ('private-code', 'fake-input.c')]:
        sp.run(['wayland-scanner', mode, xml, runtime / dst], check=True)
    binary = runtime / 'p14m-seat'
    sp.run(['cc', runtime / 'seat.c', runtime / 'fake-input.c', '-lwayland-client', '-o', binary], check=True)
    seat = sp.Popen([binary], env=env, stdin=sp.PIPE, stdout=sp.PIPE, bufsize=0, start_new_session=True)
    procs.append(seat)
    assert seat.stdin and seat.stdout
    with selectors.DefaultSelector() as sel:
        sel.register(seat.stdout, selectors.EVENT_READ)
        assert sel.select(10) and seat.stdout.readline().strip() == b'P5_SEAT_ACK 0'
        seat.stdin.write(b'move 10 790\n')
        assert sel.select(10) and seat.stdout.readline().strip() == b'P5_SEAT_ACK 1'
    print('P14M_WAYLAND_READY pointer=(10,790)', flush=True)


def load(name, file):
    if file == 'parity-qml.py':
        # Reuse the driver, injecting the private seat after compositor readiness
        # and before the app maps. Retain it in the driver's cleanup list.
        path = PARENT / file
        src = path.read_text()
        for old, new in (
            ('prefix=\'q-\'', "prefix='p14m-q-'"),
            ("sock = f'parity-qml-{os.getpid()}'", "sock = f'p14m-wl-{os.getpid()}'"),
            ("app_plan['out'] = str(out)", "app_plan['out'] = str(out)\n    if os.environ.get('P14M_SETTINGS_RECTS') == '1': app_plan['settingsRects'] = True"),
            ("env = dict(app_env, WAYLAND_DISPLAY=sock, QT_QPA_PLATFORM='wayland')",
             "env = dict(app_env, WAYLAND_DISPLAY=sock, QT_QPA_PLATFORM='wayland')\n"
             "            if app_plan.get('settingsRects'): env['PATH'] = output_fixture(root)\n"
             "            start_neutral_seat(env, procs)"),
        ):
            assert src.count(old) == 1, old
            src = src.replace(old, new)
        m = ModuleType(name)
        m.__dict__.update(__file__=str(path), start_neutral_seat=start_neutral_seat, output_fixture=output_fixture)
        exec(compile(src, str(path), 'exec'), m.__dict__)
        return m
    m = original_load(name, file)
    if file == 'parity-tauri.py':
        grab = m.Grabber
        fixtures = os.environ.get('P14M_SETTINGS_RECTS') == '1'
        old_wrap = m.wrap_prefix

        def wrap(root, binary, display):
            argv = old_wrap(root, binary, display)
            if fixtures:
                i = argv.index('--chdir')
                argv[i:i] = ['--setenv', 'PATH', output_fixture(root)]
            return argv

        m.wrap_prefix = wrap

        class NeutralGrabber(grab):
            def __init__(self):
                import os
                # `-displayfd` indicates readiness, but also verify an actual
                # client can open this fresh display before the grabber starts.
                display = os.environ['DISPLAY']
                assert re.fullmatch(r':\d+', display)
                sp.run(['xdpyinfo', '-display', display], check=True, timeout=10, stdout=sp.DEVNULL)
                super().__init__()
                x = c.CDLL('libX11.so.6')
                self.bind(x, 'XWarpPointer', self.Int, self.Ptr, self.Xid, self.Xid,
                          *([self.Int] * 6))(self.dpy, 0, self.root, 0, 0, 0, 0, 10, 790)
                self.bind(x, 'XSync', self.Int, self.Ptr, self.Int)(self.dpy, 0)
                print(f'P14M_DISPLAY_READY {display} pointer=(10,790)', flush=True)

        m.Grabber = NeutralGrabber
        old_settings = m.Runner.state_settings

        def settings(self, st):
            old_settings(self, st)
            script = (HERE / 'settings-dom.js').read_text()
            sections = self.ev("[...document.querySelectorAll('.settings-rail > button')].map(b=>b.dataset.section)")
            pages = {}
            assert sections and len(sections) == 8, sections
            for section in sections:
                self.click(f'.settings-rail > button[data-section="{section}"]')
                self.settle(0)
                assert self.ev("document.querySelector('.settings-rail [aria-current=page]').dataset.section") == section
                pages[section] = self.ev(script)
                assert pages[section]['cards'] and pages[section]['rows'], section
            if fixtures:
                assert pages['notch']['monitors'] == OUTPUTS, pages['notch']['monitors']
            (self.out / 'settings-dom.json').write_text(json.dumps(pages, indent=2) + '\n')

        m.Runner.state_settings = settings
    return m


if __name__ == '__main__':
    cap.load = load
    cap.main()
