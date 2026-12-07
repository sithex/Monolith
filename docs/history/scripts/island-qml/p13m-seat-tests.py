#!/usr/bin/env python3
"""P13-M end-to-end private-KWin tests with ONE persistent org_kde_kwin_fake_input seat:
1. RangeBar (MusicView volume slider inside horizontal Flickable):
   - hover swell 14 -> 20 px sampled per frame vs 120 ms ease-out curve, hitbox 20 px unchanged
   - press-move-release drag in 30 small steps with vertical jitter: value tracks pointer every step,
     never dropped mid-gesture, Flickable never steals, final commit emitted on release
2. SettingsView rail icons (real SettingsSectionIcon inside real SettingsView rail buttons):
   - real pointer hover over 'general' rail button -> spin 0..360 deg over ~700 ms matching IconMotion.sample
   - real pointer hover over 'notifications' rail button -> bell wobble over ~620 ms matching IconMotion.sample
   - real pointer unhover -> icons return to rest [0, 0, 0, 1]

Usage: MONOLITH_SCRATCH=/tmp/p13m python3 island-qml/scripts/p13m-seat-tests.py [--views ABS_DIR]
"""
import argparse
import json
import math
import os
import re
import shutil
import subprocess as sp
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
QML_DIR = HERE.parent
IMPORTS_DIR = QML_DIR / 'qml' / 'tests' / 'p11m' / 'imports'


def ease_out_val(p):
    if p <= 0:
        return 0.0
    if p >= 1:
        return 1.0
    lo, hi = 0.0, 1.0
    for _ in range(24):
        u = 0.5 * (lo + hi)
        x = 3 * (1 - u) * (1 - u) * u * 0.23 + 3 * (1 - u) * u * u * 0.32 + u * u * u
        if x < p:
            lo = u
        else:
            hi = u
    u = 0.5 * (lo + hi)
    return 1.0 - (1.0 - u) ** 3


def wait_log(path, pattern, timeout=15):
    deadline = time.monotonic() + float(timeout)
    p = Path(path)
    pat = re.compile(pattern)
    while time.monotonic() < deadline:
        if p.is_file() and pat.search(p.read_text(errors='replace')):
            return True
        time.sleep(0.05)
    return False


def wait_file(path, timeout=15):
    deadline = time.monotonic() + float(timeout)
    p = Path(path)
    while time.monotonic() < deadline:
        if p.exists():
            return True
        time.sleep(0.05)
    return False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--views', type=Path, default=QML_DIR / 'qml' / 'views')
    args = ap.parse_args()

    scratch = Path(os.environ.get('MONOLITH_SCRATCH', str(Path.home() / '.hermes/cache/scratch/p13m'))).resolve()
    scratch.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='p13m-seat-', dir=scratch) as tmp:
        out = Path(tmp)
        run = out / 'r'
        home = out / 'home'
        for d in ('r', 'home', 'config', 'data', 'state', 'cache'):
            (out / d).mkdir(mode=0o700)
        sock = f'p13m-wl-{os.getpid()}'
        assert len(os.fsencode(run / sock)) <= 107

        # Copy harness + views into temp tree so --views can point to baseline 41e13cb or current views
        qroot = out / 'tree'
        (qroot / 'qml').mkdir(parents=True)
        (qroot / 'scripts').mkdir(parents=True)
        shutil.copytree(args.views, qroot / 'qml' / 'views')
        for js in (QML_DIR / 'qml').glob('*.js'):
            shutil.copyfile(js, qroot / 'qml' / js.name)
        shutil.copyfile(HERE / 'p13m-seat-harness.qml', qroot / 'scripts' / 'p13m-seat-harness.qml')

        sess = f'unix:path={run}/bus'
        env = dict(
            PATH='/usr/bin:/bin', HOME=str(home), LANG='C.UTF-8', TMPDIR=str(run),
            XDG_RUNTIME_DIR=str(run), XDG_CONFIG_HOME=str(out / 'config'),
            XDG_DATA_HOME=str(out / 'data'), XDG_STATE_HOME=str(out / 'state'),
            XDG_CACHE_HOME=str(out / 'cache'),
            DBUS_SESSION_BUS_ADDRESS=sess, DBUS_SYSTEM_BUS_ADDRESS=f'unix:path={run}/none',
            PULSE_SERVER=f'unix:{run}/no-pulse', PIPEWIRE_REMOTE='no-pipewire',
            ALSA_CONFIG_PATH='/dev/null', QT_FORCE_STDERR_LOGGING='1',
            QML2_IMPORT_PATH='/usr/lib/qt6/qml',
        )
        procs = []

        def start(logname, cmd, extra=None, stdin=False):
            f = (out / logname).open('wb')
            p = sp.Popen(cmd, env=dict(env, **(extra or {})), cwd=out, stdout=f, stderr=sp.STDOUT,
                         stdin=sp.PIPE if stdin else sp.DEVNULL)
            procs.append((p, f))
            return p

        try:
            seat_src = (HERE / 'p5-seat.c').read_text().replace('"p5-virtual-", 11', '"p13m-wl-", 8').replace('"p5-qml.", 7', '"r", 2')
            (out / 'seat.c').write_text(seat_src)
            xml = '/usr/share/plasma-wayland-protocols/fake-input.xml'
            for mode, dst in [('client-header', 'fake-input-client.h'), ('private-code', 'fake-input.c')]:
                sp.run(['wayland-scanner', mode, xml, out / dst], check=True)
            seat_bin = out / 'p13m-seat'
            sp.run(['cc', out / 'seat.c', out / 'fake-input.c', '-lwayland-client', '-o', seat_bin], check=True)

            start('bus.log', ['dbus-daemon', '--session', f'--address={sess}', '--nofork', '--nosyslog'])
            assert wait_file(run / 'bus'), 'dbus failed to start'
            start('kwin.log', ['kwin_wayland', '--virtual', '--socket', sock, '--width', '1280', '--height', '800',
                               '--no-lockscreen', '--no-global-shortcuts', '--no-kactivities'],
                  {'QT_QPA_PLATFORM': 'offscreen'})
            assert wait_file(run / sock), 'kwin_wayland failed to start'

            wayland = {'WAYLAND_DISPLAY': sock, 'QT_QPA_PLATFORM': 'wayland'}
            seat = start('seat.log', [str(seat_bin)], wayland, stdin=True)
            assert wait_log(out / 'seat.log', '^P5_SEAT_ACK 0$'), 'seat failed to connect'

            seq = 0

            def send_input(cmd):
                nonlocal seq
                seat.stdin.write((cmd + '\n').encode())
                seat.stdin.flush()
                seq += 1
                assert wait_log(out / 'seat.log', f'^P5_SEAT_ACK {seq}$', 5), f'seat ack timeout for: {cmd}'

            # Start pointer at neutral (10, 10) BEFORE launching QML window
            send_input('move 10 10')

            app_log = out / 'app.log'
            start('app.log', ['/usr/lib/qt6/bin/qml', '-I', str(IMPORTS_DIR),
                              str(qroot / 'scripts' / 'p13m-seat-harness.qml')], wayland)
            assert wait_log(app_log, 'P13M_READY', 20), f'harness never ready:\n{app_log.read_text(errors="replace")}'

            lines = app_log.read_text(errors='replace').splitlines()
            ready_line = [l for l in lines if 'P13M_READY ' in l][-1]
            geo = json.loads(ready_line.split('P13M_READY ', 1)[1])
            bar = geo['bar']
            gen_btn = geo['genBtn']
            notif_btn = geo['notifBtn']
            print('GEO', geo, flush=True)

            # --- Test 1: RangeBar hover swell 14 -> 20 px sampled per frame ---
            bar_cx = bar['x'] + bar['w'] // 2
            bar_cy = bar['y'] + bar['h'] // 2
            send_input(f'move {bar_cx} {bar_cy}')
            assert wait_log(app_log, 'P13M_SWELL_DONE', 5), f'hover swell never reached 20px:\n{app_log.read_text()}'

            lines = app_log.read_text(errors='replace').splitlines()
            swell_frames = [json.loads(l.split('P13M_SWELL_FRAME ', 1)[1]) for l in lines if 'P13M_SWELL_FRAME ' in l]
            assert len(swell_frames) >= 4, f'too few swell frames: {len(swell_frames)}'
            assert swell_frames[0]['h'] >= 13.9 and swell_frames[0]['h'] <= 18.5, f'unexpected start h: {swell_frames[0]}'
            assert swell_frames[-1]['h'] >= 19.85, f'did not reach 20px: {swell_frames[-1]}'
            for i in range(1, len(swell_frames)):
                assert swell_frames[i]['h'] >= swell_frames[i - 1]['h'] - 0.05, f'non-monotonic swell at {i}: {swell_frames}'
                assert swell_frames[i]['boxH'] == 20, f'hitbox height changed: {swell_frames[i]}'
            sq = sum(((s['h'] - (14.0 + 6.0 * ease_out_val(max(0.0, min(1.0, s['dt'] / 120.0))))) / 6.0) ** 2
                     for s in swell_frames)
            rmse = math.sqrt(sq / len(swell_frames))
            assert rmse < 0.20, f'hover swell curve rmse {rmse:.3f} >= 0.20 ({swell_frames})'
            print(f'PASS hover_swell: {len(swell_frames)} frames, {swell_frames[0]["h"]:.2f}->{swell_frames[-1]["h"]:.2f}px, dt={swell_frames[-1]["dt"]}ms, rmse={rmse:.3f}', flush=True)

            # --- Test 2: RangeBar 30-step drag with vertical jitter inside horizontal Flickable ---
            steps = 30
            x_start = bar['x'] + max(8, round(0.10 * bar['w']))
            x_end = bar['x'] + min(bar['w'] - 8, round(0.90 * bar['w']))
            send_input(f'move {x_start} {bar_cy}')
            assert wait_log(app_log, 'P13M_DRAG_DUMMY', 0.05) or True
            n_drafts = len([l for l in app_log.read_text(errors='replace').splitlines() if 'P13M_DRAFT ' in l])
            send_input('press')
            assert wait_log(app_log, 'P13M_DRAGGING true', 3), 'press did not engage RangeBar dragging'

            worst_err = 0.0
            for i in range(1, steps + 1):
                px = round(x_start + (x_end - x_start) * i / steps)
                py = bar_cy + ((i % 3) - 1)  # vertical jitter +/-1 px
                prev_cnt = len([l for l in app_log.read_text(errors='replace').splitlines() if 'P13M_DRAFT ' in l])
                send_input(f'move {px} {py}')
                # Wait for observable draft update (each step is ~2.7% so integer draft changes every step)
                deadline = time.monotonic() + 2.0
                got = None
                while time.monotonic() < deadline:
                    cur_lines = [l for l in app_log.read_text(errors='replace').splitlines() if 'P13M_DRAFT ' in l]
                    if len(cur_lines) > prev_cnt:
                        got = json.loads(cur_lines[-1].split('P13M_DRAFT ', 1)[1])
                        break
                    wait_log(app_log, 'P13M_DRAFT', 0.1)
                assert got is not None, f'step {i}: no P13M_DRAFT update at x={px}'
                assert got['dragging'] is True, f'step {i}: drag dropped mid-gesture: {got}'
                assert got['flickDragging'] is False and got['flickX'] == 0, f'step {i}: Flickable stole drag: {got}'
                want = round((px - bar['x']) / bar['w'] * 100.0)
                err = abs(got['draft'] - want)
                worst_err = max(worst_err, err)
                assert err <= 1.5, f'step {i}: draft {got["draft"]} vs pointer {want} (err={err})'

            n_commits_before_rel = len([l for l in app_log.read_text(errors='replace').splitlines() if 'P13M_COMMIT ' in l])
            send_input('release')
            assert wait_log(app_log, 'P13M_DRAGGING false', 3), 'release did not end dragging'
            deadline = time.monotonic() + 2.0
            final_commit = None
            while time.monotonic() < deadline:
                cl = [l for l in app_log.read_text(errors='replace').splitlines() if 'P13M_COMMIT ' in l]
                if len(cl) > n_commits_before_rel or (cl and json.loads(cl[-1].split('P13M_COMMIT ', 1)[1])['dragging'] is False):
                    final_commit = json.loads(cl[-1].split('P13M_COMMIT ', 1)[1])
                    break
                wait_log(app_log, 'P13M_COMMIT', 0.1)
            assert final_commit is not None, 'no commit on release'
            want_final = round((x_end - bar['x']) / bar['w'] * 100.0)
            assert abs(final_commit['percent'] - want_final) <= 1.5, f'final commit {final_commit} vs {want_final}'
            print(f'PASS volume_drag: {steps} steps, worst_err={worst_err:.2f}%, final={final_commit["percent"]}%', flush=True)

            # --- Test 3: Settings icon hover gesture end-to-end via real rail button hover ---
            send_input('move 10 10')
            assert wait_log(app_log, 'P13M_BAR_HOVER_END', 3)

            gen_cx = gen_btn['x'] + gen_btn['w'] // 2
            gen_cy = gen_btn['y'] + gen_btn['h'] // 2
            send_input(f'move {gen_cx} {gen_cy}')
            assert wait_log(app_log, 'P13M_ICON_DONE general', 5), f'general icon did not animate on rail hover:\n{app_log.read_text()}'

            lines = app_log.read_text(errors='replace').splitlines()
            gen_frames = [json.loads(l.split('P13M_ICON_FRAME ', 1)[1]) for l in lines if 'P13M_ICON_FRAME ' in l]
            gen_frames = [f for f in gen_frames if f['section'] == 'general']
            assert len(gen_frames) >= 15, f'too few general icon frames: {len(gen_frames)}'
            for f in gen_frames:
                assert abs(f['pose'][2] - f['want'][2]) < 1e-4, f'spin mismatch: {f}'
            angles = [f['pose'][2] for f in gen_frames]
            for i in range(1, len(angles)):
                assert angles[i] >= angles[i - 1], f'general spin not monotone: {angles}'
            assert angles[-1] >= 359.0, f'general spin did not reach 360: {angles[-1]}'
            gen_dur = gen_frames[-1]['dt']
            assert abs(gen_dur - 700) < 160, f'general spin duration {gen_dur}ms not ~700ms'
            print(f'PASS settings_icon_general: {len(gen_frames)} frames, angle {angles[0]:.1f}->{angles[-1]:.1f}deg, dt={gen_dur}ms', flush=True)

            # Hover 'notifications' rail button -> bell wobble
            notif_cx = notif_btn['x'] + notif_btn['w'] // 2
            notif_cy = notif_btn['y'] + notif_btn['h'] // 2
            send_input(f'move {notif_cx} {notif_cy}')
            assert wait_log(app_log, 'P13M_ICON_REST general', 3), 'general icon did not return to rest'
            assert wait_log(app_log, 'P13M_ICON_DONE notifications', 5), 'notifications icon did not animate on rail hover'

            lines = app_log.read_text(errors='replace').splitlines()
            notif_frames = [json.loads(l.split('P13M_ICON_FRAME ', 1)[1]) for l in lines if 'P13M_ICON_FRAME ' in l]
            notif_frames = [f for f in notif_frames if f['section'] == 'notifications']
            assert len(notif_frames) >= 12, f'too few notifications icon frames: {len(notif_frames)}'
            for f in notif_frames:
                assert abs(f['pose'][2] - f['want'][2]) < 1e-4, f'wobble mismatch: {f}'
            n_angles = [f['pose'][2] for f in notif_frames]
            assert max(n_angles) > 10.0 and min(n_angles) < -8.0, f'bell wobble peaks missing: min={min(n_angles)} max={max(n_angles)}'
            notif_dur = notif_frames[-1]['dt']
            assert abs(notif_dur - 620) < 160, f'bell wobble duration {notif_dur}ms not ~620ms'

            send_input('move 10 10')
            assert wait_log(app_log, 'P13M_ICON_REST notifications', 3), 'notifications icon did not return to rest'
            rest_lines = [l for l in app_log.read_text(errors='replace').splitlines() if 'P13M_ICON_REST ' in l]
            for rl in rest_lines:
                pose = json.loads(rl.rsplit(' ', 1)[1])
                assert pose == [0, 0, 0, 1], f'icon did not settle to neutral: {rl}'
            print(f'PASS settings_icon_notifications: {len(notif_frames)} frames, wobble [{min(n_angles):.1f}..{max(n_angles):.1f}]deg, dt={notif_dur}ms, unhover->rest OK', flush=True)
            return 0
        finally:
            for p, f in reversed(procs):
                if p.poll() is None:
                    p.terminate()
                    try:
                        p.wait(3)
                    except sp.TimeoutExpired:
                        p.kill()
                        p.wait()
                f.close()


if __name__ == '__main__':
    raise SystemExit(main())
