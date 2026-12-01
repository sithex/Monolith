#!/usr/bin/env python3
"""Compare corresponding stack cards and check recorded QML transition samples."""
import argparse
import json
from pathlib import Path

from PIL import Image, ImageDraw


def eased(fraction):
    # NotificationCards.tsx:146: cubic-bezier(.23, 1, .32, 1).
    fraction = max(0., min(1., fraction))
    a, b = 0., 1.
    for _ in range(32):
        t = (a + b) / 2
        x = 3 * (1 - t)**2 * t * .23 + 3 * (1 - t) * t**2 * .32 + t**3
        if x < fraction:
            a = t
        else:
            b = t
    return 1 - (1 - (a + b) / 2)**3


def sample_motion(samples, outgoing):
    assert len(samples) >= 5, samples
    assert samples[-1][1] == (0 if outgoing else 1), samples
    # Align one time origin to the compositor/browser clock (within two frames).
    # No per-frame shifts or fit of the duration/easing.
    def score(delay):
        errors = []
        for ms, phase, *_ in samples:
            value = eased((ms - delay) / 150.)
            errors.append(abs(phase - (1 - value if outgoing else value)))
        return max(errors)
    delta, lag = min((score(lag), lag) for lag in range(-33, 35))
    y_error = max(abs(y - (-8 * (1-phase))) for _, phase, y, _ in samples)
    s_error = max(abs(scale - (.97 + .03 * phase)) for _, phase, _, scale in samples)
    return dict(frames=len(samples), max_opacity_error=round(delta, 4), offset_ms=lag,
                max_y_error=round(y_error, 4), max_scale_error=round(s_error, 5),
                completed_ms=next(frame[0] for frame in samples if frame[1] == (0 if outgoing else 1)),
                pass_=delta <= .12 and y_error <= 1 and s_error <= .01)


def main():
    arg = argparse.ArgumentParser(description=__doc__)
    arg.add_argument('scratch', type=Path)
    arg.add_argument('--prefix', default='p14n-font')
    opts = arg.parse_args()
    root = opts.scratch
    sheet = Image.new('RGB', (904, 1020), '#272932')
    draw = ImageDraw.Draw(sheet)
    motion_ok = True
    for row, (skin, scheme, backdrop) in enumerate((('dark', 'skin', '#000000'), ('latte', 'catppuccin-latte', '#d6d7dc'))):
        qml = root / f'{opts.prefix}-stack-{skin}'
        ref = root / f'p14n-repaint-{scheme}'
        events = [line.split('P14N_STACK ', 1)[1].split(' ', 1) for line in qml.with_suffix('.log').read_text().splitlines()
                  if 'P14N_STACK ' in line]
        geometry = next(json.loads(content)['rects'] for tag, content in events if tag == 'READY')
        reference = json.loads((ref / 'meta.json').read_text())['stack']
        assert 'error' not in reference, reference.get('error')
        dom = [n['rect'] for n in reference['rects']['[data-testid=notification-toast]']]
        # Both harnesses crop the shell at distinct screen origins. Register the first card.
        assert len(dom) == len(geometry) == 3
        for i, (a, b) in enumerate(zip(geometry, dom)):
            a = [a[0] - geometry[0][0], a[1] - geometry[0][1], *a[2:]]
            b = [b[0] - dom[0][0], b[1] - dom[0][1], *b[2:]]
            delta = max(abs(x - y) for x, y in zip(a, b))
            assert delta <= 2, (skin, i, delta, a, b)
            print(f'{skin} stack card {i + 1}: max delta {delta:.3f}px')
        source = json.loads((root / f'p14n-motion-{scheme}' / 'meta.json').read_text())['notice_motion']
        for tag, name in (('ENTER', 'entry'), ('EXIT', 'exit')):
            trace = [json.loads(line) for key, line in events if key == tag]
            for brand, samples in (('QML', trace), ('Tauri', source[name])):
                result = sample_motion(samples, tag == 'EXIT')
                print(skin, brand, tag, result)
                motion_ok = motion_ok and result['pass_']
        tauri = Image.open(ref / 'stack.png').convert('RGBA')
        if tauri.width > 450:
            x, y, w, h = reference['bbox']
            tauri = tauri.crop((x, y, x + w, y + h))
        for col, (brand, img) in enumerate((('Tauri', tauri), ('Qt/QML', Image.open(qml / 'stack.png').convert('RGBA')))):
            x, y = 16 + 446 * col, 16 + 500 * row
            draw.text((x, y), f'{brand} / {skin} / 3 cards and overflow', fill='white')
            bg = Image.new('RGBA', (426, 473), backdrop)
            bg.alpha_composite(img, ((bg.width - img.width) // 2, 0))
            sheet.paste(bg.convert('RGB'), (x, y + 20))
    out = root / 'p14n-stack-contact.png'
    sheet.save(out)
    print(out)
    if not motion_ok:
        raise SystemExit('Motion samples exceed the opacity-error limit; inspect the per-frame logs')


if __name__ == '__main__':
    main()
