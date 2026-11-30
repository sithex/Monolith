#!/usr/bin/env python3
"""P13-H open/close presentation benchmark: Tauri vs QML in ONE shared private KWin.

One shared private session = private D-Bus + private PipeWire + headless `kwin_wayland --virtual`
(1280x800, unprivileged copy preloaded with output-clock.so) + pure-green fullscreen backdrop +
persistent `bench-rec` (ONE persistent org_kde_kwin_fake_input seat). App sessions (Tauri, QML)
run SERIALLY inside that shared compositor with isolated per-session HOME/XDG/appdata dirs.

Primary & authoritative clock: `output.tsv` from `output-clock.cpp` (VirtualEglLayer::texture()
pixel metrics at endFrame paired to the SAME OutputFrame::presented vblank timestamp).
No PipeWire PTS/recv clocks are used for milestones.

Never touches the user's runtime dir, D-Bus, Wayland/X display, config, or audio devices.
"""
import argparse
import hashlib
import json
import os
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

import numpy as np

from output_metrics import measure as measure_output

HERE = Path(__file__).resolve().parent
QML_DIR = HERE.parents[1]
WT = QML_DIR.parent
SCRATCH = Path(os.environ.get('MONOLITH_SCRATCH', str(Path.home() / '.hermes/cache/scratch/p13h')))
BIN_DIR = SCRATCH / 'bin'
REC_BIN = BIN_DIR / 'bench-rec'
OUTPUT_SO = BIN_DIR / 'output-clock.so'

W, H = 1280, 800
KEY_ESC = 1
PARK = (1200, 790)
PILL_XY = (640, 20)  # inside standalone 150x42 closed pill (y=8..50), high enough that cursor stays above y=50

GREEN_QML = '''import QtQuick
import QtQuick.Window
Window { width: 1280; height: 800; visible: true; visibility: Window.FullScreen; color: "#00ff00"; title: "p13h-backdrop"
    Rectangle { width: 16; height: 16; color: "red" }
}
'''


def now_ns():
    return time.clock_gettime_ns(time.CLOCK_MONOTONIC)


def wait_for(label, fn, timeout=30.0, step=0.05):
    end = time.monotonic() + timeout
    last = None
    while time.monotonic() < end:
        try:
            last = fn()
            if last:
                return last
        except (OSError, ValueError, KeyError) as e:
            last = repr(e)
        time.sleep(step)
    raise RuntimeError(f'{label}: timed out (last={last!r})')


def check_portal_mount():
    out = subprocess.check_output(['findmnt', '-n', '/run/user/1000/doc'], text=True).strip()
    if 'portal' not in out:
        raise RuntimeError(f'/run/user/1000/doc portal mount unexpected: {out!r}')
    return out


def sha(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()[:16]


def build_recorder():
    BIN_DIR.mkdir(parents=True, exist_ok=True)
    version = subprocess.check_output(['pkg-config', '--modversion', 'Qt6Gui'], text=True).strip()
    kwin = subprocess.check_output(
        ['kwin_wayland', '--version'], text=True,
        env={'PATH': '/usr/bin:/bin', 'QT_QPA_PLATFORM': 'offscreen'},
    ).strip()
    if not version.startswith('6.') or '6.8.3' not in kwin:
        raise RuntimeError(f'output probe requires validated KWin 6.8.3 ABI, got {kwin}')
    cpp_src = HERE / 'output-clock.cpp'
    if not OUTPUT_SO.exists() or OUTPUT_SO.stat().st_mtime < cpp_src.stat().st_mtime:
        flags = subprocess.check_output(['pkg-config', '--cflags', '--libs', 'Qt6Gui'], text=True).split()
        subprocess.run(['c++', '-shared', '-fPIC', '-O2', '-Wall', '-Wextra', str(cpp_src),
                        *flags, '-ldl', '-o', str(OUTPUT_SO)], check=True)
    rec_src = HERE / 'bench-rec.c'
    if not REC_BIN.exists() or REC_BIN.stat().st_mtime < rec_src.stat().st_mtime:
        proto = Path('/usr/share/plasma-wayland-protocols')
        for xml, stem in ((proto / 'fake-input.xml', 'fake-input'),
                          (proto / 'zkde-screencast-unstable-v1.xml', 'screencast')):
            subprocess.run(['wayland-scanner', 'client-header', xml, BIN_DIR / f'{stem}-client.h'], check=True)
            subprocess.run(['wayland-scanner', 'private-code', xml, BIN_DIR / f'{stem}.c'], check=True)
        pw = subprocess.run(['pkg-config', '--cflags', '--libs', 'libpipewire-0.3', 'wayland-client'],
                            check=True, capture_output=True, text=True).stdout.split()
        subprocess.run(['cc', '-O2', '-Wall', '-Wextra', '-I', str(BIN_DIR), str(rec_src),
                        str(BIN_DIR / 'fake-input.c'), str(BIN_DIR / 'screencast.c'),
                        *pw, '-lpthread', '-o', str(REC_BIN)], check=True)


def settings_fixture(speed):
    return {
        'animationSpeed': speed, 'hoverDelay': 180, 'clickSounds': False, 'terminalCursorBlink': False,
        'displayBackend': 'wayland', 'hourFormat': 'h12', 'showDate': True, 'swipeNavigation': False,
        'notificationSound': False, 'weatherEnabled': False, 'lyricsEnabled': False, 'companionEnabled': False,
        'hardwareMonitor': False, 'translucent': True, 'reduceMotion': False,
    }


def layout_fixture():
    return {
        'version': 1,
        'preset': {'custom': {'width': 760, 'maxHeight': 640}},
        'unchangedSizing': False,
        'buttonDiameter': 40,
        'gap': 10,
        'buttons': [
            dict(id=i, side=s, slot=n, action=a, label=None)
            for i, s, n, a in (
                ('apps', 'left', 0, 'appGrid'),
                ('timer', 'left', 1, 'timer'),
                ('settings', 'right', 0, 'settings'),
                ('volume', 'right', 1, 'volume'),
            )
        ],
    }


class SharedCompositor:
    """ONE shared private D-Bus + PipeWire + instrumented KWin + green backdrop + persistent seat."""

    def __init__(self, out_dir, tag='shared', dump_dir=None, *, prefix='p13h', outputs=1):
        if not tag.isalnum() or not prefix.isalnum() or outputs not in (1, 2):
            raise ValueError(f'non-alphanumeric tag: {tag!r}')
        SCRATCH.mkdir(parents=True, exist_ok=True)
        self.out = Path(out_dir).resolve()
        self.out.mkdir(parents=True, exist_ok=True)
        self.prefix = prefix
        self.outputs = outputs
        self.root = Path(tempfile.mkdtemp(prefix=f'{prefix}-', dir=SCRATCH))
        self.sock = f'{prefix}-wl-{os.getpid()}-{tag}'[:40]
        self.output_tsv = self.out / 'output.tsv'
        if self.output_tsv.exists():
            self.output_tsv.unlink()
        self.dump_dir = Path(dump_dir).resolve() if dump_dir else None
        if self.dump_dir:
            self.dump_dir.mkdir(parents=True, exist_ok=True)
        self.procs = []
        self.acks = {}
        self.lock = threading.Condition()
        self.rec_ack = 0

    def _assert_private_env(self, env):
        root_s = str(self.root)
        for key in ('HOME', 'XDG_RUNTIME_DIR', 'XDG_CONFIG_HOME', 'XDG_DATA_HOME',
                    'XDG_CACHE_HOME', 'XDG_STATE_HOME', 'TMPDIR',
                    'DBUS_SESSION_BUS_ADDRESS', 'DBUS_SYSTEM_BUS_ADDRESS',
                    'PULSE_SERVER', 'PIPEWIRE_RUNTIME_DIR', 'PIPEWIRE_REMOTE'):
            val = env.get(key, '')
            if root_s not in val:
                raise RuntimeError(f'non-private env {key}={val!r}')
        if env.get('ALSA_CONFIG_PATH') != '/dev/null':
            raise RuntimeError(f'non-private ALSA_CONFIG_PATH={env.get("ALSA_CONFIG_PATH")!r}')
        wl = env.get('WAYLAND_DISPLAY', '')
        if wl != self.sock or '/' in wl:
            raise RuntimeError(f'non-private WAYLAND_DISPLAY={wl!r}')

    def spawn(self, name, argv, env, stdin=None, stdout=None, cwd=None):
        log_path = self.out / f'{name}.log'
        log = open(log_path, 'w')
        p = subprocess.Popen(
            argv, env=env, stdin=stdin, stdout=stdout or log, stderr=log,
            start_new_session=True, cwd=str(cwd or self.root),
        )
        self.procs.append((name, p))
        return p

    def start(self):
        r = self.root
        for d in ('rt', 'home', 'config', 'data', 'state', 'cache'):
            (r / d).mkdir(parents=True)
            os.chmod(r / d, 0o700)
        self.rt_dir = r / 'rt'
        self.base_env = {
            'PATH': '/usr/bin:/bin',
            'HOME': str(r / 'home'),
            'LANG': 'C.UTF-8',
            'XDG_CONFIG_HOME': str(r / 'config'),
            'XDG_DATA_HOME': str(r / 'data'),
            'XDG_CACHE_HOME': str(r / 'cache'),
            'XDG_STATE_HOME': str(r / 'state'),
            'XDG_RUNTIME_DIR': str(self.rt_dir),
            'PIPEWIRE_RUNTIME_DIR': str(self.rt_dir),
            'TMPDIR': str(r),
            'PULSE_SERVER': f'unix:{r}/no-pulse',
            'PIPEWIRE_REMOTE': f'{r}/no-pipewire',
            'ALSA_CONFIG_PATH': '/dev/null',
            'GSETTINGS_BACKEND': 'memory',
            'NO_AT_BRIDGE': '1',
            'GTK_A11Y': 'none',
            'QT_FORCE_STDERR_LOGGING': '1',
            'DBUS_SESSION_BUS_ADDRESS': f'unix:path={r}/bus',
            'DBUS_SYSTEM_BUS_ADDRESS': f'unix:path={r}/no-system-bus',
        }
        bus_conf = r / 'bus.conf'
        bus_conf.write_text(
            '<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" '
            '"http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd"><busconfig><type>session</type>'
            f'<listen>unix:path={r}/bus</listen><auth>EXTERNAL</auth><policy context="default">'
            '<allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>'
        )
        self.spawn('dbus', ['dbus-daemon', '--nofork', '--nosyslog', f'--config-file={bus_conf}'], self.base_env)
        wait_for('bus', lambda: (r / 'bus').exists())

        kwin = r / 'kwin_wayland'
        shutil.copyfile('/usr/bin/kwin_wayland', kwin)
        kwin.chmod(0o700)
        kwin_env = {**self.base_env, 'QT_QPA_PLATFORM': 'offscreen'}
        # The presentation probe owns one pending frame and is single-output only.
        if self.outputs == 1:
            kwin_env.update(LD_PRELOAD=str(OUTPUT_SO), P13C_OUTPUT_LOG=str(self.output_tsv))
            if self.dump_dir:
                kwin_env['P13H_DUMP_DIR'] = str(self.dump_dir)
        self.spawn('kwin', [
            str(kwin), '--virtual', '--socket', self.sock, '--width', str(W), '--height', str(H),
            '--no-lockscreen', '--no-global-shortcuts', '--no-kactivities', '--output-count', str(self.outputs),
        ], kwin_env)
        wait_for('kwin socket', lambda: (self.rt_dir / self.sock).exists())

        self.wl_env = {**self.base_env, 'WAYLAND_DISPLAY': self.sock}
        self._assert_private_env(self.wl_env)

        (r / 'backdrop.qml').write_text(GREEN_QML)
        self.spawn('backdrop', ['/usr/lib/qt6/bin/qml', str(r / 'backdrop.qml')],
                   {**self.wl_env, 'QT_QPA_PLATFORM': 'wayland'})
        self._start_recorder()
        if self.outputs == 1:
            wait_for('output.tsv + backdrop witness', lambda: self.output_tsv.exists() and self.output_tsv.stat().st_size > 0, 10)
            self.seat(f'move {PARK[0]} {PARK[1]}')
            self.wait_quiet(600, 10)

    def _start_recorder(self):
        self.rec = self.spawn(
            'recorder',
            [str(REC_BIN), '--seat-only'],
            self.wl_env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
        )
        self.ready = threading.Event()
        threading.Thread(target=self._read_rec, daemon=True).start()
        if not self.ready.wait(20):
            raise RuntimeError(f'seat helper not ready; see {self.out}/recorder.log')

    def _read_rec(self):
        for raw in self.rec.stdout:
            text = raw.decode(errors='replace')
            line = text.split()
            if not line:
                continue
            if line[0] == 'READY':
                self.ready.set()
            elif line[0] == 'ACK':
                with self.lock:
                    self.acks[int(line[1])] = int(line[2])
                    self.lock.notify_all()
            elif line[0] == 'ERR':
                print('recorder ERR:', ' '.join(line), file=sys.stderr)

    def seat(self, cmd):
        """Send one persistent fake-input command; return CLOCK_MONOTONIC ns after flush+roundtrip."""
        self.rec_ack += 1
        n = self.rec_ack
        self.rec.stdin.write((cmd + '\n').encode())
        self.rec.stdin.flush()
        with self.lock:
            ok = self.lock.wait_for(lambda: n in self.acks, 5.0)
        if not ok:
            raise RuntimeError(f'seat command {cmd!r} timed out waiting for ACK {n}')
        return self.acks[n]

    def last_output_row(self):
        if not self.output_tsv.exists():
            return None
        lines = self.output_tsv.read_text().strip().splitlines()
        if not lines:
            return None
        return [int(x) for x in lines[-1].split()]

    def last_changed_output_ns(self, min_changed_px=128):
        if not self.output_tsv.exists():
            return 0
        lines = self.output_tsv.read_text().strip().splitlines()
        if not lines:
            return 0
        prev_geom = None
        last_t = int(lines[0].split()[0])
        for raw in lines:
            cols = [int(x) for x in raw.split()]
            geom = tuple(cols[2:5])
            changed_px = cols[7] if len(cols) >= 8 else -1
            if prev_geom is None or geom != prev_geom or changed_px < 0 or changed_px >= min_changed_px:
                last_t = cols[0]
            prev_geom = geom
        return last_t

    def wait_quiet(self, quiet_ms, timeout, required=True, after_ns=0):
        """Block until a real pixel-changing frame >= after_ns arrives and then none arrive for quiet_ms."""
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            last = self.last_changed_output_ns()
            if last and last >= after_ns and (now_ns() - last) / 1e6 >= quiet_ms:
                return True
            time.sleep(0.02)
        if required:
            raise RuntimeError(f'wait_quiet({quiet_ms}ms, after_ns={after_ns}) timed out after {timeout}s')
        return False

    def wait_new_output_after(self, t0_ns, timeout=6.0):
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            last = self.last_changed_output_ns()
            if last >= t0_ns:
                return last
            time.sleep(0.01)
        raise RuntimeError(f'no changed output frame arrived after {t0_ns} within {timeout}s')

    def stop(self):
        try:
            self.rec.stdin.write(b'quit\n')
            self.rec.stdin.flush()
        except OSError:
            pass
        for _name, p in reversed(self.procs):
            if p.poll() is None:
                try:
                    os.killpg(p.pid, signal.SIGTERM)
                except OSError:
                    pass
        for _name, p in reversed(self.procs):
            try:
                p.wait(5)
            except subprocess.TimeoutExpired:
                os.killpg(p.pid, signal.SIGKILL)
        shutil.rmtree(self.root, ignore_errors=True)


class AppSession:
    """One app instance running serially inside a SharedCompositor."""

    def __init__(self, comp: SharedCompositor, app, binary, speed, scheme, tag, test_mode=''):
        self.comp = comp
        self.app = app
        self.binary = Path(binary)
        self.speed = int(speed)
        self.scheme = scheme
        self.tag = tag
        self.test_mode = test_mode
        self.sdir = comp.root / f'sess-{tag}'
        self.sdir.mkdir(parents=True, exist_ok=True)
        self.proc = None
        self.log_handle = None

    def _seed_hermes_stub(self):
        home = self.sdir / 'home'
        agent = home / '.hermes' / 'hermes-agent'
        for name in ('pm', 'hermes_cli', '.hermes/bin'):
            (agent / name).mkdir(parents=True, exist_ok=True)
        (home / '.hermes' / 'skins').mkdir(exist_ok=True)
        (agent / '.hermes/bin/hermes').write_text('#!/bin/sh\nexec /usr/bin/python3\n')
        os.chmod(agent / '.hermes/bin/hermes', 0o755)
        (agent / 'pm/environments.py').write_text(
            'def selected_venv(root): return root\ndef site_packages(root): return root\n')
        (agent / 'hermes_cli/config.py').write_text('def load_config_readonly(): return {}\n')
        (agent / 'hermes_cli/skin_engine.py').write_text(
            "def init_skin_from_config(config): pass\nclass Skin:\n name='P13H'\n "
            "def get_color(self,key,fallback): return fallback\ndef get_active_skin(): return Skin()\n")
        return home

    def start(self, *, extra_env=None):
        s = self.sdir
        for d in ('home', 'config', 'data', 'state', 'cache', 'appdata', 'runtime'):
            (s / d).mkdir(parents=True, exist_ok=True)
            os.chmod(s / d, 0o700)
        home = self._seed_hermes_stub()
        settings = settings_fixture(self.speed)
        layout = layout_fixture()
        appdata = s / 'appdata'

        base = {
            **self.comp.wl_env,
            'HOME': str(home),
            'XDG_CONFIG_HOME': str(s / 'config'),
            'XDG_DATA_HOME': str(s / 'data'),
            'XDG_CACHE_HOME': str(s / 'cache'),
            'XDG_STATE_HOME': str(s / 'state'),
            'HERMES_HOME': str(home / '.hermes'),
            'HERMES_ISLAND_TEST': '1',
        }
        if self.app == 'tauri':
            (appdata / 'settings.json').write_text(json.dumps(settings))
            (appdata / 'layout.json').write_text(json.dumps(layout))
            (appdata / 'appearance.json').write_text(json.dumps(self.scheme))
            env = {
                **base,
                'GDK_BACKEND': 'wayland',
                'GTK_USE_PORTAL': '0',
                'GIO_USE_PORTAL': '0',
                'WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS': '1',
            }
            vb = WT / 'island-tauri/native/vblank-fix/libvblank_fix.so'
            if vb.exists():
                env['LD_PRELOAD'] = str(vb)
            argv = [str(self.binary), '--test-instance', '--fixture-pty', '--ui', 'island', '--overlay',
                    '--data-dir', str(appdata)]
            self.panel_sock = appdata / 'panel.sock'
            self.test_sock = appdata / 'test-control.sock'
        else:
            cfg = s / 'config' / 'monolith'
            cfg.mkdir(parents=True, exist_ok=True)
            for d in (cfg, appdata):
                (d / 'settings.json').write_text(json.dumps(settings))
                (d / 'appearance.json').write_text(json.dumps(self.scheme))
                (d / 'layout.json').write_text(json.dumps(layout))
            env = {
                **base,
                'QT_QPA_PLATFORM': 'wayland',
                'MONOLITH_DATA_DIR': str(appdata),
                'MONOLITH_CONFIG_DIR': str(appdata),
                'MONOLITH_RUNTIME_DIR': str(s / 'runtime'),
                'MONOLITH_REPO_ROOT': str(WT),
                'QML2_IMPORT_PATH': '/usr/lib/qt6/qml',
            }
            if self.test_mode:
                env['MONOLITH_TEST_MODE'] = self.test_mode
            argv = [str(self.binary), '--test-instance', '--data-dir', str(appdata), '--fixture-pty', '--ui', 'island']
            self.panel_sock = (s / 'runtime') / 'panel.sock'
            self.test_sock = appdata / 'test-control.sock'

        env.update(extra_env or {})
        self.comp._assert_private_env(env)
        self.log_path = self.comp.out / f'app-{self.tag}.log'
        self.log_handle = open(self.log_path, 'w')
        self.proc = subprocess.Popen(
            argv, env=env, stdin=subprocess.DEVNULL, stdout=self.log_handle,
            stderr=subprocess.STDOUT, start_new_session=True, cwd=str(s),
        )
        wait_for(f'{self.tag} panel.sock',
                 lambda: self.panel_sock.exists() or self.proc.poll() is not None, 60)
        if self.proc.poll() is not None:
            raise RuntimeError(f'{self.app} exited early; see {self.log_path}')
        wait_for(f'{self.tag} idle island',
                 lambda: (row := self.comp.last_output_row()) and row[2] > 0, 60)
        self.comp.wait_quiet(1200, 30, required=True)
        self.readback = self.verify_speed_and_hooks()

    def panel(self, command):
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as c:
            c.settimeout(2)
            c.connect(str(self.panel_sock))
            t = now_ns()
            c.sendall((command + '\n').encode())
            data = b''
            while b'\n' not in data:
                part = c.recv(65536)
                if not part:
                    break
                data += part
        return t, data.split(b'\n', 1)[0].decode(errors='replace')

    def status(self):
        return json.loads(self.panel('status')[1])

    def test_ctl(self, payload):
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as c:
            c.settimeout(5)
            c.connect(str(self.test_sock))
            c.sendall((json.dumps(payload) + '\n').encode())
            data = b''
            while b'\n' not in data:
                part = c.recv(65536)
                if not part:
                    break
                data += part
        return json.loads(data.decode())

    def verify_speed_and_hooks(self):
        """Read back actual view + animationSpeed through existing test-mode readback hooks."""
        st = self.status()
        if st.get('mode') != 'idle':
            raise RuntimeError(f'expected idle on startup, got {st}')
        ping = self.test_ctl({'op': 'ping'})
        if not ping.get('ok'):
            raise RuntimeError(f'test-control ping failed: {ping}')
        if self.app == 'tauri':
            js = (
                "(async () => {"
                " const s = await window.__TAURI_INTERNALS__.invoke('settings_get');"
                " const el = document.querySelector('.island');"
                " const ms = getComputedStyle(document.documentElement).getPropertyValue('--motion-speed').trim();"
                " return { animationSpeed: s.animationSpeed, motionSpeedCss: ms,"
                "   domMode: el?.dataset.state, domView: el?.dataset.view };"
                "})()"
            )
            res = self.test_ctl({'op': 'eval', 'js': js})
            if not res.get('ok'):
                raise RuntimeError(f'Tauri speed readback eval failed: {res}')
            val = res['value']
            actual_speed = int(round(float(val['animationSpeed'])))
            if actual_speed != self.speed:
                raise RuntimeError(f'Tauri animationSpeed mismatch: want {self.speed}, got {val}')
            if abs(float(val['motionSpeedCss']) - self.speed / 100.0) > 1e-3:
                raise RuntimeError(f'Tauri --motion-speed mismatch: {val}')
            return {'method': 'test-control.sock eval (settings_get + --motion-speed)', 'value': val}

        # QML: check test-control.sock eval status honestly; verify hoverDelay in live status + speed via p11s-probe.
        if st.get('hoverDelay') != 180:
            raise RuntimeError(f'QML hoverDelay mismatch: expected 180, got {st.get("hoverDelay")}')
        ev = self.test_ctl({'op': 'eval', 'js': '1'})
        return {
            'method': 'panel.sock status (mode/view/hoverDelay) + preflight p11s-probe Theme.animation_speed',
            'test_control_eval': ev,
            'status_mode': st.get('mode'),
            'status_view': st.get('view'),
            'hoverDelay': st.get('hoverDelay'),
        }

    def read_tauri_dom(self):
        if self.app != 'tauri':
            return None
        res = self.test_ctl({
            'op': 'eval',
            'js': "(() => { const el = document.querySelector('.island'); "
                  "return { mode: el?.dataset.state, view: el?.dataset.view }; })()",
        })
        if not res.get('ok'):
            raise RuntimeError(f'Tauri DOM readback failed: {res}')
        return res['value']

    def after_action(self, fn, quiet_ms=650, first_timeout=6.0, quiet_timeout=10.0):
        t_mark = now_ns()
        res = fn()
        self.comp.wait_new_output_after(t_mark, first_timeout)
        self.comp.wait_quiet(quiet_ms, quiet_timeout, required=True, after_ns=t_mark)
        return res

    def stop(self):
        try:
            self.comp.seat(f'move {PARK[0]} {PARK[1]}')
        except Exception:
            pass
        if self.proc and self.proc.poll() is None:
            try:
                os.killpg(self.proc.pid, signal.SIGTERM)
                self.proc.wait(5)
            except (OSError, subprocess.TimeoutExpired):
                try:
                    os.killpg(self.proc.pid, signal.SIGKILL)
                    self.proc.wait(3)
                except OSError:
                    pass
        if self.log_handle:
            self.log_handle.close()
        wait_for(
            f'clean output after {self.tag} exit',
            lambda: (r := self.comp.last_output_row()) and r[2] == 0 and r[3] == 0,
            6.0,
            step=0.05,
        )
        self.comp.wait_quiet(600, 10, required=True)
        row = self.comp.last_output_row()
        if row and (row[2] != 0 or row[3] != 0):
            raise RuntimeError(f'output not clean after {self.tag} exit: {row}')


def verify_qml_speed_preflight(comp: SharedCompositor, qml_bin, speed, scheme, tag):
    """Run a brief p11s-probe session in the shared KWin to read back Theme.animation_speed."""
    probe = AppSession(comp, 'qml', qml_bin, speed, scheme, f'probe{tag}', test_mode='p11s-probe')
    try:
        probe.start()
        log_text = wait_for(
            'P11S_READY',
            lambda: [l for l in probe.log_path.read_text().splitlines() if 'P11S_READY' in l],
            15,
        )[-1]
        payload = json.loads(log_text.split('P11S_READY', 1)[1].strip())
        actual_speed = int(round(float(payload['speed'])))
        if actual_speed != speed:
            raise RuntimeError(f'QML Theme.animation_speed mismatch: want {speed}, got {payload}')
        return payload
    finally:
        probe.stop()


def verify_view_and_mode(sess: AppSession, want_mode, want_view):
    st = sess.status()
    if st.get('mode') != want_mode or st.get('view') != want_view:
        raise RuntimeError(
            f'readback mismatch for {sess.app}: want ({want_mode}, {want_view}), '
            f'got ({st.get("mode")}, {st.get("view")})'
        )
    dom = sess.read_tauri_dom()
    if dom is not None:
        want_dom_mode = {'idle': 'still', 'preview': 'hover', 'pinned': 'large'}[want_mode]
        if dom.get('mode') != want_dom_mode or dom.get('view') != want_view:
            raise RuntimeError(f'Tauri DOM mismatch: want ({want_dom_mode}, {want_view}), got {dom}')
    return {'mode': st['mode'], 'view': st['view'], 'dom': dom}


def ensure_closed(sess: AppSession):
    sess.comp.seat(f'move {PARK[0]} {PARK[1]}')
    for _ in range(3):
        if sess.status().get('mode') == 'idle':
            return
        sess.after_action(lambda: sess.panel('pin 7'), 700, 6, 12)
        sess.comp.seat(f'move {PARK[0]} {PARK[1]}')
        sess.comp.wait_quiet(500, 10, required=True)
    if sess.status().get('mode') != 'idle':
        raise RuntimeError(f'could not return {sess.app} to idle: {sess.status()}')


def switch_to_settings(sess: AppSession):
    """Ensure state.view == 'settings', island is idle/closed, and lazy linger caches have unloaded."""
    ensure_closed(sess)
    # Open via pill click (opens terminal), then click Settings right-slot-0 side button.
    sess.comp.seat(f'move {PILL_XY[0]} {PILL_XY[1]}')
    sess.after_action(lambda: (sess.comp.seat('press'), sess.comp.seat('release')), 750, 6, 12)
    verify_view_and_mode(sess, 'pinned', 'terminal')
    # Open width is 760 centered on 1280 -> left=260, right=1020; right slot 0 center = (1020+10+20, 8+20)
    sx, sy = 260 + 760 + 10 + 20, 8 + 20
    sess.comp.seat(f'move {sx} {sy}')
    sess.after_action(lambda: (sess.comp.seat('press'), sess.comp.seat('release')), 800, 6, 12)
    verify_view_and_mode(sess, 'pinned', 'settings')
    sess.comp.seat(f'move {PARK[0]} {PARK[1]}')
    sess.comp.wait_quiet(500, 10, required=True)
    sess.after_action(lambda: sess.panel('pin 7'), 750, 6, 12)
    verify_view_and_mode(sess, 'idle', 'settings')
    # Wait > 4.2s so QML ViewSlot (4000ms) and ViewPager (4200ms) linger timers unload SettingsView,
    # keeping settings cold-first genuinely cold.
    sess.comp.wait_quiet(4600, 15, required=True)


def run_open_trial(sess: AppSession, kind, expected_view):
    ensure_closed(sess)
    sess.comp.wait_quiet(500, 10, required=True)
    pre_rb = verify_view_and_mode(sess, 'idle', expected_view)
    pre_row = sess.comp.last_output_row()
    if not pre_row or pre_row[2] != 150 or pre_row[3] != 42:
        raise RuntimeError(f'pre-open pill size unexpected: {pre_row}')

    if kind == 'press':
        # Move onto pill center and click immediately (before hoverDelay=180ms triggers preview).
        sess.comp.seat(f'move {PILL_XY[0]} {PILL_XY[1]}')
        press_ns = sess.comp.seat('press')
        t0 = sess.comp.seat('release')
        sess.comp.seat(f'move {PARK[0]} {PARK[1]}')
        want_mode, min_h, min_c = 'pinned', 300, 512
    elif kind == 'hover':
        t0 = sess.comp.seat(f'move {PILL_XY[0]} {PILL_XY[1]}')
        press_ns = None
        want_mode, min_h, min_c = 'preview', 40, 100
    elif kind == 'pin_socket':
        t0, _ = sess.panel('pin 7')
        press_ns = None
        want_mode, min_h, min_c = 'pinned', 300, 512
    else:
        raise ValueError(kind)

    # Wait for transition to settle cleanly (including 180ms hoverDelay + spring + reveal)
    sess.comp.wait_new_output_after(t0, 6.0)
    sess.comp.wait_quiet(750, 12.0, required=True, after_ns=t0)
    end_ns = now_ns()

    post_rb = verify_view_and_mode(sess, want_mode, expected_view)
    m = measure_output(sess.comp.output_tsv, t0, end_ns, opening=True,
                       min_extent_w=64, min_extent_h=min_h, min_content_extent=min_c)
    m.update(direction='open', kind=kind, view=expected_view, t0=t0,
             press_ns=press_ns, pre=pre_rb, post=post_rb)
    return m


def run_close_trial(sess: AppSession, kind, expected_view, already_open=False):
    if not already_open:
        if kind == 'leave':
            run_open_trial(sess, 'hover', expected_view)
        elif expected_view == 'terminal':
            run_open_trial(sess, 'press', 'terminal')
        else:
            # Open settings via pin_socket (unmeasured setup) so we can measure real close.
            ensure_closed(sess)
            sess.after_action(lambda: sess.panel('pin 7'), 750, 6, 12)
    want_open_mode = 'preview' if kind == 'leave' else 'pinned'
    pre_rb = verify_view_and_mode(sess, want_open_mode, expected_view)
    pre_row = sess.comp.last_output_row()
    if not pre_row or pre_row[2] < 300:
        raise RuntimeError(f'island not open before {kind} close: {pre_row}')

    press_ns = None
    if kind == 'minus':
        # Open width=760 centered on 1280 -> left=260, right=1020, top=8; minus button center at (1020-31, 8+22).
        mx, my = 260 + pre_row[2] - 31, 30
        t_mv = sess.comp.seat(f'move {mx} {my}')
        sess.comp.wait_quiet(250, 5, required=True, after_ns=t_mv)
        press_ns = sess.comp.seat('press')
        t0 = sess.comp.seat('release')
        sess.comp.seat(f'move {PARK[0]} {PARK[1]}')
        min_h, min_c = 300, 512
    elif kind == 'esc':
        sess.comp.seat(f'move {PARK[0]} {PARK[1]}')
        sess.comp.wait_quiet(250, 5, required=True)
        t0 = sess.comp.seat(f'key {KEY_ESC}')
        min_h, min_c = 300, 512
    elif kind == 'leave':
        t0 = sess.comp.seat(f'move {PARK[0]} {PARK[1]}')
        min_h, min_c = 40, 100
    else:
        raise ValueError(kind)

    sess.comp.wait_new_output_after(t0, 6.0)
    sess.comp.wait_quiet(750, 12.0, required=True, after_ns=t0)
    end_ns = now_ns()

    post_rb = verify_view_and_mode(sess, 'idle', expected_view)
    m = measure_output(sess.comp.output_tsv, t0, end_ns, opening=False,
                       min_extent_w=64, min_extent_h=min_h, min_content_extent=min_c)
    m.update(direction='close', kind=kind, view=expected_view, t0=t0,
             press_ns=press_ns, pre=pre_rb, post=post_rb)
    return m


def probe_unsupported_paths(sess: AppSession):
    """Empirically verify unsupported real-input paths (never synthesize them)."""
    notes = {}
    # 1. Terminal Escape (PTY owns Escape)
    ensure_closed(sess)
    sess.after_action(lambda: (sess.comp.seat(f'move {PILL_XY[0]} {PILL_XY[1]}'),
                               sess.comp.seat('press'), sess.comp.seat('release')), 750, 6, 12)
    sess.comp.seat(f'move {PARK[0]} {PARK[1]}')
    sess.comp.wait_quiet(400, 6, required=True)
    sess.comp.seat(f'key {KEY_ESC}')
    time.sleep(0.4)
    sess.comp.wait_quiet(400, 6, required=True)
    notes['terminal_esc_close'] = {
        'mode_after': sess.status().get('mode'),
        'supported': sess.status().get('mode') == 'idle',
    }
    # 2. Outside click-away while Pinned (large)
    sess.comp.seat(f'move 640 750')
    sess.comp.seat('press')
    sess.comp.seat('release')
    time.sleep(0.4)
    sess.comp.wait_quiet(400, 6, required=True)
    notes['pinned_away_close'] = {
        'mode_after': sess.status().get('mode'),
        'supported': sess.status().get('mode') == 'idle',
    }
    # 3. Clicking clock center when view=='settings' goes home (terminal), does not open Settings directly.
    switch_to_settings(sess)
    sess.comp.seat(f'move {PILL_XY[0]} {PILL_XY[1]}')
    sess.after_action(lambda: (sess.comp.seat('press'), sess.comp.seat('release')), 750, 6, 12)
    sess.comp.seat(f'move {PARK[0]} {PARK[1]}')
    st_after = sess.status()
    notes['settings_pill_center_press_stays_settings'] = {
        'mode_after': st_after.get('mode'),
        'view_after': st_after.get('view'),
        'supported': st_after.get('mode') == 'pinned' and st_after.get('view') == 'settings',
    }
    ensure_closed(sess)
    return notes


def pctl(vals, q):
    vals = sorted(v for v in vals if v is not None)
    if not vals:
        return None
    k = (len(vals) - 1) * q
    lo, hi = int(k), min(int(k) + 1, len(vals) - 1)
    return round(vals[lo] + (vals[hi] - vals[lo]) * (k - lo), 1)


def summarise_trials(trials):
    metrics = (
        'first_ms', 'first_geom_ms', 'w90_ms', 'h90_ms', 'size90_ms',
        'w_curve_ms', 'h_curve_ms', 'geom_curve_ms', 'size90_minus_first_ms',
        'content95_first_ms', 'content95_ms',
    )
    out = {'n': len(trials)}
    for m in metrics:
        vals = [t[m] for t in trials]
        out[m] = {'median': pctl(vals, 0.5), 'p90': pctl(vals, 0.9)}
    out['missed_refresh_slots'] = sum(t['missed_refresh_slots'] for t in trials)
    out['morph_missed_slots'] = sum(t['morph_missed_slots'] for t in trials)
    out['lead_quiet_slots'] = sum(t['lead_quiet_slots'] for t in trials)
    out['tail_quiet_slots'] = sum(t['tail_quiet_slots'] for t in trials)
    out['probe_cost_p90_ms'] = pctl([t['probe_cost_p90_ms'] for t in trials], 0.9)
    remap_vals = [t['remap_flash_ms'] for t in trials if t.get('remap_flash_ms') is not None]
    out['remap_flash_count'] = len(remap_vals)
    out['remap_flash_ms'] = {'median': pctl(remap_vals, 0.5), 'p90': pctl(remap_vals, 0.9)} if remap_vals else None
    out['sizes'] = trials[0]['sizes']
    hist_agg = {}
    for pname in ('lead', 'morph', 'tail', 'total'):
        agg = {'le_20ms': 0, '20_25ms': 0, '25_42ms': 0, '42_58ms': 0, 'gt_58ms': 0}
        for t in trials:
            for k, v in t['phases'][pname]['hist'].items():
                agg[k] += v
        hist_agg[pname] = agg
    out['phase_histograms'] = hist_agg
    return out


def run_app_matrix(comp: SharedCompositor, app, binary, speed, scheme, runs, check_unsupported=False):
    tag = f'{app}{speed}'
    qml_probe = None
    if app == 'qml':
        qml_probe = verify_qml_speed_preflight(comp, binary, speed, scheme, tag)

    sess = AppSession(comp, app, binary, speed, scheme, tag)
    cold = {}
    repeated = {}
    unsupported = {}
    try:
        sess.start()

        # 1. Terminal: COLD-FIRST open (press) + close (minus), then N repeated cycles.
        t_cold_open = run_open_trial(sess, 'press', 'terminal')
        t_cold_close = run_close_trial(sess, 'minus', 'terminal', already_open=True)
        cold['terminal/open/press'] = t_cold_open
        cold['terminal/close/minus'] = t_cold_close
        print(f'  [{tag} COLD terminal open/press] first={t_cold_open["first_ms"]:.1f} '
              f's90={t_cold_open["size90_ms"]:.1f} c95={t_cold_open["content95_ms"]:.1f}', file=sys.stderr, flush=True)
        print(f'  [{tag} COLD terminal close/minus] first={t_cold_close["first_ms"]:.1f} '
              f's90={t_cold_close["size90_ms"]:.1f} c95={t_cold_close["content95_ms"]:.1f}', file=sys.stderr, flush=True)

        term_opens, term_closes = [], []
        for i in range(runs):
            ro = run_open_trial(sess, 'press', 'terminal')
            rc = run_close_trial(sess, 'minus', 'terminal', already_open=True)
            ro['i'] = i
            rc['i'] = i
            term_opens.append(ro)
            term_closes.append(rc)
            print(f'  [{tag} terminal #{i}] open=({ro["first_ms"]:.1f}/{ro["size90_ms"]:.1f}/{ro["content95_ms"]:.1f}) '
                  f'close=({rc["first_ms"]:.1f}/{rc["size90_ms"]:.1f}/{rc["content95_ms"]:.1f})',
                  file=sys.stderr, flush=True)
        repeated['terminal/open/press'] = term_opens
        repeated['terminal/close/minus'] = term_closes

        # 2. Hover-open (real pointer move) + hover-leave (real pointer move off pill).
        h_cold_open = run_open_trial(sess, 'hover', 'terminal')
        h_cold_close = run_close_trial(sess, 'leave', 'terminal', already_open=True)
        cold['terminal/open/hover'] = h_cold_open
        cold['terminal/close/leave'] = h_cold_close
        h_opens, h_closes = [], []
        for i in range(runs):
            ro = run_open_trial(sess, 'hover', 'terminal')
            rc = run_close_trial(sess, 'leave', 'terminal', already_open=True)
            ro['i'] = i
            rc['i'] = i
            h_opens.append(ro)
            h_closes.append(rc)
        repeated['terminal/open/hover'] = h_opens
        repeated['terminal/close/leave'] = h_closes

        # 3. Settings: switch to settings, then cold + repeated open (pin_socket) & close (minus, esc).
        switch_to_settings(sess)
        s_cold_open = run_open_trial(sess, 'pin_socket', 'settings')
        s_cold_close = run_close_trial(sess, 'minus', 'settings', already_open=True)
        cold['settings/open/pin_socket'] = s_cold_open
        cold['settings/close/minus'] = s_cold_close

        s_opens, s_minus, s_esc = [], [], []
        for i in range(runs):
            ro = run_open_trial(sess, 'pin_socket', 'settings')
            rc = run_close_trial(sess, 'minus', 'settings', already_open=True)
            re = run_close_trial(sess, 'esc', 'settings', already_open=False)
            ro['i'] = i
            rc['i'] = i
            re['i'] = i
            s_opens.append(ro)
            s_minus.append(rc)
            s_esc.append(re)
            print(f'  [{tag} settings #{i}] pin_open=({ro["first_ms"]:.1f}/{ro["size90_ms"]:.1f}/{ro["content95_ms"]:.1f}) '
                  f'minus=({rc["first_ms"]:.1f}/{rc["size90_ms"]:.1f}/{rc["content95_ms"]:.1f}) '
                  f'esc=({re["first_ms"]:.1f}/{re["size90_ms"]:.1f}/{re["content95_ms"]:.1f})',
                  file=sys.stderr, flush=True)
        repeated['settings/open/pin_socket'] = s_opens
        repeated['settings/close/minus'] = s_minus
        repeated['settings/close/esc'] = s_esc

        if check_unsupported:
            unsupported = probe_unsupported_paths(sess)

        meta = {
            'app': app,
            'binary': str(binary),
            'binary_sha256': sha(binary),
            'speed': speed,
            'scheme': scheme,
            'readback': sess.readback,
            'qml_preflight_probe': qml_probe,
            'unsupported_probes': unsupported,
        }
        return meta, cold, repeated
    finally:
        sess.stop()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--tauri-bin', default=str(WT / 'island-tauri/src-tauri/target/release/hermes-island'))
    ap.add_argument('--qml-bin', default=str(WT / 'island-qml/target/release/monolith-qml-island'))
    ap.add_argument('--apps', default='tauri,qml')
    ap.add_argument('--speeds', default='125,100')
    ap.add_argument('--runs', type=int, default=10)
    ap.add_argument('--scheme', default='catppuccin-mocha')
    ap.add_argument('--out', required=True)
    ap.add_argument('--dump-dir', default='')
    ap.add_argument('--check-unsupported', action='store_true')
    a = ap.parse_args()

    portal_before = check_portal_mount()
    build_recorder()
    out = Path(a.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    apps = [x.strip() for x in a.apps.split(',') if x.strip()]
    speeds = [int(x.strip()) for x in a.speeds.split(',') if x.strip()]

    comp = SharedCompositor(out, tag='main', dump_dir=a.dump_dir or None)
    all_results = {'portal_before': portal_before, 'sessions': {}}
    try:
        comp.start()
        for speed in speeds:
            for app in apps:
                binary = a.tauri_bin if app == 'tauri' else a.qml_bin
                key = f'{app}_{speed}'
                print(f'=== Running {key} in shared private KWin ===', file=sys.stderr, flush=True)
                meta, cold, repeated = run_app_matrix(
                    comp, app, binary, speed, a.scheme, a.runs,
                    check_unsupported=a.check_unsupported and speed == speeds[0],
                )
                summary = {k: summarise_trials(v) for k, v in repeated.items()}
                all_results['sessions'][key] = {
                    'meta': meta,
                    'cold_first': cold,
                    'summary': summary,
                    'trials': repeated,
                }
                (out / f'results-{key}.json').write_text(json.dumps(all_results['sessions'][key], indent=1))
    finally:
        comp.stop()

    portal_after = check_portal_mount()
    all_results['portal_after'] = portal_after
    (out / 'results.json').write_text(json.dumps(all_results, indent=1))
    compact = {
        k: {'meta': v['meta'], 'summary': v['summary']}
        for k, v in all_results['sessions'].items()
    }
    print(json.dumps(compact, indent=1))


if __name__ == '__main__':
    main()
