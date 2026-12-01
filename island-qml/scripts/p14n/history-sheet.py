#!/usr/bin/env python3
"""Show both private history captures and fail on incorrect availability or panel geometry."""
import argparse
import json
from pathlib import Path

from PIL import Image, ImageDraw


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('scratch', type=Path)
    root = ap.parse_args().scratch
    sheet = Image.new('RGB', (1152, 2630), '#272932')
    draw = ImageDraw.Draw(sheet)
    y, failures = 8, []
    for skin, backdrop in [('dark', 'black'), ('latte', '#d6d7dc')]:
        for state in ('available', 'unavailable'):
            dims = []
            for x, kind, engine in [(8, 'ref', 'Tauri'), (584, 'qt', 'QML')]:
                src = root / f'p14n-history-{skin}-{state}-{kind}'
                meta = json.loads((src / 'meta.json').read_text())['notifications']
                assert 'error' not in meta and (kind != 'ref' or meta['settled']), meta
                text = meta['content'] if kind == 'ref' else '\n'.join(p['text'] for p in meta['probes'])
                for title in ['Download complete', 'Nick, your build is green', 'Standup in 5 minutes']:
                    assert title in text, (skin, state, engine, title, text)
                assert ('Fixture notification service is unavailable' in text) == (state == 'unavailable'), text
                left, top, w, h = meta['bbox']
                dims.append((w, h))
                img = Image.open(src / 'notifications.png').convert('RGBA').crop((left, top, left + w, top + h))
                bg = Image.new('RGBA', img.size, backdrop)
                bg.alpha_composite(img)
                draw.text((x, y), f'{engine} / {skin} / {state}  {w}×{h}', fill='white')
                sheet.paste(bg.convert('RGB'), (x, y + 17))
            delta = max(abs(a-b) for a,b in zip(*dims))
            print(skin, state, f'Tauri {dims[0]} QML {dims[1]} max |Δ|={delta}px')
            if delta > 2:
                failures.append((skin, state, dims))
            y += 24 + max(h for _, h in dims)
    assert y <= sheet.height, y
    sheet.crop((0, 0, sheet.width, y)).save(root / 'p14n-history-contact.png')
    if failures:
        raise SystemExit(f'history panel sizes differ by more than 2 px: {failures}')


if __name__ == '__main__':
    main()
