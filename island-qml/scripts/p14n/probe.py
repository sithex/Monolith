#!/usr/bin/env python3
"""Colour card regression probe with the real QML component and one private Wayland seat.

The fixture Backend records the exact wire command and simulates the reply, including failure.
It does not stand in for a real-clipboard test. --before loads 6fe03b4's unmodified card.
"""
import argparse
import json
import os
from pathlib import Path
import re
import selectors
import shlex
import shutil
import signal
import socket
import sys
import subprocess as sp
import tempfile
import time

HERE = Path(__file__).resolve().parent
SCRIPTS = HERE.parent
ROOT = SCRIPTS.parents[1]


def stream(proc, pattern, timeout=6):
    deadline = time.monotonic() + timeout
    with selectors.DefaultSelector() as sel:
        sel.register(proc.stdout, selectors.EVENT_READ)
        while sel.select(max(0, deadline - time.monotonic())):
            line = proc.stdout.readline().decode(errors='replace')
            if not line:
                raise AssertionError(f'exit ({proc.wait(timeout=3)}) before {pattern}')
            print(line.rstrip(), flush=True)
            match = re.search(pattern, line)
            if match:
                return match.group(1) if match.lastindex else ''
    raise AssertionError(f'timeout waiting for {pattern}')


def probe(args, out, r):
    procs = []
    env = {'PATH': '/usr/bin:/bin', 'LANG': 'C.UTF-8', 'HOME': str(r / 'home'),
           'XDG_RUNTIME_DIR': str(r / 'rt'), 'XDG_CONFIG_HOME': str(r / 'conf'),
           'XDG_CACHE_HOME': str(r / 'cache'), 'XDG_DATA_HOME': str(r / 'data'),
           'XDG_STATE_HOME': str(r / 'state'), 'DBUS_SESSION_BUS_ADDRESS': f'unix:path={r}/bus',
           'DBUS_SYSTEM_BUS_ADDRESS': f'unix:path={r}/no-system-bus', 'TMPDIR': str(r),
           'PIPEWIRE_RUNTIME_DIR': str(r / 'rt'), 'PIPEWIRE_REMOTE': 'p14n-no-audio',
           'PULSE_SERVER': f'unix:{r}/no-pulse', 'ALSA_CONFIG_PATH': '/dev/null'}
    for key in ('HOME', 'XDG_RUNTIME_DIR', 'XDG_CONFIG_HOME', 'XDG_CACHE_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME'):
        Path(env[key]).mkdir(mode=0o700)
    name = f'p14n-wl-{os.getpid()}'
    assert len(os.fsencode(r / 'rt' / name)) < 108
    wayland = {'WAYLAND_DISPLAY': name, 'QT_QPA_PLATFORM': 'wayland'}
    env.update(QML_IMPORT_PATH=str(r / 'modules'), QT_FORCE_STDERR_LOGGING='1')
    module = r / 'modules/com/monolith/island'
    module.mkdir(parents=True)
    (module / 'qmldir').write_text('module com.monolith.island\nsingleton Theme 1.0 Theme.qml\nsingleton Backend 1.0 Backend.qml\n')
    d = args.skin == 'dark'
    # Match the parity harness's generated skin (not the neutral theme).
    colors = dict(backdrop='#000000' if d else '#d6d7dc', background='#111111' if d else '#eff1f5', surface='#222222' if d else '#e6e9ef',
                  text='#dddddd' if d else '#4c4f69', accent='#dddddd' if d else '#8839ef',
                  error='#ff8888' if d else '#d20f39', border='#444444' if d else '#bcc0cc',
                  text_hint='#a3ffffff' if d else '#a3000000', text_secondary='#b8ffffff' if d else '#b8000000',
                  v_fill_hi='#1fffffff' if d else '#1f4c4f69', v_hover='#17ffffff' if d else '#174c4f69',
                  v_fill='#12ffffff', v_fill_soft='#0affffff', v_stroke='#24ffffff', v_track='#16ffffff')
    # qml(1) doesn't register the application fonts that main.rs registers.
    # Use the same converted files from this worktree, and fail if not built.
    font_loader = ''
    if not args.binary and not args.ping and args.font == 'openrunde':
        regular = next((ROOT / 'island-qml/target').glob('*/build/monolith-qml-island/*/out/OpenRunde-Regular.ttf'), None)
        assert regular, 'Build island-qml before probing paint (OpenRunde .ttf not found)'
        for weight in ('Regular', 'Medium', 'Semibold', 'Bold'):
            font = regular.with_name(f'OpenRunde-{weight}.ttf')
            assert font.is_file(), font
            shutil.copy(font, module)
            font_loader += f'property FontLoader font{weight}: FontLoader {{ source: "{font.name}" }}\n'
    ui_font = 'Noto Sans' if args.font == 'system' else 'OpenRunde'
    (module / 'Theme.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject {\n' + '\n'.join(f'property color {k}: "{v}"' for k, v in colors.items()) + '\nproperty bool reduce_motion: false\nproperty int animation_speed: 100\n' + f'property string font_family: "{ui_font}"\n' + 'property string mono_family: "DejaVu Sans Mono"\n' + font_loader + '}\n')
    shutil.copy(HERE / 'StubBackend.qml', module / 'Backend.qml')
    scene = ('PingProbe.qml' if args.ping else 'TopicsProbe.qml' if args.topics else
             'StackProbe.qml' if args.stack else 'StatesProbe.qml' if args.states or args.approvals else 'Probe.qml')
    shutil.copy(HERE / scene, r)
    if args.states or args.approvals:
        from fixture_data import APPROVALS, POPUPS
        fixtures = ('var approvals = ' + json.dumps(APPROVALS if args.approvals else {}) + ';\n'
                    'var popups = ' + json.dumps(POPUPS) + ';\n')
        (r / 'Fixtures.js').write_text('.pragma library\n' + fixtures)
    # Preserve the real relative imports (NotificationCard/ViewData and IslandIcon).
    (r / 'views').mkdir()
    (r / 'notices').mkdir()
    def source(name):
        dest = r / name
        rev = '6fe03b4' if args.before else args.source_rev
        if rev:
            dest.write_bytes(sp.check_output(['git', 'show', rev + ':island-qml/qml/' + name], cwd=ROOT))
        else:
            shutil.copy(ROOT / 'island-qml/qml' / name, dest)
    if not args.before or args.ping:
        source('notices/NoticeModel.js')
    if args.topics:
        source('views/ViewData.qml')
    if args.ping:
        for icon_file in ('views/ViewData.qml', 'IslandIcon.qml', 'IconMotion.js', 'ThemeCache.js'):
            dest = r / icon_file
            if args.before and icon_file != 'views/ViewData.qml':
                # The S icon renderer is common to both runs; no event handling is stubbed.
                dest.write_bytes(sp.check_output(['git', 'show', '0e0ff6e:island-qml/qml/' + icon_file], cwd=ROOT))
            else:
                source(icon_file)
        theme = module / 'Theme.qml'
        theme.write_text(theme.read_text().removesuffix('}\n') + 'function glyph_paths_json(name, active) { return "[]" }\n}\n')
    if args.stack or args.states or args.approvals:
        with (module / 'qmldir').open('a') as f:
            f.write('singleton Shell 1.0 Shell.qml\n')
        (module / 'Shell.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject { function report_hover_size(w, h) {} }\n')
        for stack_file in ('views/HoverNotice.qml', 'views/AppButton.qml', 'views/ButtonFeedback.qml',
                           'notices/NoticeController.qml'):
            source(stack_file)
        if args.before:
            source('notices/NoticeModel.js')
    if not args.ping:
        source('views/NotificationCard.qml')
        if args.before:
            (r / 'views/IslandIcon.qml').write_text('import QtQuick\nItem { property string name; property int size; property color tintColor }\n')
    # Re-use the audited P5 driver with a stricter lane-specific path prefix.
    seat = (SCRIPTS / 'p5-seat.c').read_text().replace('"p5-virtual-", 11', '"p14n-wl-", 8')
    seat = seat.replace('strncmp(strrchr(resolved, \'/\') + 1, "p5-qml.", 7)', 'memcmp(strrchr(runtime, \'/\') + 1, "rt", 3) || !strstr(resolved, "/p14n-probe-")')
    (r / 'seat.c').write_text(seat)
    xml = '/usr/share/plasma-wayland-protocols/fake-input.xml'
    for kind, dest in [('client-header', 'fake-input-client.h'), ('private-code', 'fake-input.c')]:
        sp.run(['wayland-scanner', kind, xml, dest], cwd=r, check=True)
    sp.run(['cc', '-Wall', '-Wextra', 'seat.c', 'fake-input.c', '-lwayland-client', '-o', 'p14n-seat'], cwd=r, check=True)

    def spawn(cmd, *, pipe=False, **override):
        with (out / (Path(cmd[0]).name + '.log')).open('wb') as log:
            p = sp.Popen(cmd, env=env | override, cwd=out, stdout=sp.PIPE if pipe else log,
                         stdin=sp.PIPE if pipe else None, stderr=sp.STDOUT if pipe else log,
                         start_new_session=True, bufsize=0)
        procs.append(p)
        return p

    def readyfile(path):
        deadline = time.monotonic() + 25.0
        p = Path(path)
        while not p.exists():
            if time.monotonic() >= deadline:
                raise TimeoutError(f'timed out waiting for {path}')
            time.sleep(0.05)

    try:
        spawn(['dbus-daemon', '--session', f'--address=unix:path={r}/bus', '--nofork', '--nosyslog'])
        readyfile(r / 'bus')
        spawn(['kwin_wayland', '--virtual', '--socket', name, '--width', '1280', '--height', '800',
               '--no-lockscreen', '--no-global-shortcuts', '--no-kactivities'], QT_QPA_PLATFORM='offscreen')
        readyfile(r / 'rt' / name)
        s = spawn([str(r / 'p14n-seat')], pipe=True, **wayland)
        stream(s, 'P5_SEAT_ACK 0', 20)
        assert s.stdin is not None
        s.stdin.write(b'move 1200 700\n')
        stream(s, r'P5_SEAT_ACK \d+')
        if args.binary:
            live(args, r, spawn, s, wayland)
            return
        if args.gear:
            import gear
            path = gear.prepare(r, ROOT / 'island-qml/qml', HERE, module, args.source_rev)
            a = spawn(['/usr/lib/qt6/bin/qml', str(path)], pipe=True, **wayland)
            gear.check(a, s, stream)
            return
        a = spawn(['/usr/lib/qt6/bin/qml', str(r / scene)], pipe=True, **wayland)

        if args.ping:
            assert stream(a, r'P14N_PING (PASS|FAIL)', 12) == 'PASS'
            assert a.wait(timeout=5) == 0
            return
        if args.topics:
            assert stream(a, r'P14N_TOPICS (PASS|FAIL)', 12) == 'PASS'
            assert a.wait(timeout=5) == 0
            return
        if args.states or args.approvals:
            stream(a, r'P14N_STATES PASS', 20)
            assert a.wait(timeout=5) == 0
            return
        if args.stack:
            assert s.stdin is not None
            ready = json.loads(stream(a, 'P14N_STACK (?:READY|FAIL) (.*)', 15))
            assert isinstance(ready, dict), ready
            for dest, result in [(list(map(round, ready['target'])), 'HELD'), ([1200, 700], 'PASS')]:
                s.stdin.write(('move ' + ' '.join(map(str, dest)) + '\n').encode())
                stream(s, 'P5_SEAT_ACK [0-9]+')
                response = json.loads(stream(a, f'P14N_STACK (?:{result}|FAIL) (.*)', 15))
                assert isinstance(response, dict), response
            assert a.wait(timeout=5) == 0
            return

        def send(cmd, event=None):
            now = time.time_ns() // 1_000_000
            print(f'INPUT {now} {cmd}', flush=True)
            s.stdin.write((cmd + '\n').encode())
            stream(s, 'P5_SEAT_ACK [0-9]+')
            return now if not event else wait(event)

        def wait(event):
            return json.loads(stream(a, rf'P14N (?:{event}|FAIL) (.+)'))

        wire = ['#12ab34', 'rgb(18, 171, 52)', '#12ab34']
        for phase in range(4):
            ready = wait('READY')
            assert isinstance(ready, dict), ready
            assert ready['phase'] == phase and all(abs(a - b) <= 1 for a, b in zip(ready['card'], [10, 42, 400, 117.2])), ready
            assert ready['swatch'][2:] == [56,56], ready
            x,y = ready['bg' if phase == 3 else 'target']
            send(f'move {x} {y}', 'HOVER' if phase != 3 else None)
            pressed = send('press', 'DOWN' if phase != 3 else None)
            released = send('release')
            if phase < 3:
                call = wait('CALL')
                assert call['name'] == 'terminal_copy' and call['args'] == {'text': wire[phase]}, call
                assert 0 <= call['at'] - released <= 80 and pressed['at'] <= call['at'], (pressed, released, call)
                result = wait('RESULT')
                assert 0 <= result['at'] - call['at'] <= 100, result
                assert result['copied'] == (phase != 2) and result['failed'] == (phase == 2), result
            if phase == 2:
                readyfile(out / 'result-2.png')
                send('move ' + ' '.join(map(str, ready['bg'])))
                send('press')
                send('release')
            dismissed = wait('DISMISS')
            if phase < 2:
                assert 630 <= dismissed['delay'] <= 690, dismissed
        print('P14N_PROBE=PASS')
    finally:
        for p in reversed(procs):
            if p.poll() is None:
                os.killpg(p.pid, signal.SIGTERM)
                try:
                    p.wait(timeout=5)
                except sp.TimeoutExpired:
                    os.killpg(p.pid, signal.SIGKILL)
                    p.wait()


def live(args, r, spawn, seat, wayland):
    conf = r / 'conf'
    settings: dict[str, object] = dict(displayBackend='wayland', animationSpeed=100, notificationsEnabled=True,
                    hoverDelay=1200, toastTtlMs=6500,
                    moduleRegistry={'modules': [{'id': 'system-tiles', 'enabled': True}]})
    prior_rules = [dict(app='Colour picker', urgency='app', soundId='', popup=True, sound=False),
                   dict(app='Other app', urgency='app', soundId='', popup=False, sound=True)]
    if args.live_banner or args.live_approval:
        settings.update(systemNotificationMirror=True, silenceKdePopups=True, notificationSound=False)
    if args.live_approval:
        settings.update(terminalCommand=shlex.join([sys.executable, str(HERE / 'approval-child.py'), str(r)]), approvalsInNotch=True)
    if args.live_mute:
        settings['notificationAppRules'] = prior_rules
    layout = {'version': 1, 'preset': {'custom': {'width': 760, 'maxHeight': 640}},
              'buttonDiameter': 40, 'gap': 10,
              'buttons': [{'id': 'pick', 'side': 'left', 'slot': 0, 'action': 'pickColour'}]}
    for name, value in [('settings', settings), ('layout', layout),
                        ('appearance', 'catppuccin-latte' if args.skin == 'latte' else 'skin')]:
        (conf / f'{name}.json').write_text(json.dumps(value))
    stub = r / 'home/.hermes/hermes-agent'
    for sub in ['.hermes/bin', 'pm', 'hermes_cli']:
        (stub / sub).mkdir(parents=True)
    (stub / '.hermes/bin/hermes').write_text('exec /usr/bin/python3\n')
    (stub / 'pm/environments.py').write_text('def selected_venv(r): return r\ndef site_packages(v): return []\n')
    (stub / 'hermes_cli/config.py').write_text('def load_config_readonly(): return {}\n')
    (stub / 'hermes_cli/skin_engine.py').write_text('class Skin:\n name="scratch"\n def get_color(self,k,d): return d\ndef init_skin_from_config(c): pass\ndef get_active_skin(): return Skin()\n')
    args.out = args.out.resolve()
    owner = None
    if args.live_banner or args.live_approval:
        owner = spawn(['/usr/bin/python3', str(HERE / 'notification-owner.py')], pipe=True)
        stream(owner, 'P14N_OWNER_READY')
    listener = None
    if args.live_approval:
        listener = socket.socket(socket.AF_UNIX)
        listener.bind(str(r / 'p14n-a'))
        listener.listen(1)
        listener.settimeout(12)
    # A second private monitor observes when the real KWin picker has received its request.
    monitor = spawn(['dbus-monitor', '--session', "type='method_call',interface='org.kde.kwin.ColorPicker',member='pick'"], pipe=True)
    stream(monitor, 'NameAcquired', 10)
    pty_args = [] if args.live_approval else ['--fixture-pty']
    app = spawn([str(args.binary.resolve()), '--test-instance', '--data-dir', str(r / 'data'),
                 *pty_args, '--ui', 'island', '--test-mode', 'p12s-probe'],
                pipe=True, **wayland, QML_IMPORT_PATH='', HERMES_ISLAND_TEST='1',
                MONOLITH_CONFIG_DIR=str(conf), MONOLITH_RUNTIME_DIR=str(r / 'rt'),
                HERMES_ISLAND_CONTROLS_SESSION_BUS=f'unix:path={r}/bus',
                MONOLITH_REPO_ROOT=str(ROOT))
    def send(cmd):
        at = time.time_ns() // 1_000_000
        print(f'INPUT {at} {cmd}', flush=True)
        seat.stdin.write((cmd + '\n').encode())
        stream(seat, r'P5_SEAT_ACK \d+')
        return at

    def click(x, y):
        send(f'move {x} {y}')
        send('press')
        return send('release')

    stream(app, 'P12S_READY', 40)

    if args.live_banner or args.live_approval:
        assert owner is not None
        stream(owner, 'Inhibit', 15)
        click(640, 20)
        stream(app, 'P12S_BUTTONS', 15)

        def notify(title):
            sender = spawn(['notify-send', '-a', 'P14N Probe', '-t', '7000', title, 'First line\nSecond line'], pipe=True)
            assert sender.wait(timeout=4) == 0, sender.stdout.read()
            return int(stream(owner, r'P14N_OWNER (\d+) Notify'))

        if args.live_approval:
            assert listener is not None
            conn, _ = listener.accept()
            listener.close()
            with conn, conn.makefile('rwb', buffering=0) as tty_events:
                def read_pty():
                    value = json.loads(tty_events.readline())
                    print('P14N_PTY', value, flush=True)
                    return value

                def approval():
                    return json.loads(stream(app, r'P14N_LIVE_APPROVAL (.*)', 5))

                assert read_pty()['event'] == 'ready'
                notify('Queued under approval')
                stream(app, r'P14N_LIVE_BANNER .*"phase":1,')
                click(640, 20)  # toggle the open island away
                send('move 1200 700')
                send('move 640 20')  # if closing leaves it still, hover it again
                tty_events.write(b'"p1"\n')
                assert read_pty()['event'] == 'request'
                first = approval()
                first_armed = approval() if not first['armed'] else first
                assert first_armed['armed'] and not first_armed['visiblePopups'], first_armed
                send('move ' + ' '.join(map(str, first_armed['buttons']['deny'])))
                tty_events.write(b'"p2"\n')
                assert read_pty()['event'] == 'request'
                second = approval()
                assert second['id'] != first_armed['id'] and second['text'] == 'echo scratch p2' and not second['armed'], second
                early = click(*second['buttons']['deny'])
                with selectors.DefaultSelector() as sel:
                    sel.register(conn, selectors.EVENT_READ)
                    armed = approval()
                    assert armed['id'] == second['id'] and armed['armed'] and not armed['pending'], armed
                    assert not sel.select(0), 'early click reached the PTY'
                # Qt Date.now and Python's wall clock can round the same instant differently.
                assert second['at'] - 3 <= early < armed['at'] and 400 <= armed['at'] - second['at'] <= 500, (second, early, armed)
                late = click(*armed['buttons']['deny'])
                event = read_pty()
                assert event['event'] == 'key' and event['prompt'] == 'p2' and event['value'] == '32', event
                assert 0 <= event['at'] - late <= 300, event
                print(f'P14N_LIVE_APPROVAL=PASS arm={armed["at"]-second["at"]}ms deny={event["at"]-late}ms', flush=True)
            return

        def banner(at, queued, old_id=None):
            frames = []
            while not frames or frames[-1]['phase'] < 1:
                frame = json.loads(stream(app, r'P14N_LIVE_BANNER (.*)', 4))
                assert frame['app'] == 'P14N Probe' and frame['queued'] == queued and frame['id'] != old_id, frame
                frames.append(frame)
            t0, end = frames[0]['at'], frames[-1]['at']
            assert 0 <= t0 - at < 500, frames
            assert len(frames) >= 3 and 80 <= end - t0 <= 210, frames
            assert all(a['phase'] <= b['phase'] for a, b in zip(frames, frames[1:])), frames
            assert abs(frames[-1]['rect'][3] - 36) <= 2, frames
            print(f'P14N_BANNER id={frames[-1]["id"]} queued={queued} ingress={t0-at}ms approach={end-t0}ms frames={len(frames)}')
            return frames[-1]
        first = banner(notify('First notification'), 0)
        banner(notify('Second notification'), 1, first['id'])
        print('P14N_LIVE_BANNER=PASS')
        return

    def pick_colour():
        click(640, 20)
        buttons = json.loads(stream(app, r'P12S_BUTTONS (.*)', 12))
        pick = next(b for b in buttons if b['name'] == 'picker')
        click(pick['x'], pick['y'])
        stream(monitor, 'member=pick', 12)
        click(300, 500)
        return json.loads(stream(app, r'P14N_LIVE_CARD (.*)', 15))

    if args.live_mute:
        card = pick_colour()
        assert card['muteButton'], card
        released = click(*card['muteButton'])
        muted = json.loads(stream(app, r'P14N_LIVE_RULES (.*)'))
        expected = [dict(prior_rules[0], popup=False), prior_rules[1]]
        assert muted['rules'] == expected and 0 <= muted['at'] - released < 500, muted
        # The production test restores the real rule; the strict variant diagnoses
        # whether the shell retains a clickable Undo without parking on the topline.
        if not args.keep_mute_pointer:
            send('move 640 20')
        marker = stream(app, r'(P14N_LIVE_UNDO .*|TypeError: .*)')
        assert marker.startswith('P14N_LIVE_UNDO '), marker
        undo = json.loads(marker.removeprefix('P14N_LIVE_UNDO '))
        assert 0 <= undo['at'] - muted['at'] < 6500, (undo, muted)
        # The 6500ms deadline is the reference lifetime, not a claim that
        # the shrink/morph settles as quickly as WebKit.
        at = click(*undo['center'])
        restored = json.loads(stream(app, r'P14N_LIVE_RULES (.*)'))
        assert restored['rules'] == prior_rules and 0 <= restored['at'] - at < 500, restored
        disk = json.loads((conf / 'settings.json').read_text())
        assert disk['notificationAppRules'] == prior_rules, disk['notificationAppRules']
        print(f'P14N_LIVE_MUTE=PASS undo_visible={undo["at"]-muted["at"]}ms restore={restored["at"]-at}ms', flush=True)
        return

    clipboard = spawn(['wl-paste', '--watch', 'sh', '-c', 'cat; printf "\\n"'], pipe=True, **wayland)
    for fmt in ('hex', 'rgb'):
        card = pick_colour()
        wanted = card[fmt]
        # Replace the picker's initial hex so the hex button must actually change the clipboard too.
        sentinel = f'p14n-sentinel-{fmt}'
        owner = spawn(['wl-copy', '--foreground', '--type', 'text/plain', sentinel], **wayland)
        stream(clipboard, f'^{sentinel}$')
        released = click(*card[f'{fmt}Button'])
        ack = json.loads(stream(app, r'P14N_LIVE_COPIED (.*)'))
        actual = stream(clipboard, f'^({re.escape(wanted)})$')
        assert actual == wanted == ack['text'], (actual, wanted, ack)
        assert 0 <= ack['at'] - released < 200, (ack, released)
        dismiss = int(stream(app, r'P14N_LIVE_DISMISS (\d+)'))
        assert 625 <= dismiss - ack['at'] <= 700, (ack, dismiss)
        print(f'P14N_CLIPBOARD {fmt} {actual!r} ack={ack["at"] - released}ms dismiss={dismiss - ack["at"]}ms', flush=True)
        owner.terminate()
        owner.wait(timeout=5)
    print('P14N_LIVE=PASS')


def main():
    ap = argparse.ArgumentParser()
    refs = ap.add_mutually_exclusive_group()
    refs.add_argument('--before', action='store_true')
    refs.add_argument('--source-rev', help='Use QML from a specified commit (e.g. pre-shadow or pre-overflow fix)')
    modes = ap.add_mutually_exclusive_group()
    modes.add_argument('--ping', action='store_true', help='exercise bell reaction on popup arrival')
    modes.add_argument('--stack', action='store_true', help='exercise the shared stack, including fake-seat pause and promotion')
    modes.add_argument('--topics', action='store_true', help='exercise out-of-order approval snapshots')
    modes.add_argument('--states', action='store_true', help='capture settled standalone card variants')
    modes.add_argument('--approvals', action='store_true', help='capture approval, clarify and read-only notices')
    modes.add_argument('--gear', action='store_true', help='verify the real history gear with cold and warm Settings')
    modes.add_argument('--binary', type=Path, help='use the real app, picker and clipboard instead of the component fixture')
    ap.add_argument('--skin', choices=['dark', 'latte'], default='dark')
    ap.add_argument('--font', choices=['system', 'openrunde'], default='system')
    ap.add_argument('--out', type=Path, required=True)
    live_modes = ap.add_mutually_exclusive_group()
    live_modes.add_argument('--live-mute', action='store_true', help='exercise real settings persistence through the picker card; requires --binary')
    live_modes.add_argument('--live-banner', action='store_true', help='monitor real private D-Bus notifications with the island open; requires --binary')
    live_modes.add_argument('--live-approval', action='store_true', help='exercise arming and denial with a scratch PTY; requires --binary and Python websockets')
    ap.add_argument('--keep-mute-pointer', action='store_true', help='require Undo without moving the pointer away from Mute')
    args = ap.parse_args()
    if (args.live_mute or args.live_banner or args.live_approval) and not args.binary:
        ap.error('live probes require --binary')
    if args.keep_mute_pointer and not args.live_mute:
        ap.error('--keep-mute-pointer requires --live-mute')
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='p14n-probe-', dir=os.environ['MONOLITH_SCRATCH']) as r:
        probe(args, out, Path(r))


if __name__ == '__main__':
    main()
