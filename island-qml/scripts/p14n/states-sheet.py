#!/usr/bin/env python3
"""Fail-closed measured card crops for the paired private compositor captures."""
import argparse
import json
import re
from pathlib import Path

from PIL import Image, ImageDraw

STATES = ('colour', 'plain', 'critical', 'picker_failure', 'banner')


def card_crop(path, rect, origin):
    image = Image.open(path).convert('RGBA')
    x, y, w, h = rect
    x, y = x - origin[0], y - origin[1]
    # Card width is measured from layout, not inferred from similar pixels.
    box = (round(x), round(y), round(x + w), round(y + h))
    assert 0 <= box[0] < box[2] <= image.width and 0 <= box[1] < box[3] <= image.height, (path, box, image.size)
    return image.crop(box)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('scratch', type=Path)
    ap.add_argument('--approvals', action='store_true')
    args = ap.parse_args()
    scratch = args.scratch
    from fixture_data import APPROVALS
    states = tuple(APPROVALS) if args.approvals else STATES
    prefix = 'approval' if args.approvals else 'states'
    sheet = Image.new('RGB', (1136, 1300), '#272932')
    draw = ImageDraw.Draw(sheet)
    failures = []
    y = 8
    for skin, bg in [('dark', '#000000'), ('latte', '#d6d7dc')]:
        ref = scratch / f'p14n-{prefix}-ref-{skin}'
        qt = scratch / f'p14n-{prefix}-qt-{skin}'
        meta = json.loads((ref / 'meta.json').read_text())
        marks = [json.loads(m) for m in re.findall(r'P14N_STATES CAPTURE (.+)', qt.with_suffix('.log').read_text())]
        assert [r['state'] for r in marks] == list(states), marks
        for name, qt_mark in zip(states, marks):
            m = meta[name]
            assert 'error' not in m and m['settled'], (skin, name, m)
            kind = 'banner' if name == 'banner' else 'toast'
            selector = '.approval-notice' if args.approvals else f'[data-testid=notification-{kind}]'
            [dom] = m['rects'][selector]
            q, t = qt_mark['rect'], dom['rect']
            print(f'{skin:5} {name:14} Tauri {t[2]} x {t[3]}   QML {q[2]} x {q[3]}')
            if max(abs(a-b) for a, b in zip(t[2:], q[2:])) > 2:
                failures.append((skin, name, t, q))
            origin = [-x for x in m['dom_origin']]
            crops = [card_crop(ref / f'{name}.png', t, origin), card_crop(qt / f'{name}.png', q, (0, 0))]
            for x, label, crop in zip((8, 576), ('Tauri', 'QML'), crops):
                draw.text((x, y), f'{label} / {skin} / {name}', fill='white')
                backing = Image.new('RGBA', crop.size, bg)
                backing.alpha_composite(crop)
                sheet.paste(backing.convert('RGB'), (x, y + 17))
            y += max(im.height for im in crops) + 24
    assert y <= sheet.height, y
    sheet.crop((0, 0, sheet.width, y)).save(scratch / f'p14n-{prefix}-contact.png')
    if failures:
        raise SystemExit(f'card sizes differ by more than 2 px: {failures}')
    print('P14N_STATES_GEOMETRY=PASS')


if __name__ == '__main__':
    main()
