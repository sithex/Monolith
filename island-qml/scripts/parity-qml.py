#!/usr/bin/env python3
"""QML-side parity capture (P9a).

  python3 parity-qml.py --bin ABS/monolith-qml-island --out ABS/outdir --plan plan.json

plan.json: {"scheme": "skin"|"catppuccin-latte", "width": 760, "height": 640,
            "states": [{"id": "settings", "view": "settings"}, ...],
            "measure": {"idleSec": 5}   # optional; false disables
           }

Output (all under --out):
  <id>.png            QML window grab, RGBA, normally 1180x800 (the overlay window inside the 1280x800 private KWin output)
  <id>.notext.png     the same frame with every Text/TextInput hidden (to rebuild the real background per probe)
  open-000..600.png / close-000..600.png   morph frames (state id "morph"), fixed 5 ms spring steps
  meta.json           {id: {bbox:[x,y,w,h], baseline, probes:[{x,y,w,h,baseline,text,color,opacity,px,weight,role}],
                            scheme, view, mode, window:{w,h}, file, notext} | {error}}  plus "_run" (tooling info)
  measurements.json   whole-tree RSS/PSS/idle CPU (closed + open) and realtime open/close frame deltas
  app.log, kwin.log, bus.log

Isolation: env -i, private dbus-daemon + virtual kwin_wayland, runtime dir 0700, PULSE_SERVER/PIPEWIRE invalid,
MONOLITH_* dirs and HOME in a scratch root, --test-instance --fixture-pty. Never touches /run/user/1000, live config.
The window position inside the KWin output is reported (`window.offset` is null: the overlay is anchored top-centre,
so panel `bbox` is in window coordinates and the PNG is the window grab itself).
"""
import argparse
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

from parity_fixture import seed, verify
from parity_data import bundle

HERE = Path(__file__).resolve().parent
QML_DIR = HERE.parent
WT_DIR = QML_DIR.parent
PAGE = os.sysconf('SC_PAGE_SIZE')
TICK = os.sysconf('SC_CLK_TCK')


def log(*a):
    print('[parity-qml]', *a, file=sys.stderr, flush=True)


def tree_pids(root):
    kids = {}
    for d in os.listdir('/proc'):
        if d.isdigit():
            try:
                st = Path(f'/proc/{d}/stat').read_text()
                ppid = int(st[st.rindex(')') + 2:].split()[1])
                kids.setdefault(ppid, []).append(int(d))
            except (OSError, ValueError):
                pass
    out, todo = [], [root]
    while todo:
        p = todo.pop()
        out.append(p)
        todo.extend(kids.get(p, []))
    return out


def sample(root):
    rss = pss = 0
    cpu = 0.0
    n = 0
    for pid in tree_pids(root):
        try:
            st = Path(f'/proc/{pid}/stat').read_text()
            f = st[st.rindex(')') + 2:].split()
            cpu += (int(f[11]) + int(f[12])) / TICK
            rss += int(f[21]) * PAGE
            try:
                for line in Path(f'/proc/{pid}/smaps_rollup').read_text().splitlines():
                    if line.startswith('Pss:'):
                        pss += int(line.split()[1]) * 1024
            except OSError:
                pass
            n += 1
        except (OSError, ValueError, IndexError):
            pass
    return {'t': time.monotonic(), 'rss': rss, 'pss': pss, 'cpu': cpu, 'procs': n}


def mapping_pss(pid):
    """Aggregate the app's resident mappings, not the whole-tree headline."""
    totals = {}
    name = '[anonymous]'
    with open(f'/proc/{pid}/smaps') as f:
        for line in f:
            if re.match(r'^[0-9a-f]+-[0-9a-f]+ ', line):
                fields = line.rstrip().split(maxsplit=5)
                name = os.path.basename(fields[5]) if len(fields) == 6 else '[anonymous]'
            elif line.startswith('Pss:'):
                totals[name] = totals.get(name, 0) + int(line.split()[1])
    return dict(sorted(totals.items(), key=lambda item: -item[1])[:20])


class Meter(threading.Thread):
    """Tails app.log; samples the process tree between PARITY_IDLE begin/end markers (+ a baseline at boot)."""

    def __init__(self, logfile, pid):
        super().__init__(daemon=True)
        self.logfile, self.pid = logfile, pid
        self.windows = {}
        self.cur = None
        self.stop = threading.Event()

    def run(self):
        pos = 0
        while not self.stop.is_set():
            try:
                with open(self.logfile, 'r', errors='replace') as f:
                    f.seek(pos)
                    chunk = f.read()
                    pos = f.tell()
            except OSError:
                chunk = ''
            for line in chunk.splitlines():
                m = re.search(r'PARITY_IDLE (begin|end) (\w+)', line)
                if m:
                    kind, name = m.groups()
                    if kind == 'begin':
                        self.cur = name
                        self.windows[name] = {'start': sample(self.pid), 'samples': [],
                                              'appMappingPssKiB': mapping_pss(self.pid)}
                    elif self.cur == name:
                        w = self.windows[name]
                        w['end'] = sample(self.pid)
                        self.cur = None
            if self.cur:
                self.windows[self.cur]['samples'].append(sample(self.pid))
            self.stop.wait(0.5)

    def summary(self):
        out = {}
        for name, w in self.windows.items():
            if 'end' not in w:
                continue
            s, e = w['start'], w['end']
            dt = e['t'] - s['t']
            allp = w['samples'] + [s, e]
            out[name] = {
                'seconds': round(dt, 2),
                'cpuPercentOfOneCore': round(100 * (e['cpu'] - s['cpu']) / dt, 2) if dt > 0 else None,
                'rssBytes': max(x['rss'] for x in allp),
                'pssBytes': max(x['pss'] for x in allp),
                'processes': e['procs'],
                'appMappingPssKiB': w['appMappingPssKiB'],
            }
        return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--bin', required=True)
    ap.add_argument('--out', required=True)
    ap.add_argument('--plan', required=True)
    ap.add_argument('--scratch', default=os.path.expanduser('~/.hermes/cache/scratch/monolith-p9a'))
    ap.add_argument('--platform', choices=('kwin', 'offscreen'), default='kwin')
    ap.add_argument('--timeout', type=int, default=240)
    ap.add_argument('--keep-root', action='store_true')
    ap.add_argument('--diagnostic-software-qsg', action='store_true', help='private-KWin control run, not parity evidence')
    args = ap.parse_args()

    binary, out = Path(args.bin), Path(args.out)
    if not binary.is_absolute() or not os.access(binary, os.X_OK):
        raise SystemExit(f'--bin must be an absolute executable path: {binary}')
    if not out.is_absolute():
        raise SystemExit('--out must be absolute')
    plan = json.loads(Path(args.plan).read_text())
    assert plan.get('scheme') in ('skin', 'catppuccin-latte'), f"unsupported scheme {plan.get('scheme')!r}"
    out.mkdir(parents=True, exist_ok=True)
    for old in list(out.glob('*.png')) + [out / 'meta.json']:
        old.unlink(missing_ok=True)

    scratch = Path(args.scratch)
    scratch.mkdir(parents=True, exist_ok=True)
    root = Path(tempfile.mkdtemp(prefix='q-', dir=scratch))
    root.chmod(0o700)
    run = root / 'run'
    for d in ('run', 'home', 'config', 'data', 'cache', 'state', 'runtime', 'cwd'):
        (root / d).mkdir(mode=0o700)
    home = root / 'home'
    # same stub launcher/skin engine as run-private.sh so island Python helpers stay inside scratch
    for sub in ('.hermes/hermes-agent/.hermes/bin', '.hermes/hermes-agent/pm', '.hermes/hermes-agent/hermes_cli', '.hermes/skins'):
        (home / sub).mkdir(parents=True, exist_ok=True)
    (home / '.hermes/hermes-agent/.hermes/bin/hermes').write_text('exec /usr/bin/python3\n')
    (home / '.hermes/hermes-agent/pm/environments.py').write_text('def selected_venv(root):\n    return root\ndef site_packages(venv):\n    return venv\n')
    (home / '.hermes/hermes-agent/hermes_cli/config.py').write_text('def load_config_readonly():\n    return {}\n')
    (home / '.hermes/hermes-agent/hermes_cli/skin_engine.py').write_text(
        'class _Skin:\n    name = "scratch"\n    def get_color(self, key, fallback):\n        return fallback\n'
        'def init_skin_from_config(cfg):\n    pass\ndef get_active_skin():\n    return _Skin()\n')
    sock_bus = root / 'sysbus'
    (root / 'bus.conf').write_text(
        '<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" '
        '"http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">\n'
        f'<busconfig><type>session</type><listen>unix:path={sock_bus}</listen><auth>EXTERNAL</auth>'
        '<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>\n')

    seed(root / 'config', root / 'config', plan)
    app_plan = dict(plan)
    app_plan['out'] = str(out)
    app_plan['fixture'] = bundle(plan.get('fixtureMs', int(time.time() * 1000)))
    if 'measure' not in app_plan:
        app_plan['measure'] = {'idleSec': 5}
    elif app_plan['measure'] is False:
        app_plan.pop('measure')
    (root / 'cwd/parity-plan.json').write_text(json.dumps(app_plan))

    base = {
        'PATH': '/usr/bin:/bin', 'HOME': str(home), 'XDG_CONFIG_HOME': str(root / 'config'),
        'XDG_DATA_HOME': str(root / 'data'), 'XDG_CACHE_HOME': str(root / 'cache'), 'XDG_STATE_HOME': str(root / 'state'),
        'XDG_RUNTIME_DIR': str(run), 'DBUS_SESSION_BUS_ADDRESS': f'unix:path={sock_bus}',
        'DBUS_SYSTEM_BUS_ADDRESS': f'unix:path={root}/no-system-bus',
        'PULSE_SERVER': f'unix:{root}/invalid-pulse', 'PULSE_RUNTIME_PATH': str(root / 'invalid-pulse-dir'),
        'PIPEWIRE_REMOTE': f'{root}/invalid-pipewire', 'PIPEWIRE_RUNTIME_DIR': str(run),
        'ALSA_CONFIG_PATH': '/dev/null', 'GSETTINGS_BACKEND': 'memory',
        'LANG': 'C.UTF-8', 'QT_FORCE_STDERR_LOGGING': '1', 'TMPDIR': str(root),
    }
    app_env = dict(base, HERMES_ISLAND_TEST='1', MONOLITH_DATA_DIR=str(root / 'data'), MONOLITH_CONFIG_DIR=str(root / 'config'),
                   MONOLITH_RUNTIME_DIR=str(root / 'runtime'), MONOLITH_REPO_ROOT=str(WT_DIR), MONOLITH_TEST_MODE='p8-render',
                   QML2_IMPORT_PATH='/usr/lib/qt6/qml', QML_XHR_ALLOW_FILE_READ='1')
    if args.diagnostic_software_qsg:
        app_env['QT_QUICK_BACKEND'] = 'software'
    procs = []

    def spawn(cmd, env, logname, cwd=None):
        f = open(out / logname, 'wb')
        p = subprocess.Popen(cmd, env=env, stdout=f, stderr=subprocess.STDOUT, cwd=cwd, start_new_session=True)
        procs.append(p)
        return p

    def wait_file(path, secs):
        deadline = time.monotonic() + float(secs)
        p = Path(path)
        while not p.exists():
            if time.monotonic() >= deadline:
                raise TimeoutError(f'timed out waiting for {path}')
            time.sleep(0.05)

    t0 = time.monotonic()
    rc = None
    try:
        spawn(['dbus-daemon', '--nofork', '--nosyslog', f'--config-file={root}/bus.conf'], base, 'bus.log')
        wait_file(sock_bus, 15)
        sock = f'parity-qml-{os.getpid()}'
        if args.platform == 'kwin':
            spawn(['kwin_wayland', '--virtual', '--socket', sock, '--width', '1280', '--height', '800', '--no-lockscreen',
                   '--no-global-shortcuts', '--no-kactivities'], dict(base, QT_QPA_PLATFORM='offscreen'), 'kwin.log')
            wait_file(run / sock, 30)
            env = dict(app_env, WAYLAND_DISPLAY=sock, QT_QPA_PLATFORM='wayland')
        else:
            env = dict(app_env, QT_QPA_PLATFORM='offscreen')
        cmd = [str(binary), '--test-instance', '--data-dir', str(root / 'data'), '--fixture-pty',
               '--ui', 'island', '--test-mode', 'p8-render']
        app = spawn(cmd, env, 'app.log', cwd=str(root / 'cwd'))
        meter = Meter(out / 'app.log', app.pid)
        meter.start()
        try:
            rc = app.wait(timeout=args.timeout)
        except subprocess.TimeoutExpired:
            log('timeout; killing app')
            os.killpg(app.pid, signal.SIGKILL)
            rc = 'timeout'
        meter.stop.set()
        meter.join(2)
    finally:
        for p in reversed(procs):
            try:
                os.killpg(p.pid, signal.SIGTERM)
                p.wait(8)
            except (ProcessLookupError, subprocess.TimeoutExpired):
                try:
                    os.killpg(p.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
        # secondary check: the private runtime must be the only socket dir used
        if not args.keep_root:
            shutil.rmtree(root, ignore_errors=True)

    # ---- collect ---------------------------------------------------------------------------------------
    meta, frames, boot, fatal, done = {}, None, None, None, False
    for line in (out / 'app.log').read_text(errors='replace').splitlines():
        if 'PARITY_META ' in line:
            m = json.loads(line.split('PARITY_META ', 1)[1])
            meta[m['id']] = m
        elif 'PARITY_FIXTURE ' in line:
            st, layout = json.loads(line.split('PARITY_FIXTURE ', 1)[1])
            (out / 'fixture-readback.json').write_text(json.dumps(verify(st, layout, plan), indent=2))
        elif 'PARITY_FRAMES ' in line:
            frames = json.loads(line.split('PARITY_FRAMES ', 1)[1])
        elif 'PARITY_BOOT' in line:
            boot = line.split('PARITY_BOOT', 1)[1].strip()
        elif 'PARITY_FATAL' in line:
            fatal = line.split('PARITY_FATAL', 1)[1].strip()
        elif 'PARITY_DONE' in line:
            done = True
    expected = [s['id'] for s in plan['states']]
    for sid in expected:
        if sid not in meta:
            meta[sid] = {'error': fatal or 'state never reported (capture aborted)'}
            continue
        m = meta[sid]
        if 'error' in m:
            continue
        files = [out / m['file']] if m.get('file') else []
        if sid == 'morph':
            files = [out / f['file'] for k in ('open', 'close') for f in m[k].values() if f.get('file')]
        miss = [f.name for f in files if not f.exists()]
        if miss:
            meta[sid] = {'error': f'missing output files {miss}'}
        elif m.get('notext') and not (out / m['notext']).exists():
            m['notext'] = None
    meta['_run'] = {'scheme': plan['scheme'], 'bin': str(binary), 'platform': args.platform, 'rc': rc, 'done': done, 'boot': boot,
                    'fatal': fatal, 'planWidth': plan.get('width'), 'planHeight': plan.get('height'), 'seconds': round(time.monotonic() - t0, 1),
                    'canvas': [1280, 800],
                    'note': 'bbox is [x,y,w,h] of the island panel in the window grab; the grab is the QML window (no extra offset)'}
    (out / 'meta.json').write_text(json.dumps(meta, indent=1))
    msr = {'idle': meter.summary(), 'frames': frames, 'note': 'idle = whole process tree (app + helper children); frames = realtime open/close deltas in ms',
           'rc': rc}
    (out / 'measurements.json').write_text(json.dumps(msr, indent=1))
    bad = [k for k, v in meta.items() if k != '_run' and 'error' in v]
    log(f'done rc={rc} states={len(expected)} errors={bad}')
    return 0 if done and not bad else 1


if __name__ == '__main__':
    sys.exit(main())
