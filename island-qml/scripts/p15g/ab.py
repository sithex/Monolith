#!/usr/bin/env python3
"""Alternating release A/B in one private KWin and on one persistent seat.

Use a closed observation window long enough to cross the old 4.2 s cache
release but shorter than the experimental grace. Do not extend the lifetime
of a loaded page merely to retain its component/renderer caches.
"""
import argparse
import importlib.util
import json
import os
from pathlib import Path
import statistics
import subprocess
import sys
import threading

import numpy as np

os.environ.setdefault('MONOLITH_SCRATCH', str(Path.home() / '.hermes/cache/scratch/p15g'))
SCRIPTS = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(SCRIPTS / 'p13c'), str(SCRIPTS)]


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


p13c = load('p13c_bench', SCRIPTS / 'p13c/bench.py')
parity_qml = load('parity_qml', SCRIPTS / 'parity-qml.py')


def sample(sess):
    if sess.proc.poll() is not None:
        raise RuntimeError('sampled an exited island')
    result = parity_qml.sample(sess.proc.pid)
    if not result['pss']:
        raise RuntimeError('no process-tree PSS')
    return result


def trace(comp, t0, end):
    data = np.loadtxt(comp.output_tsv, dtype=np.int64, ndmin=2)
    return data[(data[:, 0] >= t0) & (data[:, 0] <= end)]


def switch_view(sess, view):
    comp = sess.comp
    p13c.verify_view_and_mode(sess, 'pinned', 'terminal')
    if comp.last_output_row()[2] != 760:
        raise RuntimeError('unexpected terminal width for right-side Settings button')
    # Stay on the actual side button until the action has painted; move-off
    # frames are deliberately excluded from the latency measurement.
    moved = comp.seat('move 1050 28')
    comp.wait_quiet(250, 5, required=True, after_ns=moved)
    t0 = p13c.now_ns()
    comp.seat('press')
    release = comp.seat('release')
    comp.wait_quiet(600, 8, required=True, after_ns=release)
    end = p13c.now_ns()
    p13c.verify_view_and_mode(sess, 'pinned', view)
    changed = trace(comp, t0, end)
    changed = changed[changed[:, 7] >= 512]
    if not len(changed):
        raise RuntimeError('view changed in actor but not in pixel trace')
    result = {'input_ns': t0, 'release_ack_ns': release,
              'first_ms': (int(changed[0, 0]) - t0) / 1e6,
              'settle_ms': (int(changed[-1, 0]) - t0) / 1e6}
    comp.seat('move 1200 790')
    comp.wait_quiet(300, 6, required=True)
    return result


def run(comp, binary, tag, idle, qsg, knobs=None, setting=None, view='settings'):
    sess = p13c.AppSession(comp, 'qml', binary, 100, 'skin', tag)
    try:
        extra_env = {}
        if knobs is not None:
            extra_env.update(LD_PRELOAD=str(knobs))
            if setting is not None:
                extra_env[setting[0]] = str(setting[1])
        if qsg:
            extra_env.update(QSG_RENDER_TIMING='1', QSG_INFO='1',
                             QT_MESSAGE_PATTERN='%{time boot} %{category}: %{message}')
        sess.start(extra_env=extra_env)
        p13c.run_open_trial(sess, 'press', 'terminal')
        # A prior Settings instance must have been destroyed before measuring a
        # switch back to it. Return through the right slot (now Back), wait for
        # actual terminal paint, then observe >=4.5 s of unchanged output.
        switch_view(sess, view)
        # Back/title button (standalone header); the side slot is not
        # necessarily available after navigation, so use the title Back button.
        comp.seat('move 285 26')
        comp.wait_quiet(200, 5, required=True)
        comp.seat('press')
        release = comp.seat('release')
        comp.seat('move 1200 790')
        comp.wait_quiet(4500, 12, required=True, after_ns=release)
        p13c.verify_view_and_mode(sess, 'pinned', 'terminal')
        switch = switch_view(sess, view)
        before_close = sample(sess)
        close = p13c.run_close_trial(sess, 'esc', view, already_open=True)
        idle_start = sample(sess)
        # This timeout is the CPU integration interval, not readiness or an
        # animation wait. No input or status requests during the interval.
        threading.Event().wait(idle)
        idle_end = sample(sess)
        comp.wait_quiet(500, 8, required=True, after_ns=close['t0'])
        p13c.verify_view_and_mode(sess, 'idle', view)
        # Standalone pill clicks deliberately default to terminal. Panel pin
        # reopens the last view, without accidentally measuring a different pane.
        reopen = p13c.run_open_trial(sess, 'pin_socket', view)
        if view == 'music':
            r = trace(comp, reopen['t0'], p13c.now_ns())
            if not len(r) or r[-1, 8] < 100:
                raise RuntimeError('MPRIS artwork never reached the output')
            progress = r[:, 8] >= .95 * r[-1, 8]
            below = np.flatnonzero(~progress)
            first = int(np.flatnonzero(progress)[0])
            settled = int(below[-1] + 1) if len(below) else 0
            reopen['art95_ms'] = (int(r[first, 0]) - reopen['t0']) / 1e6
            reopen['art95_settle_ms'] = (int(r[settled, 0]) - reopen['t0']) / 1e6
        after_reopen = sample(sess)
        gaps = reopen['phases']['morph']['gaps_ms'] + close['phases']['morph']['gaps_ms']
        return {'tag': tag, 'sha': p13c.sha(binary), 'close': close, 'reopen': reopen,
                'switch': switch, 'closed_sample_start': idle_start, 'closed_sample_end': idle_end,
                'open_before_close': before_close, 'open_after_reopen': after_reopen,
                'closed_pss_mib': idle_end['pss'] / (1 << 20),
                'open_pss_mib': after_reopen['pss'] / (1 << 20),
                'closed_cpu_percent': 100 * (idle_end['cpu'] - idle_start['cpu']) / (idle_end['t'] - idle_start['t']),
                'morph_gap_variance_ms2': statistics.pvariance(gaps)}
    finally:
        sess.stop()


def line(r):
    op = r['reopen']
    settled = max(op['size_settle_ms'], op['content95_ms'])
    return (f"{r['tag']} closed/open PSS {r['closed_pss_mib']:.2f}/{r['open_pss_mib']:.2f} MiB; "
            f"idle {r['closed_cpu_percent']:.2f}%; reopen geometry/first95/settled "
            f"{op['first_geom_ms']:.2f}/{op['content95_first_ms']:.2f}/{settled:.2f} ms; "
            f"switch first/settled {r['switch']['first_ms']:.2f}/{r['switch']['settle_ms']:.2f} ms; "
            f"morph gaps variance {r['morph_gap_variance_ms2']:.4f} ms²; "
            f"missed open/close {op['morph_missed_slots']}/{r['close']['morph_missed_slots']}")


def build_recorder():
    # P13-C checks both the socket and runtime naming allowlists. Generate a
    # scratch copy which admits ONLY the lane's prefix, retaining every other
    # privacy check and the existing input/timestamp implementation.
    p13c.build_recorder()
    original = (SCRIPTS / 'p13c/bench-rec.c').read_text()
    guards = (
        ('(strncmp(display, "p13h-", 5) && strncmp(display, "p13c-", 5) && strncmp(display, "p14s-", 5))',
         'strncmp(display, "p15g-", 5)'),
        ('(!strstr(resolved, "/p13h-") && !strstr(resolved, "/p13c-") && !strstr(resolved, "/p14s-"))',
         '!strstr(resolved, "/p15g-")'),
    )
    for old, new in guards:
        if original.count(old) != 1:
            raise RuntimeError('P13-C private socket guard changed; refusing to build recorder')
        original = original.replace(old, new)
    root = p13c.BIN_DIR
    src = root / 'p15g-rec.c'
    src.write_text(original)
    flags = subprocess.check_output(['pkg-config', '--cflags', '--libs', 'libpipewire-0.3', 'wayland-client'],
                                    text=True).split()
    binary = root / 'p15g-rec'
    subprocess.run(['cc', '-O2', '-Wall', '-Wextra', '-I', str(root), str(src), str(root / 'fake-input.c'),
                    str(root / 'screencast.c'), *flags, '-lpthread', '-o', str(binary)], check=True)
    p13c.__dict__['REC_BIN'] = binary

    original = (SCRIPTS / 'p13c/output-clock.cpp').read_text()
    guard = ('(!std::strstr(rt, "/p13h-") && !std::strstr(rt, "/p13c-") &&\n'
             '                    !std::strstr(rt, "/p14s-"))')
    if original.count(guard) != 1:
        raise RuntimeError('P13-C output-clock guard changed; refusing to build probe')
    src = root / 'p15g-output-clock.cpp'
    dump_guard = ('std::strstr(d, "/p13h-") || std::strstr(d, "/p13h/") ||\n'
                  '                                std::strstr(d, "/p14s-") || std::strstr(d, "/p14s/")')
    if original.count(dump_guard) != 1:
        raise RuntimeError('P13-C frame dump guard changed; refusing to build probe')
    bmp_guard = 'std::strstr(dump_dir, "/p14s-") || std::strstr(dump_dir, "/p14s/")'
    if original.count(bmp_guard) != 1:
        raise RuntimeError('P13-C BMP guard changed; refusing to build probe')
    original = original.replace(guard, '!std::strstr(rt, "/p15g-")').replace(
        dump_guard, 'std::strstr(d, "/p15g-")').replace(bmp_guard, 'std::strstr(dump_dir, "/p15g-")')
    # Observe the actual magenta album cover on the compositor (not a Loader
    # Ready signal). Reuse the existing full framebuffer readback.
    marker = '        sample = {frame,w,h,content,wy,now()-begin,changed_px,std::move(dump_img)};'
    if original.count(marker) != 1:
        raise RuntimeError('P13-C sample changed; refusing to build probe')
    original = original.replace('int changed_px; QImage', 'int changed_px; int art_px; QImage')
    original = original.replace(marker, '''        int art_px = 0;
        if (std::getenv("P15G_PROBE_ART")) {
            for (int y = 40; y < 360; y += 4) {
                const auto *p = row(y) + 4 * 260;
                for (int x = 260; x < 1020; x += 4, p += 16)
                    art_px += p[0] > 140 && p[1] < 80 && p[2] > 140;
            }
        }
        sample = {frame,w,h,content,wy,now()-begin,changed_px,art_px,std::move(dump_img)};''')
    original = original.replace('%d %d\\n",\n                     (long long)t.count()', '%d %d %d\\n",\n                     (long long)t.count()')
    original = original.replace('sample.wy,sample.changed_px);', 'sample.wy,sample.changed_px,sample.art_px);')
    src.write_text(original)
    flags = subprocess.check_output(['pkg-config', '--cflags', '--libs', 'Qt6Gui'], text=True).split()
    binary = root / 'p15g-output-clock.so'
    subprocess.run(['c++', '-shared', '-fPIC', '-O2', '-Wall', '-Wextra', str(src),
                    *flags, '-ldl', '-o', str(binary)], check=True)
    p13c.__dict__['OUTPUT_SO'] = binary


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--base', type=Path, required=True)
    cli.add_argument('--candidate', type=Path, required=True)
    cli.add_argument('--out', type=Path, required=True)
    cli.add_argument('--pairs', type=int, default=3)
    cli.add_argument('--idle', type=float, default=10)
    cli.add_argument('--qsg', action='store_true')
    options = cli.add_mutually_exclusive_group()
    options.add_argument('--arenas', type=int, choices=(2, 4))
    options.add_argument('--pixmap-kib', type=int, choices=(8192, 16384))
    args = cli.parse_args()
    setting = ('P15G_ARENAS', args.arenas) if args.arenas else (
              ('P15G_PIXMAP_KIB', args.pixmap_kib) if args.pixmap_kib else None)
    if args.pairs < 1 or args.idle < 5:
        cli.error('require a positive number of pairs, and idle of at least 5 seconds')
    for binary in (args.base, args.candidate):
        if not binary.is_file():
            cli.error(f'no such binary: {binary}')
    build_recorder()
    knobs = None
    if setting is not None:
        if args.base.resolve() != args.candidate.resolve():
            cli.error('use the same binary for both arms of a startup-constant experiment')
        knobs = p13c.BIN_DIR / 'p15g-knobs.so'
        flags = subprocess.check_output(['pkg-config', '--cflags', '--libs', 'Qt6Gui'], text=True).split()
        subprocess.run(['c++', '-shared', '-fPIC', '-O2', '-Wall', '-Wextra',
                        str(Path(__file__).with_name('cache-knobs.cpp')), *flags, '-ldl',
                        '-o', str(knobs)], check=True)
    art = args.pixmap_kib is not None
    if art:
        def media_layout():
            layout = original_layout()
            layout['buttons'][2]['action'] = {'openApp': {'appId': 'music'}}
            return layout

        def media_settings(speed):
            settings = original_settings(speed)
            settings['moduleRegistry'] = {'version': 2, 'modules': [
                {'id': 'music', 'enabled': True, 'order': 0, 'config': {
                    'type': 'music', 'lyrics': False, 'equalizer': False, 'equalizerBands': 16}},
            ]}
            return settings

        original_layout = p13c.layout_fixture
        original_settings = p13c.settings_fixture
        p13c.__dict__['layout_fixture'] = media_layout
        p13c.__dict__['settings_fixture'] = media_settings
        original_spawn = p13c.SharedCompositor.spawn

        def spawn(self, name, argv, env, **kwargs):
            if name == 'kwin':
                env = {**env, 'P15G_PROBE_ART': '1'}
            return original_spawn(self, name, argv, env, **kwargs)

        p13c.SharedCompositor.spawn = spawn
    comp = p13c.SharedCompositor(args.out, 'ab', prefix='p15g')
    try:
        comp.start()
        if art:
            from PIL import Image
            cover = comp.rt_dir / 'p15g-cover.png'
            Image.new('RGB', (768, 768), '#ff00ff').save(cover)
            comp.spawn('mpris', ['/usr/bin/python3', str(Path(__file__).with_name('mpris.py')), str(cover)], comp.base_env)
            p13c.wait_for('private MPRIS player', lambda: 'P15G_MPRIS_READY' in (comp.out / 'mpris.log').read_text())
        for n in range(1, args.pairs + 1):
            for label, binary in (('A', args.base), ('B', args.candidate)):
                tag = f'{label}{n}'
                result = run(comp, binary.resolve(), tag, args.idle, args.qsg, knobs,
                             setting if label == 'B' else None, 'music' if art else 'settings')
                if setting is not None:
                    var, value = setting
                    expected = value if label == 'B' else {'P15G_ARENAS': 1, 'P15G_PIXMAP_KIB': 1024}[var]
                    markers = (comp.out / f'app-{tag}.log').read_text().splitlines()
                    if f'{var}={expected}' not in markers:
                        raise RuntimeError(f'{tag}: startup override {var}={expected} not observed')
                    result['override'] = {var: expected}
                (comp.out / f'{tag}.json').write_text(json.dumps(result, indent=2) + '\n')
                print(line(result), flush=True)
    finally:
        try:
            comp.stop()
        finally:
            p13c.check_portal_mount()


if __name__ == '__main__':
    main()
