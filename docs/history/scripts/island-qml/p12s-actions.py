#!/usr/bin/env python3
"""Lane S P12: click EVERY side quick action with one persistent fake seat in private KWin and assert
the backend effect plus the lit state.  Stubs (all on this run's private buses only):
ScreenSaver (inhibitor), MPRIS player, UPower PowerProfiles (system bus), KWin ColorPicker (session bus
name org.kde.KWin is served by a stub when --stub-kwin-picker, else by the real private kwin_wayland),
fixture pactl/spectacle under $TMPDIR/hi-fx (control_fakes.py).
Usage: p12s-actions.py --bin target/debug/monolith-qml-island --out <scratch>/p12s-actions-N [--only a,b]
"""
import argparse
import copy
import json
import re
import os
from pathlib import Path
import shutil
import subprocess as sp
import sys
import time

from parity_fixture import SETTINGS

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
FAKES = REPO / 'core/tests/helpers/control_fakes.py'
BUTTONS = ['keepAwake', 'screenshot', 'pickColour', 'toggleDnd', 'micMute', 'cyclePowerProfile',
           'toggleGameMode', 'toggleAutoclicker', 'playPause', 'nextTrack', 'previousTrack']


def stub(kind):
    from gi.repository import Gio, GLib
    bus_type = Gio.BusType.SYSTEM if kind == 'ppd' else Gio.BusType.SESSION
    addr = os.environ['STUB_BUS']
    bus = Gio.DBusConnection.new_for_address_sync(
        addr, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)

    def own(name):
        r = bus.call_sync('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', 'RequestName',
                          GLib.Variant('(su)', (name, 4)), None, Gio.DBusCallFlags.NONE, 2000, None)
        assert r.unpack() == (1,), r.unpack()

    def reg(path, xml, call, get=None):
        bus.register_object(path, Gio.DBusNodeInfo.new_for_xml(xml).interfaces[0], call, get, None)

    if kind == 'screensaver':
        def call(_c, _s, _p, _i, method, params, inv):
            print('INHIBIT' if method == 'Inhibit' else 'UNINHIBIT', flush=True)
            inv.return_value(GLib.Variant('(u)', (42,)) if method == 'Inhibit' else None)
        reg('/org/freedesktop/ScreenSaver', '''<node><interface name="org.freedesktop.ScreenSaver">
          <method name="Inhibit"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="u" direction="out"/></method>
          <method name="UnInhibit"><arg type="u" direction="in"/></method></interface></node>''', call)
        own('org.freedesktop.ScreenSaver')
    elif kind == 'mpris':
        state = {'status': 'Playing'}

        def call(_c, _s, _p, iface, method, params, inv):
            if iface.endswith('.Player'):
                print('MPRIS ' + method, flush=True)
                if method == 'PlayPause':
                    state['status'] = 'Paused' if state['status'] == 'Playing' else 'Playing'
                    bus.emit_signal(None, '/org/mpris/MediaPlayer2', 'org.freedesktop.DBus.Properties', 'PropertiesChanged',
                                    GLib.Variant('(sa{sv}as)', ('org.mpris.MediaPlayer2.Player',
                                                                {'PlaybackStatus': GLib.Variant('s', state['status'])}, [])))
            inv.return_value(None)

        def get(_c, _s, _p, iface, prop):
            table = {'PlaybackStatus': GLib.Variant('s', state['status']),
                     'Metadata': GLib.Variant('a{sv}', {'xesam:title': GLib.Variant('s', 'Fixture'),
                                                       'mpris:trackid': GLib.Variant('o', '/t/1'),
                                                       'mpris:length': GLib.Variant('x', 200_000_000)}),
                     'Position': GLib.Variant('x', 5_000_000), 'CanControl': GLib.Variant('b', True),
                     'CanPlay': GLib.Variant('b', True), 'CanPause': GLib.Variant('b', True),
                     'CanGoNext': GLib.Variant('b', True), 'CanGoPrevious': GLib.Variant('b', True),
                     'CanSeek': GLib.Variant('b', False), 'Rate': GLib.Variant('d', 1.0),
                     'Identity': GLib.Variant('s', 'Fixture'), 'DesktopEntry': GLib.Variant('s', 'fixture')}
            return table.get(prop)
        reg('/org/mpris/MediaPlayer2', '''<node><interface name="org.mpris.MediaPlayer2.Player">
          <method name="PlayPause"/><method name="Next"/><method name="Previous"/><method name="Play"/><method name="Pause"/>
          <property name="PlaybackStatus" type="s" access="read"/><property name="Metadata" type="a{sv}" access="read"/>
          <property name="Position" type="x" access="read"/><property name="CanControl" type="b" access="read"/>
          <property name="CanPlay" type="b" access="read"/><property name="CanPause" type="b" access="read"/>
          <property name="CanGoNext" type="b" access="read"/><property name="CanGoPrevious" type="b" access="read"/>
          <property name="CanSeek" type="b" access="read"/><property name="Rate" type="d" access="read"/></interface></node>''', call, get)
        reg('/org/mpris/MediaPlayer2', '''<node><interface name="org.mpris.MediaPlayer2">
          <property name="Identity" type="s" access="read"/><property name="DesktopEntry" type="s" access="read"/></interface></node>''', call, get)
        own('org.mpris.MediaPlayer2.p12sfixture')
    elif kind == 'ppd':
        state = {'active': 'balanced'}
        IFACE = 'org.freedesktop.UPower.PowerProfiles'

        def props():
            return {'ActiveProfile': GLib.Variant('s', state['active']),
                    'Profiles': GLib.Variant('aa{sv}', [{'Profile': GLib.Variant('s', n), 'Driver': GLib.Variant('s', 'fixture')}
                                                        for n in ('power-saver', 'balanced', 'performance')]),
                    'PerformanceDegraded': GLib.Variant('s', ''),
                    'ActiveProfileHolds': GLib.Variant('aa{sv}', [])}

        def call(_c, _s, _p, _i, method, params, inv):
            if method == 'GetAll':
                inv.return_value(GLib.Variant('(a{sv})', (props(),)))
            elif method == 'Get':
                inv.return_value(GLib.Variant('(v)', (props()[params.unpack()[1]],)))
            elif method == 'Set':
                _i2, _prop, value = params.unpack()
                state['active'] = value
                print('PPD ' + value, flush=True)
                bus.emit_signal(None, '/org/freedesktop/UPower/PowerProfiles', 'org.freedesktop.DBus.Properties',
                                'PropertiesChanged', GLib.Variant('(sa{sv}as)', (IFACE, {'ActiveProfile': GLib.Variant('s', value)}, [])))
                inv.return_value(None)
        bus.register_object('/org/freedesktop/UPower/PowerProfiles', Gio.DBusNodeInfo.new_for_xml('''<node>
          <interface name="org.freedesktop.DBus.Properties">
          <method name="Get"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="out"/></method>
          <method name="GetAll"><arg type="s" direction="in"/><arg type="a{sv}" direction="out"/></method>
          <method name="Set"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="in"/></method>
          </interface></node>''').interfaces[0], call, None, None)
        own(IFACE)
    elif kind == 'ppd-unused':
        state = {'active': 'balanced'}

        def call(_c, _s, _p, iface, method, params, inv):
            if method == 'Set':
                _i, prop, value = params.unpack()
                state['active'] = value
                print('PPD ' + value, flush=True)
                bus.emit_signal(None, '/org/freedesktop/UPower/PowerProfiles', 'org.freedesktop.DBus.Properties',
                                'PropertiesChanged', GLib.Variant('(sa{sv}as)', ('org.freedesktop.UPower.PowerProfiles',
                                                                                {'ActiveProfile': GLib.Variant('s', value)}, [])))
            inv.return_value(None)

        def get(_c, _s, _p, iface, prop):
            if prop == 'ActiveProfile':
                return GLib.Variant('s', state['active'])
            if prop == 'Profiles':
                return GLib.Variant('aa{sv}', [{'Profile': GLib.Variant('s', n), 'Driver': GLib.Variant('s', 'fixture')}
                                               for n in ('power-saver', 'balanced', 'performance')])
            if prop == 'PerformanceDegraded':
                return GLib.Variant('s', '')
            if prop == 'ActiveProfileHolds':
                return GLib.Variant('aa{sv}', [])
            return None
        reg('/org/freedesktop/UPower/PowerProfiles', '''<node><interface name="org.freedesktop.UPower.PowerProfiles">
          <property name="ActiveProfile" type="s" access="readwrite"/><property name="Profiles" type="aa{sv}" access="read"/>
          <property name="PerformanceDegraded" type="s" access="read"/><property name="ActiveProfileHolds" type="aa{sv}" access="read"/>
          </interface></node>''', call, get)
        bus.register_object('/org/freedesktop/UPower/PowerProfiles',
                            Gio.DBusNodeInfo.new_for_xml('''<node><interface name="org.freedesktop.DBus.Properties">
          <method name="Set"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="in"/></method>
          </interface></node>''').interfaces[0], call, None, None)
        own('org.freedesktop.UPower.PowerProfiles')
    print('STUB_READY', flush=True)
    GLib.MainLoop().run()


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--bin', type=Path, required=True)
    p.add_argument('--out', type=Path, required=True)
    p.add_argument('--only', default='')
    p.add_argument('--scheme', default='skin')
    a = p.parse_args()
    out = a.out.resolve()
    assert out.name.startswith('p12s-')
    out.mkdir(mode=0o700)
    run = out / 'r'
    for name in ('r', 'config', 'data', 'home', 'state', 'cache'):
        (out / name).mkdir(mode=0o700)
    sock = f'p12s-wl-{os.getpid()}'
    assert len(os.fsencode(run / sock)) <= 107
    config = out / 'config'
    stubh = out / 'home/.hermes/hermes-agent'
    for folder in (stubh / '.hermes/bin', stubh / 'pm', stubh / 'hermes_cli', out / 'home/.hermes/skins'):
        folder.mkdir(parents=True)
    (stubh / '.hermes/bin/hermes').write_text('exec /usr/bin/python3\n')
    (stubh / 'pm/environments.py').write_text('def selected_venv(root): return root\ndef site_packages(venv): return []\n')
    (stubh / 'hermes_cli/config.py').write_text('def load_config_readonly(): return {}\n')
    (stubh / 'hermes_cli/skin_engine.py').write_text('class Skin:\n name="scratch"\n def get_color(self,key,default): return default\ndef init_skin_from_config(cfg): pass\ndef get_active_skin(): return Skin()\n')
    fx = run / 'hi-fx'
    for d in ('bin', 'home', 'run', 'config', 'data', 'cache'):
        (fx / d).mkdir(parents=True)
    for n in ('pactl', 'tailscale', 'hermes-fish', 'spectacle', 'checkupdates', 'paru'):
        shutil.copyfile(FAKES, fx / 'bin' / n)
        (fx / 'bin' / n).chmod(0o700)
    (fx / 'state.json').write_text(json.dumps({'sinks': [], 'streams': [], 'default': '', 'mic': False, 'voice': 'a', 'voices': ['a'],
                                               'tailscale': {'BackendState': 'Running', 'Peer': {}}, 'checkupdates': {}, 'paru': {}}))
    settings = dict(copy.deepcopy(SETTINGS), animationSpeed=125, hoverDelay=1200, displayBackend='wayland')
    for module in settings['moduleRegistry']['modules']:
        if module['id'] in ('system-tiles', 'quick-toggles', 'autoclicker'):
            module['enabled'] = True
    names = [b for b in BUTTONS if not a.only or b in a.only.split(',')]
    spots = [('left', i) for i in range(5)] + [('right', i) for i in range(5)] + [('bottom', i) for i in range(7)]
    buttons = [dict(id=n.lower(), side=spots[i][0], slot=spots[i][1], action=n, label=None)
               for i, n in enumerate(names)]
    lay = {'version': 1, 'preset': {'custom': {'width': 760, 'maxHeight': 640}}, 'unchangedSizing': False,
           'buttonDiameter': 40, 'gap': 10, 'buttons': buttons}
    (config / 'layout.json').write_text(json.dumps(lay))
    for name, value in [('settings', settings), ('appearance', a.scheme)]:
        (config / f'{name}.json').write_text(json.dumps(value))
    sess = f'unix:path={run}/bus'
    env = dict(PATH='/usr/bin:/bin', HOME=str(out / 'home'), LANG='C.UTF-8', TMPDIR=str(run),
               XDG_RUNTIME_DIR=str(run), XDG_CONFIG_HOME=str(config), XDG_DATA_HOME=str(out / 'data'),
               XDG_STATE_HOME=str(out / 'state'), XDG_CACHE_HOME=str(out / 'cache'),
               DBUS_SESSION_BUS_ADDRESS=sess, DBUS_SYSTEM_BUS_ADDRESS=f'unix:path={run}/sysbus',
               PULSE_SERVER=f'unix:{run}/no-pulse', PIPEWIRE_REMOTE='no-pipewire', ALSA_CONFIG_PATH='/dev/null',
               MONOLITH_RUNTIME_DIR=str(run), MONOLITH_CONFIG_DIR=str(config), MONOLITH_DATA_DIR=str(out / 'data'),
               MONOLITH_REPO_ROOT=str(REPO), HERMES_ISLAND_TEST='1', QT_FORCE_STDERR_LOGGING='1',
               HERMES_ISLAND_CONTROLS_SESSION_BUS=sess, HERMES_ISLAND_CONTROLS_SYSTEM_BUS=f'unix:path={run}/sysbus',
               HERMES_ISLAND_CONTROLS_FIXTURE=str(fx))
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

    results = {}
    try:
        source = (HERE / 'p5-seat.c').read_text().replace('"p5-virtual-", 11', '"p12s-wl-", 8').replace('"p5-qml.", 7', '"r", 2')
        (out / 'seat.c').write_text(source)
        xml = '/usr/share/plasma-wayland-protocols/fake-input.xml'
        for mode, dst in [('client-header', 'fake-input-client.h'), ('private-code', 'fake-input.c')]:
            sp.run(['wayland-scanner', mode, xml, out / dst], check=True)
        seat_bin = out / 'p12s-seat'
        sp.run(['cc', out / 'seat.c', out / 'fake-input.c', '-lwayland-client', '-o', seat_bin], check=True)
        start('bus.log', ['dbus-daemon', '--session', f'--address={sess}', '--nofork', '--nosyslog'])
        start('sysbus.log', ['dbus-daemon', '--session', f'--address=unix:path={run}/sysbus', '--nofork', '--nosyslog'])
        assert wait('file', run / 'bus') and wait('file', run / 'sysbus')
        start('kwin.log', ['kwin_wayland', '--virtual', '--socket', sock, '--width', '1280', '--height', '800',
                           '--no-lockscreen', '--no-global-shortcuts', '--no-kactivities'], {'QT_QPA_PLATFORM': 'offscreen'})
        assert wait('file', run / sock)
        for kind, bus in (('screensaver', sess), ('mpris', sess), ('ppd', env['DBUS_SYSTEM_BUS_ADDRESS'])):
            start(f'{kind}.log', ['/usr/bin/python3', __file__, '--stub', kind], {'STUB_BUS': bus})
            assert wait('log', out / f'{kind}.log', '^STUB_READY$'), kind
        wayland = {'WAYLAND_DISPLAY': sock, 'QT_QPA_PLATFORM': 'wayland'}
        seat = start('seat.log', [seat_bin], wayland, stdin=True)
        assert wait('log', out / 'seat.log', '^P5_SEAT_ACK 0$')
        app_log = out / 'app.log'
        start('app.log', [a.bin.resolve(), '--test-instance', '--data-dir', out / 'data', '--fixture-pty', '--ui', 'island',
                          '--test-mode', 'p12s-probe'], wayland)
        seq = 0

        def input_(command):
            nonlocal seq
            seat.stdin.write((command + '\n').encode())
            seat.stdin.flush()
            seq += 1
            assert wait('log', out / 'seat.log', f'^P5_SEAT_ACK {seq}$', 5), command

        def nth(log, marker):
            return len([l for l in log.read_text(errors='replace').splitlines() if marker in l]) if log.exists() else 0

        def open_island():
            n = nth(app_log, 'P12S_BUTTONS')
            input_('move 640 20')
            input_('press')
            input_('release')
            assert wait('log', app_log, 'P12S_BUTTONS', 1) or True
            deadline = time.time() + 20
            while time.time() < deadline and nth(app_log, 'P12S_BUTTONS') <= n:
                wait('log', app_log, 'P12S_BUTTONS', 1)
            raw = [l for l in app_log.read_text(errors='replace').splitlines() if 'P12S_BUTTONS' in l]
            assert len(raw) > n, 'island did not open'
            return {b['name']: b for b in json.loads(raw[-1].split('P12S_BUTTONS', 1)[1])}

        def click(b):
            input_(f"move {b['x']} {b['y']}")
            input_('press')
            input_('release')

        def lit_log(name):
            return [l.split()[-1] for l in app_log.read_text(errors='replace').splitlines() if f'P12S_LIT {name} ' in l]

        def ok(name, cond, why=''):
            results[name] = bool(cond)
            print(('PASS ' if cond else 'FAIL ') + name + (' ' + why if why and not cond else ''), flush=True)

        assert wait('log', app_log, 'P12S_READY', 40), 'island never reached the idle pill'
        btn = open_island()
        print('buttons', sorted(btn), flush=True)
        icon = {'keepAwake': 'coffee', 'screenshot': 'camera', 'pickColour': 'picker', 'toggleDnd': 'moon', 'micMute': 'mic',
                'cyclePowerProfile': 'power', 'toggleGameMode': 'gamepad', 'toggleAutoclicker': 'cursor',
                'playPause': 'play', 'nextTrack': 'next', 'previousTrack': 'prev'}
        calls = fx / 'calls.jsonl'

        def spectacle_calls():
            return [l for l in calls.read_text().splitlines() if '"spectacle"' in l] if calls.exists() else []

        def mic_state():
            return json.loads((fx / 'state.json').read_text()).get('mic')

        def lit_wait(name, value, timeout=6):
            deadline = time.time() + timeout
            while time.time() < deadline:
                states = lit_log(name)
                if states and states[-1] == value:
                    return True
                wait('log', app_log, f'P12S_LIT {name} {value}', 1)
            return bool(lit_log(name)) and lit_log(name)[-1] == value

        def log_has(log, marker, timeout=5):
            return wait('log', out / log, marker, timeout)

        for action in names:
            name = icon[action]
            if name not in btn:
                ok(action, False, 'button not present')
                continue
            if action == 'keepAwake':
                click(btn[name])
                on = lit_wait(name, 'true') and log_has('screensaver.log', '^INHIBIT$')
                click(btn[name])
                off = lit_wait(name, 'false') and log_has('screensaver.log', '^UNINHIBIT$')
                ok(action, on and off, f'on={on} off={off}')
            elif action == 'screenshot':
                n = len(spectacle_calls())
                click(btn[name])
                deadline = time.time() + 6
                while time.time() < deadline and len(spectacle_calls()) <= n:
                    wait('log', app_log, 'zzz-never', 0.2)
                ok(action, len(spectacle_calls()) > n, 'spectacle -r not run')
                btn = open_island()
            elif action == 'pickColour':
                click(btn[name])
                # KWin's picker now owns the pointer: the next click picks the pixel under it.
                picked = False
                deadline = time.time() + 8
                while time.time() < deadline and not picked:
                    wait('log', out / 'kwin.log', 'zzz-never', 0.5)
                    input_('move 300 500')
                    input_('press')
                    input_('release')
                    clip = sp.run(['wl-paste', '-n'], env=dict(env, **wayland), capture_output=True, text=True, timeout=5).stdout
                    picked = bool(re.fullmatch(r'#[0-9a-fA-F]{6}', clip.strip()))
                ok(action, picked, 'no #rrggbb on the clipboard after the picker click')
                btn = open_island()
            elif action == 'toggleDnd':
                click(btn[name])
                on = lit_wait(name, 'true')
                click(btn[name])
                off = lit_wait(name, 'false')
                ok(action, on and off, f'on={on} off={off}')
            elif action == 'micMute':
                import socket

                def pa_change():
                    # The fake pactl's `subscribe` relays datagrams sent to its sub-* socket, like pulse events.
                    for sub in fx.glob('sub-*'):
                        s = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
                        try:
                            s.sendto(b"Event 'change' on source #1\n", str(sub))
                        except OSError:
                            pass
                        s.close()
                click(btn[name])
                wait('log', out / 'r/hi-fx/calls.jsonl', 'set-source-mute.*"1"', 5)
                pa_change()
                on = lit_wait(name, 'true') and mic_state() is True
                click(btn[name])
                wait('log', out / 'r/hi-fx/calls.jsonl', 'set-source-mute.*"0"', 5)
                pa_change()
                off = lit_wait(name, 'false') and mic_state() is False
                ok(action, on and off, f'on={on} off={off}')
            elif action == 'cyclePowerProfile':
                click(btn[name])
                ok(action, log_has('ppd.log', '^PPD ', 5), 'PowerProfiles ActiveProfile not set')
            elif action == 'toggleGameMode':
                click(btn[name])
                on = lit_wait(name, 'true')
                click(btn[name])
                off = lit_wait(name, 'false')
                ok(action, on and off, f'on={on} off={off}')
            elif action == 'toggleAutoclicker':
                click(btn[name])          # starting tucks the island away (side-actions.ts:62)
                on = False
                deadline = time.time() + 20
                while time.time() < deadline and not on:
                    btn = open_island()
                    on = btn[name]['lit']
                    if not on:
                        input_('move 640 20')  # pill click: close again and retry
                        input_('press')
                        input_('release')
                        wait('log', app_log, 'zzz-never', 0.5)
                click(btn[name])
                off = lit_wait(name, 'false')
                ok(action, on and off, f'on={on} off={off}')
            elif action in ('playPause', 'nextTrack', 'previousTrack'):
                click(btn[name])
                method = {'playPause': 'PlayPause', 'nextTrack': 'Next', 'previousTrack': 'Previous'}[action]
                ok(action, log_has('mpris.log', f'^MPRIS {method}$', 5), 'player method not called')
        (out / 'results.json').write_text(json.dumps(results, indent=1))
        return 0 if results and all(results.values()) else 1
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
    if sys.argv[1:2] == ['--stub']:
        stub(sys.argv[2])
    else:
        sys.exit(main())
