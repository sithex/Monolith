import os, re, shutil, signal, subprocess, time, json
from pathlib import Path
from PIL import Image
import numpy as np

scratch = Path(os.environ['MONOLITH_SCRATCH'])  # needs backdrop.qml, p12s-seat there
root = Path('/tmp/p12s-repro4') # wait: keep inside scratch per instructions!
root = scratch / 'p12s-r4'
if root.exists():
    shutil.rmtree(root)
for d in ('p12s-run', 'home', 'config', 'data', 'cache', 'state', 'runtime', 'shots'):
    (root / d).mkdir(parents=True, mode=0o700)
(root / 'p12s-run').chmod(0o700)
home = root / 'home'
for sub in ('.hermes/hermes-agent/.hermes/bin', '.hermes/hermes-agent/pm', '.hermes/hermes-agent/hermes_cli', '.hermes/skins'):
    (home / sub).mkdir(parents=True, exist_ok=True)
(home / '.hermes/hermes-agent/.hermes/bin/hermes').write_text('#!/bin/sh\nexec /usr/bin/python3\n')
(home / '.hermes/hermes-agent/pm/environments.py').write_text('def selected_venv(r): return r\ndef site_packages(v): return v\n')
(home / '.hermes/hermes-agent/hermes_cli/config.py').write_text('def load_config_readonly(): return {}\n')
(home / '.hermes/hermes-agent/hermes_cli/skin_engine.py').write_text(
    'class _S:\n name="scratch"\n def get_color(self,k,f): return f\ndef init_skin_from_config(c): pass\ndef get_active_skin(): return _S()\n'
)

# Enable blur in kwinrc
(root / 'config/kwinrc').write_text('[Plugins]\nblurEnabled=true\n\n[Effect-blur]\nBlurStrength=10\nNoiseStrength=0\n')
# Seed settings with translucent=true
(root / 'config/monolith').mkdir(parents=True, exist_ok=True)
(root / 'config/monolith/settings.json').write_text(json.dumps({
    "translucent": True,
    "glassStrength": 55,
    "borderEnabled": True,
    "hoverDelay": 0,
    "layout": {
        "buttonDiameter": 40,
        "gap": 10,
        "preset": {"type": "custom", "width": 760, "maxHeight": 640},
        "buttons": [
            {"id": "apps", "side": "left", "slot": 0, "action": {"type": "appGrid"}},
            {"id": "settings", "side": "right", "slot": 0, "action": {"type": "settings"}},
            {"id": "picker", "side": "bottom", "slot": 0, "action": {"type": "pickColour"}},
            {"id": "music", "side": "bottom", "slot": 1, "action": {"type": "nowPlaying"}},
            {"id": "coffee", "side": "bottom", "slot": 2, "action": {"type": "keepAwake"}},
        ],
        "version": 1
    }
}))

sock_bus = root / 'p12s-run/bus'
(root / 'bus.conf').write_text(
    f'<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" '
    f'"http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">'
    f'<busconfig><type>session</type><listen>unix:path={sock_bus}</listen><auth>EXTERNAL</auth>'
    f'<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>'
)

base = {
    'PATH': '/usr/bin:/bin',
    'HOME': str(home),
    'XDG_CONFIG_HOME': str(root / 'config'),
    'XDG_DATA_HOME': str(root / 'data'),
    'XDG_CACHE_HOME': str(root / 'cache'),
    'XDG_STATE_HOME': str(root / 'state'),
    'XDG_RUNTIME_DIR': str(root / 'p12s-run'),
    'DBUS_SESSION_BUS_ADDRESS': f'unix:path={sock_bus}',
    'DBUS_SYSTEM_BUS_ADDRESS': f'unix:path={root}/no-sys-bus',
    'PULSE_SERVER': f'unix:{root}/no-pulse',
    'PIPEWIRE_REMOTE': f'{root}/no-pw',
    'LANG': 'C.UTF-8',
    'TMPDIR': str(root),
    'QT_FORCE_STDERR_LOGGING': '1',
    'HERMES_ISLAND_TEST': '1',
    'MONOLITH_DATA_DIR': str(root / 'data'),
    'MONOLITH_CONFIG_DIR': str(root / 'config'),
    'MONOLITH_RUNTIME_DIR': str(root / 'runtime'),
    'MONOLITH_REPO_ROOT': str(Path(__file__).resolve().parents[3]),
}
print('len(sock_bus)=', len(str(sock_bus)))
procs = []
def spawn(cmd, env, logname):
    f = open(root / logname, 'wb')
    p = subprocess.Popen(cmd, env=env, stdout=f, stderr=subprocess.STDOUT, start_new_session=True)
    procs.append(p)
    return p

def wait_for(kind, path, timeout, marker=None):
    deadline = time.monotonic() + float(timeout)
    p = Path(path)
    pat = re.compile(marker) if marker else None
    while time.monotonic() < deadline:
        if kind == 'file' and p.exists():
            return
        if kind == 'log' and p.is_file() and pat.search(p.read_text(errors='replace')):
            return
        time.sleep(0.05)
    raise TimeoutError(f'timed out waiting for {kind} {path}')

try:
    spawn(['dbus-daemon', '--nofork', '--nosyslog', f'--config-file={root}/bus.conf'], base, 'bus.log')
    wait_for('file', sock_bus, 10)
    sock = 'p12s-repro4'
    spawn(['kwin_wayland', '--virtual', '--socket', sock, '--width', '1280', '--height', '800', '--no-lockscreen', '--no-global-shortcuts', '--no-kactivities'], dict(base, QT_QPA_PLATFORM='offscreen'), 'kwin.log')
    wait_for('file', root / 'p12s-run' / sock, 15)
    wenv = dict(base, WAYLAND_DISPLAY=sock, QT_QPA_PLATFORM='wayland')
    seat_p = subprocess.Popen([str(scratch / 'p12s-seat')], env=wenv, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1)
    procs.append(seat_p)
    line = seat_p.stdout.readline().strip()
    print('seat:', line)

    def seat_cmd(s):
        seat_p.stdin.write(s + '\n')
        seat_p.stdin.flush()
        return seat_p.stdout.readline().strip()

    # Launch backdrop
    spawn(['qml6', str(scratch / 'backdrop.qml')], wenv, 'backdrop.log')
    pass

    # Launch island
    binp = os.environ['ISLAND_BIN']
    spawn([binp, '--test-instance', '--data-dir', str(root / 'data'), '--ui', 'island', '--test-mode', 'p12s-edge'], wenv, 'app.log')
    wait_for('log', root / 'app.log', 30, 'P12S_EDGE_READY')
    pass

    subprocess.run(['spectacle', '-b', '-f', '-n', '-o', str(root / 'shots/01_closed.png')], env=wenv, check=True)

    # Click closed notch at (640, 26)
    seat_cmd('move 640 26')
    seat_cmd('press')
    seat_cmd('release')
    pass
    subprocess.run(['spectacle', '-b', '-f', '-n', '-o', str(root / 'shots/02_morph_80ms.png')], env=wenv, check=True)
    pass
    subprocess.run(['spectacle', '-b', '-f', '-n', '-o', str(root / 'shots/03_morph_160ms.png')], env=wenv, check=True)
    wait_for('log', root / 'app.log', 20, '"mode":"large","anim":false')
    subprocess.run(['spectacle', '-b', '-f', '-n', '-o', str(root / 'shots/04_open_idle.png')], env=wenv, check=True)
    print('shots captured in', root / 'shots')
finally:
    for p in reversed(procs):
        try:
            os.killpg(p.pid, signal.SIGTERM); p.wait(5)
        except Exception:
            try: os.killpg(p.pid, signal.SIGKILL)
            except Exception: pass
