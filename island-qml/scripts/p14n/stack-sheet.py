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
    # QML starts its clock on an animation tick after the snapshot mutation.
    # Fit a single <=2-frame start delay, not per-frame adjustments.
    def score(delay):
        errors = []
        for ms, phase in samples:
            value = eased((ms - delay) / 150.)
            errors.append(abs(phase - (1 - value if outgoing else value)))
        return max(errors)
    delta, lag = min((score(lag), lag) for lag in range(35))
    return dict(frames=len(samples), max_opacity_error=round(delta, 4), offset_ms=lag,
                completed_ms=samples[-1][0], pass_=delta <= .12)


def main():
    arg = argparse.ArgumentParser(description=__doc__)
    arg.add_argument('scratch', type=Path)
    root = arg.parse_args().scratch
    sheet = Image.new('RGB', (904, 1020), '#272932')
    draw = ImageDraw.Draw(sheet)
    motion_ok = True
    for row, (skin, scheme, backdrop) in enumerate((('dark', 'skin', '#000000'), ('latte', 'catppuccin-latte', '#d6d7dc'))):
        qml = root / f'p14n-stack-{skin}'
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
        for tag in ('ENTER', 'EXIT'):
            trace = [json.loads(line) for key, line in events if key == tag]
            result = sample_motion(trace, tag == 'EXIT')
            print(skin, tag, result)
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
