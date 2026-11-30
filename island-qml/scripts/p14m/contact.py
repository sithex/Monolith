#!/usr/bin/env python3
"""Compose same-fixture private parity captures without resampling the panel."""
import json
from pathlib import Path
import sys

from PIL import Image, ImageDraw

root = Path(sys.argv[1])
sheet = Image.new('RGB', (1550, 4 * 682), '#27272a')
pen = ImageDraw.Draw(sheet)
for i, (skin, view) in enumerate((s, v) for s in ('skin', 'catppuccin-latte') for v in ('music', 'settings')):
    for j, renderer in enumerate(('tauri', 'qml')):
        directory = root / skin / renderer / view
        meta = json.loads((directory / 'meta.json').read_text())[view]
        x, y, w, h = meta['bbox']
        with Image.open(directory / meta.get('file', f'{view}.png')) as raw:
            panel = raw.convert('RGBA').crop((x, y, x+w, y+h))
        bg = Image.new('RGBA', panel.size, '#000000' if skin == 'skin' else '#d6d7dc')
        bg.alpha_composite(panel)
        offset = 10 + j * 770, i * 682 + 24
        sheet.paste(bg.convert('RGB'), offset)
        pen.text((offset[0], offset[1]-18), f'{renderer} | {skin} | {view} | {w} × {h}', fill='white')
        print(skin, view, renderer, meta['bbox'])
sheet.save(root / 'p14m-contact.png')
