#!/usr/bin/env python3
"""Check the settled colour card against parity-tauri DOM rects and render both skins."""
import argparse
import json
from pathlib import Path

from PIL import Image, ImageDraw


def marker(path, prefix):
    return next(json.loads(line.split(prefix, 1)[1]) for line in path.read_text().splitlines() if prefix in line)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('scratch', type=Path)
    args = parser.parse_args()
    root = args.scratch
    sheet = Image.new('RGB', (904, 440), '#272932')
    draw = ImageDraw.Draw(sheet)
    for row, (skin, scheme, backdrop) in enumerate((('dark', 'skin', '#000000'),
                                                     ('latte', 'catppuccin-latte', '#d6d7dc'))):
        ref = root / f'p14n-reference-{scheme}'
        qml = root / f'p14n-colour-{skin}'
        ref_rects = json.loads((ref / 'meta.json').read_text())['colour']['rects']
        actual = marker(qml.with_suffix('.log'), 'P14N READY ')
        dom_card = ref_rects['[data-testid=notification-toast]'][0]['rect']
        qml_card = actual['card']
        rectangles = {'card size': (qml_card[2:], dom_card[2:])}
        def local(rect, card):
            return [rect[0] - card[0], rect[1] - card[1], *rect[2:]]
        for key, rect in zip(('swatch', 'hex', 'rgb'), [ref_rects['.colour-card-swatch'][0],
                                                        *ref_rects['.colour-card-copy button']]):
            rectangles[key] = local(actual[key], qml_card), local(rect['rect'], dom_card)
        for key, (a, b) in rectangles.items():
            delta = max(abs(x - y) for x, y in zip(a, b))
            assert delta <= 2.0, (skin, key, delta, a, b)
            print(f'{skin:5s} {key:9s} max |Δ| = {delta:.3f} px')
        live = Image.open(root / f'p14n-live-{skin}' / 'p14n-colour.png').convert('RGBA')
        w, h = live.size
        alpha = live.getchannel('A')
        for x, y in ((0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)):
            assert alpha.getpixel((x, y)) == 0, (skin, x, y, alpha.getpixel((x, y)))
        assert alpha.getpixel((w // 2, 0)) != 0, skin
        pixels = json.loads((ref / 'meta.json').read_text())['colour']['bbox']
        tauri = Image.open(ref / 'colour.png').convert('RGBA')
        if tauri.width > 450:
            x, y, w, h = pixels
            tauri = tauri.crop((x, y, x + w, y + h))
        for col, (label, frame) in enumerate((('Tauri', tauri), ('Qt/QML', Image.open(qml / 'start-0.png').convert('RGBA')))):
            x, y = 16 + 446 * col, 16 + 216 * row
            draw.text((x, y), f'{label} / {skin} / #12ab34', fill='white')
            bg = Image.new('RGBA', (426, 178), backdrop)
            bg.alpha_composite(frame, ((bg.width - frame.width) // 2, 0))
            sheet.paste(bg.convert('RGB'), (x, y + 22))
    out = root / 'p14n-colour-contact.png'
    sheet.save(out)
    print(out)


if __name__ == '__main__':
    main()
