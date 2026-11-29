#!/usr/bin/env python3
"""P13-M: private capture of the Music page for BOTH renderers with the same scenario fixture.

  p13m-capture.py --renderer qml|tauri --bin ABS --out ABS_DIR --scenario playing-synced [--scheme catppuccin-latte]

Reuses p11m-capture.py's scenario table. QML goes through parity-qml.py; Tauri through parity-tauri.py with
tauri_inject_js patched to carry the same media / lyrics / settings events. Output: <out>/music.png + meta.json
(bbox = [x, y, w, h] of the island panel; compare w/h between renderers).
Scenarios: paused-nolyrics, playing-synced, paused-synced, playing-plain, notfound, off, narrow-synced.
"""
import argparse
import base64
import importlib.util
import json
import os
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent


def load(name, file):
    spec = importlib.util.spec_from_file_location(name, HERE / file)
    mod = importlib.util.module_from_spec(spec)
    sys.path.insert(0, str(HERE))
    spec.loader.exec_module(mod)
    return mod


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--renderer', choices=['qml', 'tauri'], required=True)
    ap.add_argument('--bin', required=True)
    ap.add_argument('--out', required=True)
    ap.add_argument('--scenario', default='playing-synced')
    ap.add_argument('--scheme', default='')
    ap.add_argument('--width', type=int, default=760)
    ap.add_argument('--height', type=int, default=640)
    ap.add_argument('--view', default='music')
    ap.add_argument('--scratch', default=str(Path(os.environ.get('MONOLITH_SCRATCH', str(Path.home() / '.hermes/cache/scratch/p13m'))) / 'pq'))
    a = ap.parse_args()
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    cap = load('p11m_capture', 'p11m-capture.py')
    art = Path(a.scratch).parent / 'art.png'
    art.parent.mkdir(parents=True, exist_ok=True)
    # Tauri's eval socket rejects long lines: a 40 px cover keeps the fixture small (both renderers use it).
    import struct
    import zlib
    sz = 40
    rows = b''.join(b'\x00' + b''.join(bytes((int(220 - x * 4), int(60 + y * 4), int(150 + (x ^ y) % 90))) for x in range(sz)) for y in range(sz))

    def chunk(t, d):
        c = struct.pack('>I', len(d)) + t + d
        return c + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
    art.write_bytes(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', sz, sz, 8, 2, 0, 0, 0))
                    + chunk(b'IDAT', zlib.compress(rows)) + chunk(b'IEND', b''))
    art_url = 'data:image/png;base64,' + base64.b64encode(art.read_bytes()).decode()
    plan = out / 'plan.json'
    plan.write_text(json.dumps({'scheme': a.scheme or 'skin', 'width': a.width, 'height': a.height, 'backdrop': '#000000',
                                'fixtureMs': int(time.time() * 1000), 'measure': False,
                                'states': [{'id': a.view, 'view': a.view}]}))
    if a.renderer == 'qml':
        mod = load('parity_qml', 'parity-qml.py')
        orig = mod.bundle

        def patched(now, *args, **kw):
            b = orig(now, *args, **kw)
            media, lyr, enabled = cap.scenario(a.scenario, now, art_url)
            ev = [e for e in b['events'] if e['event'] not in ('media-changed', 'lyrics-changed')]
            ev.append(dict(event='settings-changed', payload=dict(lyricsEnabled=enabled)))
            ev.append(dict(event='media-changed', payload=dict(rev=500, nowPlaying=media)))
            ev.append(dict(event='lyrics-changed', payload=lyr))
            b['events'] = ev
            return b
        mod.bundle = patched
        sys.argv = ['parity-qml.py', '--bin', a.bin, '--out', str(out), '--plan', str(plan), '--scratch', a.scratch]
        mod.main()
    else:
        mod = load('parity_tauri', 'parity-tauri.py')
        data = load('parity_data_p13', 'parity_data.py')

        def patched_js(now=None, rev_base=data.REV_BASE, group=None, only=None):
            now = int(now if now is not None else time.time() * 1000)
            b = data.bundle(now, rev_base, group)
            media, lyr, enabled = cap.scenario(a.scenario, now, art_url)
            ev = [e for e in b['events'] if e['event'] not in ('media-changed', 'lyrics-changed')]
            ev.append(dict(event='settings-changed', payload=dict(lyricsEnabled=enabled)))
            ev.append(dict(event='media-changed', payload=dict(rev=rev_base + 500, nowPlaying=media)))
            ev.append(dict(event='lyrics-changed', payload=lyr))
            b['events'] = ev
            if only:
                b['events'] = [e for e in b['events'] if e['event'] in only]
            js = data._JS % {'data': json.dumps(b, separators=(',', ':'))}
            # The real (sandboxed) lyrics service answers lyricsEnabled with its own idle event; re-emit ours after it.
            again = ''.join(
                "setTimeout(()=>window.__TAURI_INTERNALS__.invoke('plugin:event|emit',{event:'lyrics-changed',payload:%s}),%d);"
                % (json.dumps(dict(lyr, rev=rev_base + 600 + 10 * i), separators=(',', ':')), 700 + 900 * i) for i in range(4))
            return "(()=>{" + again + "return " + js + "})()"
        mod.tauri_inject_js = patched_js
        # Tauri reads lyricsEnabled from settings.json (settings_get), not from an event: seed it.
        import parity_fixture
        parity_fixture.SETTINGS['lyricsEnabled'] = cap.scenario(a.scenario, 0, '')[2]
        sys.argv = ['parity-tauri.py', '--bin', a.bin, '--out', str(out), '--plan', str(plan), '--scratch', a.scratch]
        if os.environ.get('P13M_PROBE'):
            sys.argv += ['--probe', os.environ['P13M_PROBE'], '--probe-view', a.view]
        mod.main()


if __name__ == '__main__':
    main()
