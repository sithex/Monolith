#!/usr/bin/env python3
"""P11-M: private-KWin capture of the Music page with scenario fixtures (never real players).

  p11m-capture.py --bin ABS --out ABS_DIR --scenario playing-synced [--scheme catppuccin-latte]

Wraps parity-qml.py: patches its fixture bundle so media-changed / lyrics-changed / settings-changed carry the
scenario, then runs the normal capture for the single `music` state. Output: <out>/music.png + meta.json.
Scenarios: paused-nolyrics, playing-synced, paused-synced, playing-plain, notfound, off, narrow-synced.
"""
import argparse
import importlib.util
import json
import os
import struct
import sys
import time
import zlib
from pathlib import Path

HERE = Path(__file__).resolve().parent


def art_png(path):
    w = h = 96
    rows = []
    for y in range(h):
        row = bytearray([0])
        for x in range(w):
            row += bytes((int(220 - x * 1.2), int(60 + y * 1.3), int(150 + (x ^ y) % 90)))
        rows.append(bytes(row))
    raw = b''.join(rows)

    def chunk(t, d):
        c = struct.pack('>I', len(d)) + t + d
        return c + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
    path.write_bytes(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
                     + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))


LINES = [(0, 'Waiting in a car'), (4000, 'Waiting for a ride in the dark'), (9000, ''), (14000, 'The night city grows'),
         (19000, 'Look at the horizon and it glows'), (24000, 'Clouds and the sky is bright'), (29000, 'Waiting for the light'),
         (34000, 'Out in the open'), (39000, 'Hurry up, we are dreaming'), (44000, 'Under the neon rain')]


def scenario(name, now, art):
    playing = name.startswith('playing')
    pos = 24500
    media = dict(player='Spotify', title='Midnight City', artist='M83', album="Hurry Up, We're Dreaming", playing=playing,
                 positionMs=pos, durationMs=243000, artUrl=art, canControl=True,
                 busName='org.mpris.MediaPlayer2.spotify', status='playing' if playing else 'paused', rate=1.0,
                 sampledAtMs=now, trackId='/t/1', canSeek=True, canGoNext=True, canGoPrevious=True,
                 volumePercent=64, volumeWritable=True, pid=None)
    lyr = dict(rev=1, status='notFound', trackKey='0123456789abcdef', lines=[], plain=None, activeIndex=None)
    enabled = True
    if 'synced' in name:
        lyr.update(status='synced', lines=[dict(timeMs=t, text=x) for t, x in LINES], activeIndex=3)
    elif name == 'playing-plain':
        lyr.update(status='plain', plain='Waiting in a car\nWaiting for a ride in the dark\n\nThe night city grows')
    elif name == 'off':
        enabled = False
        lyr.update(status='off')
    return media, lyr, enabled


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--bin', required=True)
    ap.add_argument('--out', required=True)
    ap.add_argument('--scenario', default='playing-synced')
    ap.add_argument('--scheme', default='')
    ap.add_argument('--width', type=int, default=760)
    ap.add_argument('--height', type=int, default=640)
    ap.add_argument('--scratch', default=str(Path(os.environ.get('MONOLITH_SCRATCH', str(Path.home() / '.hermes/cache/scratch/p11m'))) / 'pq'))
    a = ap.parse_args()
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    art = Path(a.scratch).parent / 'art.png'
    art_png(art)
    spec = importlib.util.spec_from_file_location('parity_qml', HERE / 'parity-qml.py')
    mod = importlib.util.module_from_spec(spec)
    sys.path.insert(0, str(HERE))
    spec.loader.exec_module(mod)
    orig = mod.bundle

    def patched(now, *args, **kw):
        b = orig(now, *args, **kw)
        media, lyr, enabled = scenario(a.scenario, now, 'data:image/png;base64,' + __import__('base64').b64encode(art.read_bytes()).decode())
        ev = [e for e in b['events'] if e['event'] not in ('media-changed', 'lyrics-changed')]
        ev.append(dict(event='settings-changed', payload=dict(lyricsEnabled=enabled)))
        ev.append(dict(event='media-changed', payload=dict(rev=500, nowPlaying=media)))
        ev.append(dict(event='lyrics-changed', payload=lyr))
        b['events'] = ev
        return b
    mod.bundle = patched
    plan = out / 'plan.json'
    plan.write_text(json.dumps({'scheme': a.scheme or 'skin', 'width': a.width, 'height': a.height, 'backdrop': '#000000',
                                'fixtureMs': int(time.time() * 1000), 'measure': False,
                                'states': [{'id': 'music', 'view': 'music'}]}))
    sys.argv = ['parity-qml.py', '--bin', a.bin, '--out', str(out), '--plan', str(plan), '--scratch', a.scratch]
    mod.main()


if __name__ == '__main__':
    main()
