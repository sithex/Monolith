#!/usr/bin/env python3
"""Compare two-skin swatch shadow profiles and the overflow button with Tauri."""
import argparse
import json
from pathlib import Path

from PIL import Image, ImageDraw


def reference(folder, state):
    meta = json.loads((folder / 'meta.json').read_text())[state]
    assert 'error' not in meta, meta
    img = Image.open(folder / (state + '.png')).convert('RGBA')
    if img.width > 450:
        x, y, w, h = meta['bbox']
        img = img.crop((x, y, x+w, y+h))
    return img, meta['rects']


def swatch(img):
    # Flat interior identifies the swatch without registering different shell origins.
    # There is a separate 14px dot, so take the component with the longest row.
    runs = [[x for x in range(img.width) if img.getpixel((x, y))[:3] == (18, 171, 52)]
            for y in range(img.height)]
    longest = max(runs, key=len)
    assert len(longest) >= 50, 'Swatch was not painted'
    x = (longest[0] + longest[-1]) // 2
    ys = [y for y, r in enumerate(runs) if x in r and len(r) > 14]
    return x, min(ys), max(ys)


def shadows(img):
    x, y, bottom = swatch(img)
    def red(i, j):
        return img.getpixel((i, j))[0]
    return [red(x+84, bottom + d) - red(x, bottom + d) for d in (3, 5, 7, 9)]


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('scratch', type=Path)
    p.add_argument('--prefix', default='p14n-font', help='Prefix for the QML captures and logs')
    a = p.parse_args()
    sheet = Image.new('RGB', (894, 1400), '#272932')
    draw = ImageDraw.Draw(sheet)
    failures = []
    for row, (skin, scheme, backdrop) in enumerate((('dark', 'skin', '#000000'), ('latte', 'catppuccin-latte', '#d6d7dc'))):
        qt = Image.open(a.scratch / f'{a.prefix}-colour-{skin}/start-0.png').convert('RGBA')
        ts, rects = reference(a.scratch / f'p14n-reference-{scheme}', 'colour')
        stack = Image.open(a.scratch / f'{a.prefix}-stack-{skin}/stack.png').convert('RGBA')
        ref_stack, stack_rects = reference(a.scratch / f'p14n-repaint-{scheme}', 'stack')
        assert stack_rects['.notification-overflow'][0]['background'] == 'rgba(0, 0, 0, 0)'
        # At the centre of the button's left padding: transparent background at rest.
        # The x anchor is obtained from the QML READY marker (rather than guessed).
        log = a.scratch / f'{a.prefix}-stack-{skin}.log'
        marker = next(json.loads(line.split('P14N_STACK READY ', 1)[1]) for line in log.read_text().splitlines()
                      if 'P14N_STACK READY ' in line)
        x, y, w, h = marker['overflow']
        dw = w - stack_rects['.notification-overflow'][0]['rect'][2]
        print(skin, 'overflow width difference', round(dw, 3), 'px')
        if abs(dw) > 2:
            failures.append(f'{skin} overflow width {w} vs Tauri {w-dw}')
        probe = stack.getpixel((round(x)+6, round(y+h/2)))
        off = stack.getpixel((round(x)-6, round(y+h/2)))
        assert isinstance(probe, tuple) and isinstance(off, tuple)
        if max(abs(i-j) for i,j in zip(probe, off)) > 1:
            failures.append(f'{skin} overflow fill {probe} != {off}')
        ref_profile, qt_profile = shadows(ts), shadows(qt)
        print(skin, 'overflow rest pixel', probe, 'QML / reference shadow', qt_profile, ref_profile)
        # A dark background has little shadow dynamic range. Use the same
        # metric on both: 3/255 absorbs subpixel registration and kernel rounding.
        if max(abs(i-j) for i,j in zip(ref_profile, qt_profile)) > 3:
            failures.append(f'{skin} shadow {qt_profile} != {ref_profile}')
        for col, (label, colour_img, stack_img) in enumerate((('Tauri', ts, ref_stack), ('Qt/QML', qt, stack))):
            x, y = 14 + 440 * col, 12 + 689 * row
            draw.text((x, y), f'{label} / {skin} / colour and overflow', fill='white')
            bg = Image.new('RGBA', (426, 661), backdrop)
            bg.alpha_composite(colour_img, ((bg.width-colour_img.width)//2, 0))
            bg.alpha_composite(stack_img, ((bg.width-stack_img.width)//2, 178))
            sheet.paste(bg.convert('RGB'), (x, y+18))
    sheet.save(a.scratch / f'{a.prefix}-paint-contact.png')
    if failures:
        raise SystemExit('\n'.join(failures))


if __name__ == '__main__':
    main()
