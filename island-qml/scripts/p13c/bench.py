#!/usr/bin/env python3
"""P13-C CLOSE presentation benchmark: Tauri vs QML in a PRIVATE KWin, input event -> first changed frame.

Derived (copied, not imported) from scripts/p13s/latency.py, which stays read-only.  One private session =
private D-Bus + private PipeWire + headless `kwin_wayland --virtual` (1280x800) + a fullscreen pure-green
backdrop + the app under test + `bench-rec` (ONE persistent org_kde_kwin_fake_input seat and a zkde_screencast
recorder: every composited frame with the SPA header pts, the CLOCK_MONOTONIC receive time, a full-resolution
changed-pixel count vs the previous frame, the island width/height probes and a content-edge count).

Triggers (the real Tauri close contract, see input-close.py in this dir):
  pin      `pin 7` on panel.sock = what the notch plasmoid sends on a press (the tray/notch toggle)
  esc      Escape through the seat (not for the terminal view: the PTY owns Escape there)
  topline  pointer click on the topline background (IslandSurface.tsx topline onClick -> collapse)
  minus    pointer click on the topline minus button
  leave    `leave` on panel.sock after a hover-open preview (hover-close)
t0 = CLOCK_MONOTONIC right after the request left this process (pointer clicks: after the RELEASE, which is
when a click fires; the press time is recorded too).

Timestamps: the PRIMARY clock is `recv` (CLOCK_MONOTONIC when the recorder dequeued the PipeWire buffer; it is
an upper bound on the compositor's presentation time).  The SPA header `pts` is reported as a second clock ONLY
if the session-level validation (`pts_check` in results.json) passes; it is never assumed to be a vblank time.
"Presented" here means composited by KWin's virtual output and delivered to the screencast; a virtual output has
no real scanout, so there is no wp_presentation feedback to read.

Milestones per run (all relative to t0):
  first_diff   first frame whose full-resolution pixel diff vs the previous frame is >= NDIFF_MIN px
  first_thumb  first frame whose 8x8 thumbnail differs from the pre-trigger pose (P13-S definition)
  w90 / h90    first frame with >= 90 % of the width / height travel done;  s90 = both in the SAME frame
  gone         first frame from which every later frame has content edges <= GONE_FRAC of the open pose
  settle       first frame from which every later frame equals the final pose (thumb MAE <= 1, max <= 24)
plus inter-frame gaps first_diff..settle (dropped = gap > 1.5 vertical-blank intervals of 16.67 ms).

Never touches the user's runtime dir, D-Bus, Wayland/X display, config or audio devices.
"""
import argparse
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

HERE = Path(__file__).resolve().parent
QML_DIR = HERE.parents[1]
WT = QML_DIR.parent
SCRATCH = Path(os.environ.get('MONOLITH_SCRATCH', Path.home() / '.hermes/cache/scratch/p13c'))
REC_BIN = SCRATCH / 'bin' / 'bench-rec'
W, H = 1280, 800
KEY_ESC = 1
NDIFF_MIN = int(os.environ.get('P13C_NDIFF_MIN', '200'))
GONE_FRAC = float(os.environ.get('P13C_GONE_FRAC', '0.05'))
FRAME_MS = 1000.0 / 60.0
GREEN_QML = '''import QtQuick
import QtQuick.Window
Window { width: 1280; height: 800; visible: true; visibility: Window.FullScreen; color: "#00ff00"; title: "p13c-backdrop"
    Rectangle { width: 16; height: 16; color: "red" } // orientation witness in the native output texture
}
'''
# Frame tuple: (seq, pts, recv, w, wx, h, hy, content, hseq, hflags, ndiff)
SEQ, PTS, RECV, FW, FWX, FH, FHY, CONTENT, HSEQ, HFLAGS, NDIFF = range(11)
PARK = (1200, 790)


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
    raise SystemExit(f'{label}: timed out (last={last!r})')


def build_recorder():
    REC_BIN.parent.mkdir(parents=True, exist_ok=True)
    version = subprocess.check_output(['pkg-config', '--modversion', 'Qt6Gui'], text=True).strip()
    kwin = subprocess.check_output(['kwin_wayland', '--version'], text=True,
                                   env={'PATH': '/usr/bin:/bin', 'QT_QPA_PLATFORM': 'offscreen'}).strip()
    if not version.startswith('6.') or '6.8.3' not in kwin:
        raise RuntimeError(f'output probe requires validated KWin 6.8.3 ABI, got {kwin}')
    flags = subprocess.check_output(['pkg-config', '--cflags', '--libs', 'Qt6Gui'], text=True).split()
    subprocess.run(['c++', '-shared', '-fPIC', '-O2', '-Wall', '-Wextra', str(HERE / 'output-clock.cpp'),
                    *flags, '-ldl', '-o', str(REC_BIN.parent / 'output-clock.so')], check=True)
    src = HERE / 'bench-rec.c'
    if REC_BIN.exists() and REC_BIN.stat().st_mtime >= src.stat().st_mtime:
        return
    b = REC_BIN.parent
    b.mkdir(parents=True, exist_ok=True)
    proto = Path('/usr/share/plasma-wayland-protocols')
    for xml, stem in ((proto / 'fake-input.xml', 'fake-input'), (proto / 'zkde-screencast-unstable-v1.xml', 'screencast')):
        subprocess.run(['wayland-scanner', 'client-header', xml, b / f'{stem}-client.h'], check=True)
        subprocess.run(['wayland-scanner', 'private-code', xml, b / f'{stem}.c'], check=True)
    pw = subprocess.run(['pkg-config', '--cflags', '--libs', 'libpipewire-0.3', 'wayland-client'], check=True,
                        capture_output=True, text=True).stdout.split()
    subprocess.run(['cc', '-O2', '-Wall', '-Wextra', '-I', str(b), str(src), str(b / 'fake-input.c'),
                    str(b / 'screencast.c'), *pw, '-lpthread', '-o', str(REC_BIN)], check=True)


# --------------------------------------------------------------------------------------------- fixture
def settings_fixture(speed):
    return {
        'animationSpeed': speed, 'hoverDelay': 180, 'clickSounds': False, 'terminalCursorBlink': False,
        'displayBackend': 'wayland', 'hourFormat': 'h12', 'showDate': True, 'swipeNavigation': False,
        'notificationSound': False, 'weatherEnabled': False, 'lyricsEnabled': False, 'companionEnabled': False,
        'hardwareMonitor': False, 'translucent': True, 'reduceMotion': False,
    }


def layout_fixture():
    return {'version': 1, 'preset': {'custom': {'width': 760, 'maxHeight': 640}}, 'unchangedSizing': False,
            'buttonDiameter': 40, 'gap': 10,
            'buttons': [dict(id=i, side=s, slot=n, action=a, label=None) for i, s, n, a in (
                ('apps', 'left', 0, 'appGrid'), ('timer', 'left', 1, 'timer'),
                ('settings', 'right', 0, 'settings'), ('volume', 'right', 1, 'volume'))]}


class Session:
    """Private bus + PipeWire + KWin + backdrop + app + recorder."""

    def __init__(self, app, binary, out, speed, scheme, tag, full=False):
        self.app, self.binary, self.out, self.speed, self.scheme = app, Path(binary), Path(out), speed, scheme
        if not tag.isalnum():
            raise ValueError('use an alphanumeric session tag')
        self.root = Path(tempfile.mkdtemp(prefix='p13c-', dir=SCRATCH))
        self.sock = f'p13c-wl-{os.getpid()}-{tag}'[:40]
        self.procs = []
        self.frames = []
        self.thumbs = []
        self.acks = {}
        self.lock = threading.Condition()
        self.full = full
        self.pts_ok = False
        self.cycle = 0
        self.raw = []   # every FRAME line, verbatim (raw results)

    # ---- lifecycle
    def start(self):
        r = self.root
        for d in ('rt', 'home', 'config', 'data', 'state', 'cache', 'appdata'):
            (r / d).mkdir(parents=True)
        for d in ('rt', 'appdata', 'config', 'data'):
            os.chmod(r / d, 0o700)
        self.out.mkdir(parents=True, exist_ok=True)
        self.base_env = {
            'PATH': '/usr/bin:/bin', 'HOME': str(r / 'home'), 'LANG': 'C.UTF-8',
            'XDG_CONFIG_HOME': str(r / 'config'), 'XDG_DATA_HOME': str(r / 'data'), 'XDG_CACHE_HOME': str(r / 'cache'),
            'XDG_STATE_HOME': str(r / 'state'), 'XDG_RUNTIME_DIR': str(r / 'rt'), 'PIPEWIRE_RUNTIME_DIR': str(r / 'rt'),
            'TMPDIR': str(r), 'PULSE_SERVER': f'unix:{r}/no-pulse', 'GSETTINGS_BACKEND': 'memory', 'NO_AT_BRIDGE': '1',
            'GTK_A11Y': 'none', 'QT_FORCE_STDERR_LOGGING': '1',
        }
        bus_conf = r / 'bus.conf'
        bus_conf.write_text(
            '<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" '
            '"http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd"><busconfig><type>session</type>'
            f'<listen>unix:path={r}/bus</listen><auth>EXTERNAL</auth><policy context="default">'
            '<allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>')
        self.base_env['DBUS_SESSION_BUS_ADDRESS'] = f'unix:path={r}/bus'
        self.base_env['DBUS_SYSTEM_BUS_ADDRESS'] = f'unix:path={r}/no-system-bus'
        self.spawn('dbus', ['dbus-daemon', '--nofork', '--nosyslog', f'--config-file={bus_conf}'])
        wait_for('bus', lambda: (r / 'bus').exists())
        self.spawn('pipewire', ['pipewire', '-c', str(HERE / 'bench-pw.conf')], extra={'PIPEWIRE_DEBUG': '2'})
        wait_for('pipewire', lambda: (r / 'rt' / 'pipewire-0').exists())
        # The packaged executable has cap_sys_nice. Use an *unprivileged* private copy;
        # do not change the installed executable, inherit caps, or request RT scheduling.
        kwin = r / 'kwin_wayland'
        shutil.copyfile('/usr/bin/kwin_wayland', kwin)
        kwin.chmod(0o700)
        self.spawn('kwin', [str(kwin), '--virtual', '--socket', self.sock, '--width', str(W), '--height', str(H),
                            '--no-lockscreen', '--no-global-shortcuts', '--no-kactivities'],
                   extra={'QT_QPA_PLATFORM': 'offscreen', 'PIPEWIRE_DEBUG': '2',
                          'LD_PRELOAD': str(REC_BIN.parent / 'output-clock.so'),
                          'P13C_OUTPUT_LOG': str(self.out.resolve() / 'output.tsv')})
        wait_for('kwin socket', lambda: (r / 'rt' / self.sock).exists())
        self.wl_env = {**self.base_env, 'WAYLAND_DISPLAY': self.sock}
        (r / 'backdrop.qml').write_text(GREEN_QML)
        self.spawn('backdrop', ['/usr/lib/qt6/bin/qml', str(r / 'backdrop.qml')], extra={'QT_QPA_PLATFORM': 'wayland', **self.wl_env})
        self.start_recorder()
        wait_for('backdrop paint', lambda: self.frames and self.thumb_at(-1)[50, 80, 1] > 200)
        wait_for('primary output presentation + orientation witness', lambda: (self.out / 'output.tsv').exists(), 5)
        self.start_app()

    def spawn(self, name, argv, extra=None, stdin=None, stdout=None):
        env = {**self.base_env, **(extra or {})}
        log = open(self.out / f'{name}.log', 'w')
        p = subprocess.Popen(argv, env=env, stdin=stdin, stdout=stdout or log, stderr=log, start_new_session=True,
                             cwd=str(self.root))
        self.procs.append((name, p))
        return p

    def start_recorder(self):
        self.thumb_path = self.root / 'thumbs.raw'
        self.full_path = self.root / 'full.raw'
        extra = {**self.wl_env}
        if self.full:
            extra['P13C_FULL'] = str(self.full_path)
        # probes: width along y=20 through x=640; height down x=640; content box inside the open island.
        self.rec = self.spawn('recorder', [str(REC_BIN), str(self.thumb_path), str(W), str(H), '640', '20', '640',
                                           '290', '60', '990', '600'],
                              extra=extra, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self.rec_ack = 0
        self.ready = threading.Event()
        threading.Thread(target=self._read_rec, daemon=True).start()
        if not self.ready.wait(20):
            raise SystemExit(f'recorder not ready; see {self.out}/recorder.log')

    def _read_rec(self):
        tf = None
        for raw in self.rec.stdout:
            text = raw.decode(errors='replace')
            line = text.split()
            if not line:
                continue
            if line[0] == 'READY':
                self.ready.set()
            elif line[0] == 'FRAME':
                v = [int(x) for x in line[1:]]
                seq, pts, recv, tw, th, w, wx, h, hy, content, hseq, hflags, ndiff = v
                if tf is None:
                    tf = open(self.thumb_path, 'rb')
                data = tf.read(tw * th * 3)
                while len(data) < tw * th * 3:
                    time.sleep(0.001)
                    data += tf.read(tw * th * 3 - len(data))
                with self.lock:
                    self.frames.append((seq, pts, recv, w, wx, h, hy, content, hseq, hflags, ndiff))
                    self.thumbs.append(np.frombuffer(data, np.uint8).reshape(th, tw, 3))
                    self.raw.append(text.strip())
                    self.lock.notify_all()
            elif line[0] == 'ACK':
                with self.lock:
                    self.acks[int(line[1])] = int(line[2])
                    self.lock.notify_all()
            elif line[0] == 'ERR':
                print('recorder:', ' '.join(line), file=sys.stderr)

    def seat(self, cmd):
        """Send one seat command; return CLOCK_MONOTONIC after it was flushed to KWin."""
        self.rec_ack += 1
        n = self.rec_ack
        self.rec.stdin.write((cmd + '\n').encode())
        self.rec.stdin.flush()
        with self.lock:
            self.lock.wait_for(lambda: n in self.acks, 5)
        return self.acks[n]

    def thumb_at(self, i):
        with self.lock:
            return self.thumbs[i]

    # ---- app
    def start_app(self):
        r = self.root
        # Read-only palette adapter fixture (as island-shots.py / run-private.sh): never the user's Hermes.
        agent = r / 'home' / '.hermes' / 'hermes-agent'
        for name in ('pm', 'hermes_cli', '.hermes/bin'):
            (agent / name).mkdir(parents=True, exist_ok=True)
        (r / 'home' / '.hermes' / 'skins').mkdir(exist_ok=True)
        (agent / '.hermes/bin/hermes').write_text('#!/bin/sh\nexec /usr/bin/python3\n')
        os.chmod(agent / '.hermes/bin/hermes', 0o755)
        (agent / 'pm/environments.py').write_text('def selected_venv(root): return root\ndef site_packages(root): return root\n')
        (agent / 'hermes_cli/config.py').write_text('def load_config_readonly(): return {}\n')
        (agent / 'hermes_cli/skin_engine.py').write_text(
            "def init_skin_from_config(config): pass\nclass Skin:\n name='P13C'\n def get_color(self,key,fallback): return fallback\n"
            "def get_active_skin(): return Skin()\n")
        self.base_env['HERMES_HOME'] = str(r / 'home' / '.hermes')
        self.wl_env['HERMES_HOME'] = str(r / 'home' / '.hermes')
        settings = settings_fixture(self.speed)
        appdata = r / 'appdata'
        if self.app == 'tauri':
            (appdata / 'settings.json').write_text(json.dumps(settings))
            (appdata / 'layout.json').write_text(json.dumps(layout_fixture()))
            (appdata / 'appearance.json').write_text(json.dumps(self.scheme))
            env = {**self.wl_env, 'HERMES_ISLAND_TEST': '1', 'GDK_BACKEND': 'wayland', 'GTK_USE_PORTAL': '0',
                   'GIO_USE_PORTAL': '0', 'WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS': '1',
                   **json.loads(os.environ.get('P13C_TAURI_ENV', '{}'))}
            vb = WT / 'island-tauri/native/vblank-fix/libvblank_fix.so'
            if vb.exists():
                env['LD_PRELOAD'] = str(vb)
            argv = [str(self.binary), '--test-instance', '--fixture-pty', '--ui', 'island', '--overlay',
                    '--data-dir', str(appdata)]
        else:
            cfg = r / 'config' / 'monolith'
            cfg.mkdir(parents=True, exist_ok=True)
            for d in (cfg, appdata):
                (d / 'settings.json').write_text(json.dumps(settings))
                (d / 'appearance.json').write_text(json.dumps(self.scheme))
                (d / 'layout.json').write_text(json.dumps(layout_fixture()))
            env = {**self.wl_env, 'HERMES_ISLAND_TEST': '1', 'QT_QPA_PLATFORM': 'wayland',
                   'MONOLITH_DATA_DIR': str(appdata), 'MONOLITH_CONFIG_DIR': str(appdata),
                   'MONOLITH_RUNTIME_DIR': str(appdata), 'MONOLITH_REPO_ROOT': str(WT),
                   'QML2_IMPORT_PATH': '/usr/lib/qt6/qml', **json.loads(os.environ.get('P13C_QML_ENV', '{}'))}
            argv = [str(self.binary), '--test-instance', '--data-dir', str(appdata), '--fixture-pty', '--ui', 'island']
        self.panel_sock = appdata / 'panel.sock'
        self.app_proc = self.spawn('app', argv, extra=env)
        wait_for('panel.sock', lambda: self.panel_sock.exists() or self.app_proc.poll() is not None, 60)
        if self.app_proc.poll() is not None:
            raise SystemExit(f'{self.app} exited early; see {self.out}/app.log')
        wait_for('idle island', lambda: self.frames and self.frames[-1][FW] > 0, 60)
        self.wait_quiet(1500, 30)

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

    def mode(self):
        return self.status().get('mode')

    def wait_quiet(self, quiet_ms, timeout):
        """Block until no frame has arrived for quiet_ms (observable: the compositor stopped repainting)."""
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            with self.lock:
                last = self.frames[-1][RECV] if self.frames else 0
            if last and (now_ns() - last) / 1e6 >= quiet_ms:
                return True
            time.sleep(0.02)
        return False

    def after(self, fn, quiet_ms=600, first_timeout=6.0, quiet_timeout=10.0):
        """Run fn() (a trigger), wait for at least one NEW compositor frame, then for quiet. Returns fn()'s result."""
        with self.lock:
            n0 = len(self.frames)
        res = fn()
        end = time.monotonic() + first_timeout
        while time.monotonic() < end:
            with self.lock:
                if len(self.frames) > n0:
                    break
            time.sleep(0.01)
        self.wait_quiet(quiet_ms, quiet_timeout)
        return res

    def wait_mode(self, want, timeout=8):
        end = time.monotonic() + timeout
        m = None
        while time.monotonic() < end:
            m = self.mode()
            if m in want:
                return m
            time.sleep(0.05)
        return m

    def stop(self):
        try:
            self.rec.stdin.write(b'quit\n')
            self.rec.stdin.flush()
        except OSError:
            pass
        for name, p in reversed(self.procs):
            if p.poll() is None:
                try:
                    os.killpg(p.pid, signal.SIGTERM)
                except OSError:
                    pass
        for name, p in reversed(self.procs):
            try:
                p.wait(5)
            except subprocess.TimeoutExpired:
                os.killpg(p.pid, signal.SIGKILL)
        shutil.rmtree(self.root, ignore_errors=True)

    def pss_kib(self):
        tot = 0
        for pid in [self.app_proc.pid] + children(self.app_proc.pid):
            try:
                for line in open(f'/proc/{pid}/smaps_rollup'):
                    if line.startswith('Pss:'):
                        tot += int(line.split()[1])
            except OSError:
                pass
        return tot


def children(pid):
    out = []
    try:
        for c in open(f'/proc/{pid}/task/{pid}/children').read().split():
            out.append(int(c))
            out += children(int(c))
    except OSError:
        pass
    return out


# --------------------------------------------------------------------------------------------- analysis
def pts_check(frames):
    """Is the SPA header pts usable as a second clock?  Reported, never assumed."""
    pts = np.array([f[PTS] for f in frames], dtype=np.int64)
    recv = np.array([f[RECV] for f in frames], dtype=np.int64)
    n = len(frames)
    if n < 3:
        return {'n': n, 'usable': False, 'why': 'too few frames'}
    lag = (recv - pts) / 1e6
    ok_range = (pts > 0) & (pts <= recv)
    mono = bool(np.all(np.diff(pts) >= 0))
    dp, dr = np.diff(pts) / 1e6, np.diff(recv) / 1e6
    corr = float(np.corrcoef(dp, dr)[0, 1]) if n > 4 and dp.std() > 0 and dr.std() > 0 else None
    seqs = np.array([f[HSEQ] for f in frames])
    res = {
        'n': n, 'frac_pts_in_range': round(float(ok_range.mean()), 4), 'monotonic': mono,
        'recv_minus_pts_ms': {'min': round(float(lag.min()), 2), 'p50': round(float(np.median(lag)), 2),
                              'p90': round(float(np.percentile(lag, 90)), 2), 'max': round(float(lag.max()), 2)},
        'corr_dpts_drecv': None if corr is None else round(corr, 3),
        'header_seq_distinct': int(len(set(seqs.tolist()))), 'header_flags': sorted(set(f[HFLAGS] for f in frames)),
    }
    res['usable'] = bool(ok_range.mean() >= 0.99 and mono and lag.max() < 100 and (corr or 0) > 0.9)
    res['note'] = ('pts looks like a CLOCK_MONOTONIC compositor frame time; relation to a real vblank is NOT verifiable '
                   'on a virtual output' if res['usable'] else 'pts NOT usable as a clock; recv time only')
    return res


def analyse(frames, thumbs, t0, start_idx, end_idx, use_pts):
    """frames[start_idx-1] is the pre-trigger pose; frames[end_idx-1] the settled pose. Times are ms after t0."""
    def tm(f):
        return f[PTS] if use_pts else f[RECV]
    pre, fin = frames[start_idx - 1], frames[end_idx - 1]
    pre_t, fin_t = thumbs[start_idx - 1].astype(np.int16), thumbs[end_idx - 1].astype(np.int16)
    seg = [i for i in range(start_idx, end_idx) if frames[i][RECV] >= t0]
    res = {}

    def ms(i):
        return None if i is None else (tm(frames[i]) - t0) / 1e6
    first = next((i for i in seg if frames[i][NDIFF] >= NDIFF_MIN), None)
    res['first_diff_ms'] = ms(first)
    first_t = next((i for i in seg if np.abs(thumbs[i].astype(np.int16) - pre_t).max() > 6), None)
    res['first_thumb_ms'] = ms(first_t)
    sw, sh, fw, fh = pre[FW], pre[FH], fin[FW], fin[FH]

    def progress(v, s, e):
        return None if abs(e - s) < 4 else (v - s) / (e - s)

    def reached(f, which):
        out = True
        for sel, (s, e, v) in (('w', (sw, fw, f[FW])), ('h', (sh, fh, f[FH]))):
            if sel not in which:
                continue
            p = progress(v, s, e)
            out &= p is None or p >= 0.9
        return out
    res['w90_ms'] = ms(next((i for i in seg if reached(frames[i], 'w')), None))
    res['h90_ms'] = ms(next((i for i in seg if reached(frames[i], 'h')), None))
    res['size90_ms'] = ms(next((i for i in seg if reached(frames[i], 'wh')), None))
    # content gone: sustained <= GONE_FRAC of the open pose's content-edge count
    ref = pre[CONTENT]
    res['content_ref'] = ref
    gone = None
    if ref >= 100:
        thr = max(10, GONE_FRAC * ref)
        gone = end_idx
        for i in range(end_idx - 1, start_idx - 1, -1):
            if frames[i][CONTENT] <= thr:
                gone = i
            else:
                break
        gone = gone if gone < end_idx else None
    res['gone_ms'] = ms(gone)
    # settle
    settle = end_idx - 1
    for i in range(end_idx - 1, start_idx - 1, -1):
        d = np.abs(thumbs[i].astype(np.int16) - fin_t)
        if d.mean() <= 1.0 and d.max() <= 24:
            settle = i
        else:
            break
    res['settle_ms'] = ms(settle)
    lo = first if first is not None else start_idx
    times = [tm(frames[i]) for i in range(max(start_idx - 1, lo - 1), settle + 1)]
    gaps = [(b - a) / 1e6 for a, b in zip(times, times[1:])]
    res['gaps'] = gaps
    res['n_frames'] = len(times) - 1
    res['sizes'] = [(sw, sh), (fw, fh)]
    res['curve'] = [(round((tm(frames[i]) - t0) / 1e6, 2), frames[i][FW], frames[i][FH], frames[i][CONTENT], frames[i][NDIFF])
                    for i in range(start_idx, min(end_idx, settle + 2))]
    return res


# --------------------------------------------------------------------------------------------- scenarios
def topline_xy(s, which):
    """Click targets from the measured open island (row probe at y=20 gives left edge + width of the 760 px
    island, minus the corner radius): minus button 31 px in from the right edge, topline background at the
    horizontal centre (clear of the clock/title at the left and the minus at the right)."""
    with s.lock:
        f = s.frames[-1]
    left, width, top = f[FWX], f[FW], max(f[FHY], 0)
    if width < 300:
        raise RuntimeError(f'island not open (width {width})')
    y = top + 22
    if which == 'minus':
        return left + width - 31, y
    return left + width // 2, y


def open_island(s, view, how='pin'):
    """Close anything left over, then open and wait for the compositor to settle. Not measured."""
    s.seat(f'move {PARK[0]} {PARK[1]}')
    for _ in range(3):
        if s.mode() in ('idle', 'still'):
            break
        s.after(lambda: s.panel('pin 7'), 600, 4, 10)
        s.seat(f'move {PARK[0]} {PARK[1]}')
        s.wait_quiet(500, 10)
    s.after(lambda: s.panel('pin 7' if how == 'pin' else 'enter'), 500, 6, 12)
    with s.lock:
        w = s.frames[-1][FW]
    if w < 300:
        raise RuntimeError(f'island did not open ({how}, width {w}, mode {s.mode()})')


def select_view(s, view):
    if view == 'terminal':
        return
    if view == 'settings':
        open_island(s, view)
        with s.lock:
            f = s.frames[-1]
        x, y = f[FWX] + f[FW] + 10 + 20, max(f[FHY], 0) + 20
        s.seat(f'move {x} {y}')
        s.after(lambda: (s.seat('press'), s.seat('release')), 800, 4, 10)
        s.seat(f'move {PARK[0]} {PARK[1]}')
        s.wait_quiet(600, 10)
        s.after(lambda: s.panel('pin 7'), 600, 6, 10)
        return
    raise ValueError(view)


def close_cycle(s, kind, view):
    """Open (unmeasured), settle, trigger one close (measured), settle. Returns the analysis dict."""
    s.seat(f'move {PARK[0]} {PARK[1]}')
    s.wait_quiet(500, 10)
    open_island(s, view, 'enter' if kind == 'leave' else 'pin')
    m_open = s.mode()
    with s.lock:
        pre_idx = len(s.frames)
        pre_content = s.frames[-1][CONTENT]
    tick = {}
    if kind in ('topline', 'minus'):
        x, y = topline_xy(s, kind)
        s.seat(f'move {x} {y}')
        s.wait_quiet(250, 5)   # hover feedback settles before the measured click
    pre_status = s.status()
    if kind != 'leave' and (pre_status.get('view') != view or m_open not in ('pinned', 'large')):
        raise RuntimeError(f'expected pinned {view}, got {pre_status}')
    with s.lock:
        start_idx = len(s.frames)
    if kind == 'pin':
        t0, _ = s.panel('pin 7')
    elif kind == 'leave':
        t0, _ = s.panel('leave')
    elif kind == 'esc':
        t0 = s.seat(f'key {KEY_ESC}')
    elif kind in ('topline', 'minus'):
        tick['press_ns'] = s.seat('press')
        t0 = s.seat('release')
        s.seat(f'move {PARK[0]} {PARK[1]}')   # after t0: keep the pointer off the closed pill so hover cannot re-open
    else:
        raise ValueError(kind)
    end = time.monotonic() + 6
    while time.monotonic() < end:
        with s.lock:
            n = len(s.frames)
        if n > start_idx:
            break
        time.sleep(0.01)
    s.wait_quiet(700, 8)
    with s.lock:
        end_idx = len(s.frames)
        frames, thumbs = list(s.frames), list(s.thumbs)
    mode_after = s.mode()
    from output_metrics import measure
    if mode_after not in ('idle', 'still') or end_idx <= start_idx:
        raise RuntimeError(f'failed {kind} close: {m_open} -> {mode_after}')
    r = {'output': measure(s.out / 'output.tsv', t0, now_ns()),
         'recv': analyse(frames, thumbs, t0, start_idx, end_idx, False)}
    r['pts'] = analyse(frames, thumbs, t0, start_idx, end_idx, True) if s.pts_ok else None
    r.update(kind=kind, view=view, t0=t0, mode_open=m_open, mode_after=mode_after, open_content=pre_content, **tick)
    s.cycle = getattr(s, 'cycle', 0) + 1
    if s.full and s.cycle <= int(os.environ.get('P13C_SHEET_CYCLES', '1')):
        r['sheet'] = save_sheet(s, kind, view, start_idx, end_idx, r['recv'])
    for i in range(max(0, start_idx - 20)):   # bound memory: older thumbs are never read again
        s.thumbs[i] = None
    if mode_after not in ('idle', 'still'):
        s.after(lambda: s.panel('pin 7'), 600, 4, 8)   # recover to closed
    return r


def save_sheet(s, kind, view, start_idx, end_idx, an):
    """Contact-sheet frames from the full-resolution capture: pre, ~6 in the morph, final."""
    from PIL import Image
    fsz = W * H * 4
    curve = an['curve']
    n = len(curve)
    picks = sorted(set([-1] + [round(k * (n - 1) / 6) for k in range(7)] + [n - 1]))
    out = []
    d = s.out / f'sheet-{s.app}-{s.scheme}-{view}-{kind}'
    d.mkdir(parents=True, exist_ok=True)
    with open(s.full_path, 'rb') as fh:
        for k in picks:
            idx = start_idx - 1 if k < 0 else start_idx + k
            fh.seek(idx * fsz)
            buf = fh.read(fsz)
            if len(buf) < fsz:
                continue
            a = np.frombuffer(buf, np.uint8).reshape(H, W, 4)[:, :, [2, 1, 0]]   # BGRx -> RGB
            name = f'{len(out):02d}.png'
            Image.fromarray(a).crop((200, 0, 1080, 700)).resize((440, 350), Image.Resampling.LANCZOS).save(d / name)
            t = None if k < 0 else curve[k][0]
            out.append({'file': name, 't_ms': t})
    (d / 'frames.json').write_text(json.dumps({'app': s.app, 'scheme': s.scheme, 'view': view, 'kind': kind, 'frames': out}))
    return str(d)


def run_series(app, binary, out, speed, scheme, views, kinds, runs, tag, full):
    s = Session(app, binary, out, speed, scheme, tag, full)
    results = []
    try:
        s.start()
        s.pts_ok = False
        s.seat(f'move {PARK[0]} {PARK[1]}')
        s.wait_quiet(800, 10)
        pss0 = s.pss_kib()
        # warm-up open/close once, unmeasured (first-ever open pays one-off costs; P13-S measured those on open)
        s.after(lambda: s.panel('pin 7'), 800, 6, 12)
        s.after(lambda: s.panel('pin 7'), 800, 6, 12)
        for view in views:
            select_view(s, view)
            for kind in kinds:
                if kind == 'esc' and view == 'terminal':
                    continue           # the PTY owns Escape in the terminal view
                if kind == 'leave' and view != views[0]:
                    continue           # hover-close does not depend on the last view
                n_before = len(results)
                # pts validation from everything seen so far (updated each cell)
                for i in range(runs):
                    with s.lock:
                        pc = pts_check(list(s.frames)) if len(s.frames) > 10 else {'usable': False}
                    s.pts_ok = bool(pc.get('usable'))
                    r = close_cycle(s, kind, view)
                    r['i'] = i
                    results.append(r)
                    err = r.get('error')
                    print(f'  [{app}@{speed} {view}/{kind} #{i}] ' + (err or
                          f"first_diff={r['recv']['first_diff_ms']:.1f} s90={r['recv']['size90_ms']} gone={r['recv']['gone_ms']} "
                          f"settle={r['recv']['settle_ms']:.1f} frames={r['recv']['n_frames']}"), file=sys.stderr, flush=True)
        s.wait_quiet(800, 10)
        with s.lock:
            pc = pts_check(list(s.frames))
            raw = list(s.raw)
        meta = {'app': app, 'binary': str(binary), 'speed': speed, 'scheme': scheme, 'pss_closed_start_kib': pss0,
                'pss_closed_end_kib': s.pss_kib(), 'frames': len(s.frames), 'pts_check': pc,
                'ndiff_min': NDIFF_MIN, 'gone_frac': GONE_FRAC, 'primary_clock': 'KWin VirtualEglLayer pixels + same OutputFrame::presented vblank; per-run output',
                'binary_sha256': sha(binary)}
        (out / 'frames.raw.txt').write_text('\n'.join(raw) + '\n')
    finally:
        s.stop()
    return meta, results


def sha(p):
    import hashlib
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()[:16]


def pctl(vals, q):
    vals = sorted(v for v in vals if v is not None)
    if not vals:
        return None
    k = (len(vals) - 1) * q
    lo, hi = int(k), min(int(k) + 1, len(vals) - 1)
    return round(vals[lo] + (vals[hi] - vals[lo]) * (k - lo), 1)


METRICS = ('first_diff_ms', 'first_thumb_ms', 'w90_ms', 'h90_ms', 'size90_ms', 'gone_ms', 'settle_ms')


def summarise(results, clock='recv'):
    groups = {}
    for r in results:
        if 'error' in r or r.get(clock) is None:
            continue
        groups.setdefault((r['view'], r['kind']), []).append(r)
    out = {}
    for key, rs in sorted(groups.items()):
        a = [r[clock] for r in rs]
        gaps = [g for x in a for g in x['gaps']]
        d = {'n': len(rs), 'frames': sum(x['n_frames'] for x in a),
             'gap_p90': pctl(gaps, .9), 'gap_max': round(max(gaps), 1) if gaps else None,
             'dropped': sum(1 for g in gaps if g > 1.5 * FRAME_MS), 'sizes': a[0]['sizes'],
             'unresolved': {m: sum(1 for x in a if x[m] is None) for m in METRICS if any(x[m] is None for x in a)}}
        for m in METRICS:
            d[m.replace('_ms', '') + '_med'] = pctl([x[m] for x in a], .5)
            d[m.replace('_ms', '') + '_p90'] = pctl([x[m] for x in a], .9)
        out['/'.join(key)] = d
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--app', choices=('tauri', 'qml'), required=True)
    ap.add_argument('--bin', required=True)
    ap.add_argument('--out', required=True)
    ap.add_argument('--speed', type=int, default=125)
    ap.add_argument('--views', default='terminal,settings')
    ap.add_argument('--kinds', default='pin,esc,topline,minus,leave')
    ap.add_argument('--runs', type=int, default=10)
    ap.add_argument('--scheme', default='catppuccin-mocha')
    ap.add_argument('--tag', default='')
    ap.add_argument('--sheet', action='store_true', help='also save full-resolution contact-sheet frames of the first cycle per cell')
    a = ap.parse_args()
    build_recorder()
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    meta, results = run_series(a.app, a.bin, out, a.speed, a.scheme, a.views.split(','), a.kinds.split(','), a.runs,
                               a.tag or f'{a.app}{a.speed}', a.sheet)
    output_summary = {}
    for view, kind in sorted({(r['view'], r['kind']) for r in results}):
        trials = [r['output'] for r in results if (r['view'], r['kind']) == (view, kind)]
        if len(trials) != a.runs:
            raise RuntimeError(f'incomplete cell {view}/{kind}')
        output_summary[f'{view}/{kind}'] = {'n': len(trials),
            **{metric: {'median': pctl([v[metric] for v in trials], .5), 'p90': pctl([v[metric] for v in trials], .9)}
               for metric in ('first_ms', 'size90_ms', 'content95_ms')},
            'missed_refresh_slots': sum(v['missed_refresh_slots'] for v in trials)}
    summary = {'output': output_summary, 'recv_diagnostic': summarise(results, 'recv'), 'pts_diagnostic': summarise(results, 'pts')}
    (out / 'results.json').write_text(json.dumps({'meta': meta, 'summary': summary, 'runs': results}, indent=1))
    print(json.dumps({'meta': meta, 'summary': output_summary}, indent=1))


if __name__ == '__main__':
    main()
