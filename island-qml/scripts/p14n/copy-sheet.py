#!/usr/bin/env python3
"""Compare real card layout after copy resolves/rejects in both engines."""
import argparse
import json
import re
from pathlib import Path

from PIL import Image, ImageDraw
from importlib import import_module


STATES = ('copied_hex', 'copied_rgb', 'copy_error')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('scratch', type=Path)
    root = parser.parse_args().scratch
    crop = import_module('states-sheet').card_crop
    sheet = Image.new('RGB', (832, 1000), '#272932')
    draw = ImageDraw.Draw(sheet)
    y = 8
    failures = []
    for skin, backdrop in [('dark', '#000000'), ('latte', '#d6d7dc')]:
        ref, qt = (root / f'p14n-copy-{engine}-{skin}' for engine in ('ref', 'qt'))
        meta = json.loads((ref / 'meta.json').read_text())
        marks = [json.loads(r) for r in re.findall(r'P14N RESULT (.+)', qt.with_suffix('.log').read_text())]
        assert [m['phase'] for m in marks] == list(range(len(STATES))), marks
        for i, (name, mark) in enumerate(zip(STATES, marks)):
            assert mark['copied'] == (i != 2) and mark['failed'] == (i == 2), mark
            m = meta[name]
            assert 'error' not in m and m['settled'], m
            dom = m['rects']
            [card] = dom['[data-testid=notification-toast]']
            [swatch] = dom['.colour-card-swatch']
            hex_button, rgb_button = dom['.colour-card-copy button']
            rects = dict(swatch=swatch, hex=hex_button, rgb=rgb_button)
            if name == 'copy_error':
                [rects['error']] = dom['.colour-card-error']
            t, q = card['rect'], mark['card']
            pairs = {'card': (t[2:], q[2:])}
            for element, node in rects.items():
                # The text line box and its block can differ in width; check its baseline box height and position.
                a, b = node['rect'], mark[element]
                local = lambda r, card: [r[0] - card[0], r[1] - card[1], *r[2:]]
                pairs[element] = local(a, t), local(b, q)
            for element, (a, b) in pairs.items():
                delta = max(abs(left - right) for left, right in zip(a, b))
                print(f'{skin:5} {name:10} {element:6} max |Δ|={delta:.3f} px')
                if delta > 2:
                    failures.append((skin, name, element, a, b))
            a = crop(ref / f'{name}.png', t, [-v for v in m['dom_origin']])
            b = crop(qt / f'result-{i}.png', q, (0, 0))
            for x, label, pic in [(8, 'Tauri', a), (424, 'QML', b)]:
                draw.text((x, y), f'{label} / {skin} / {name}', fill='white')
                bg = Image.new('RGBA', pic.size, backdrop)
                bg.alpha_composite(pic)
                sheet.paste(bg.convert('RGB'), (x, y + 17))
            y += 24 + max(a.height, b.height)
    assert y <= sheet.height
    sheet.crop((0, 0, sheet.width, y)).save(root / 'p14n-copy-contact.png')
    if failures:
        raise SystemExit(f'copy state rectangles differ by more than 2 px: {failures}')
    print('P14N_COPY_GEOMETRY=PASS')


if __name__ == '__main__':
    main()
