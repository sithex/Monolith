#!/usr/bin/env python3
"""QML-only repeat-capture stability and Latte contrast verification for gate-p9a."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import time

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
SIZE = (1280, 800)
THRESHOLD = 16


def read(path):
    return json.loads(path.read_text())


def dump(path, data):
    path.write_text(json.dumps(data, indent=2, allow_nan=False) + '\n')


def capture_qml(binary, out, plan):
    out.mkdir(parents=True, exist_ok=True)
    for stale in ('meta.json', 'measurements.json', 'fixture-readback.json'):
        (out / stale).unlink(missing_ok=True)
    args = [sys.executable, str(HERE / 'parity-qml.py'), '--bin', str(binary),
            '--out', str(out), '--plan', str(plan)]
    if os.environ.get('MONOLITH_SCRATCH'):
        args += ['--scratch', os.environ['MONOLITH_SCRATCH']]
    result = subprocess.run(args, timeout=310)
    subprocess.run(['findmnt', '/run/user/1000/doc'], check=True)
    if not (out / 'meta.json').is_file():
        raise RuntimeError(f'qml capture produced no metadata (rc={result.returncode}); see {out}')
    meta = read(out / 'meta.json')
    if not (out / 'fixture-readback.json').is_file():
        raise RuntimeError(f'qml did not verify the scratch settings/layout: {out}')
    if result.returncode and not any(v.get('error') for v in meta.values()):
        raise RuntimeError(f'qml capture failed: {result.returncode}; see {out}')
    return meta


def rgb(path, backdrop='#000000'):
    im = Image.open(path).convert('RGBA')
    canvas = Image.new('RGBA', SIZE, backdrop)
    canvas.alpha_composite(im, ((SIZE[0] - im.width) // 2, 0))
    return np.asarray(canvas.convert('RGB'))


def ink_pixels(image, backdrop):
    bg = np.array([int(backdrop[i:i + 2], 16) for i in (1, 3, 5)])
    return np.any(np.abs(image.astype(np.int16) - bg) > 7, axis=2)


def box(image, backdrop='#000000'):
    yy, xx = np.nonzero(ink_pixels(image, backdrop))
    if not len(xx):
        return None
    return [int(xx.min()), int(yy.min()), int(xx.max()) + 1, int(yy.max()) + 1]


def union(a, b):
    if a is None or b is None:
        return a or b or [0, 0, *SIZE]
    return [min(a[0], b[0]), min(a[1], b[1]), max(a[2], b[2]), max(a[3], b[3])]


def compare(left, right, backdrop='#000000'):
    a, b = rgb(left, backdrop), rgb(right, backdrop)
    abox, bbox = box(a, backdrop), box(b, backdrop)
    x, y, r, t = union(abox, bbox)
    a, b = a[y:t, x:r], b[y:t, x:r]
    d = np.abs(a.astype(np.int16) - b)
    return {'mean_abs_rgb': float(d.mean()),
            'pct_over_threshold': float(100 * (d.max(axis=2) > THRESHOLD).mean()),
            'bbox_left': abox, 'bbox_right': bbox, 'roi': [x, y, r, t]}


def luminance(pixels):
    srgb = pixels / 255.0
    return np.where(srgb <= .04045, srgb / 12.92, ((srgb + .055) / 1.055) ** 2.4) @ np.array([.2126, .7152, .0722])


def contrast(directory, sid, meta):
    if not meta.get('notext'):
        return []
    a = np.asarray(Image.open(directory / f'{sid}.png').convert('RGBA')).astype(np.float64)
    b = np.asarray(Image.open(directory / meta['notext']).convert('RGBA')).astype(np.float64)
    if a.shape != b.shape:
        raise ValueError(f'{sid}: mismatched no-text geometry')
    a = a[:, :, :3] * a[:, :, 3:] / 255
    b = b[:, :, :3] * b[:, :, 3:] / 255
    height, width, _ = a.shape
    results = []
    for p in meta.get('probes', []):
        x, y = max(0, int(p['x'])), max(0, int(p['y']))
        r, t = min(width, round(p['x'] + p['w'])), min(height, round(p['y'] + p['h']))
        if r <= x or t <= y:
            continue
        col = p['color'].lstrip('#')
        if len(col) not in (6, 8):
            continue
        ink = np.array([int(col[i:i + 2], 16) for i in (0, 2, 4)])
        opacity = p['opacity'] * (int(col[6:], 16) / 255 if len(col) == 8 else 1)
        bg, fg = b[y:t, x:r], a[y:t, x:r]
        expected = (ink - bg) * opacity
        delta = fg - bg
        proj = np.sum(delta * expected, axis=2) / np.maximum(np.sum(expected ** 2, axis=2), 1)
        residual = np.linalg.norm(delta - expected * proj[:, :, None], axis=2)
        mask = (proj > .65) & (proj < 1.14) & (residual < 6) & (np.linalg.norm(delta, axis=2) > 8)
        if mask.sum() < 4:
            continue
        l1, l2 = luminance(fg[mask]), luminance(bg[mask])
        ratio = (np.maximum(l1, l2) + .05) / (np.minimum(l1, l2) + .05)
        results.append({'text': p['text'], 'x': x, 'y': y, 'px': p['px'], 'color': p['color'],
                        'ratio': round(float(np.quantile(ratio, .9)), 3), 'core_pixels': int(mask.sum())})
    return results


def check_light(directory):
    meta = read(directory / 'meta.json')['settings']
    if meta.get('scheme') != 'catppuccin-latte':
        raise ValueError('light gate requires an actual Latte render')
    probes = {p['text']: p for p in contrast(directory, 'settings', meta)}
    for label in ('Hover delay', 'Time format', 'Window/taskbar preference'):
        if label not in probes:
            raise ValueError(f'missing rendered glyph probe: {label}')
        ratio = probes[label]['ratio']
        print(f'P9A LIGHT {label}: {ratio:.3f}:1', flush=True)
        if ratio < 4.5:
            raise ValueError(f'low rendered contrast: {label}: {ratio:.3f}:1')


def write_plan(path, skin, states):
    dump(path, {'scheme': skin, 'width': 760, 'height': 640, 'backdrop': '#000000',
                'fixtureMs': int(time.time() * 1000), 'measure': False,
                'states': [{'id': sid, 'view': sid} for sid in states]})


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--out', required=True, type=lambda p: Path(p).resolve())
    p.add_argument('--qml-bin', type=lambda p: Path(p).resolve(),
                   default=ROOT / 'island-qml/target/release/monolith-qml-island')
    p.add_argument('--self-test', action='store_true',
                   help='repeat captures of QML compared against itself')
    p.add_argument('--check-light', type=lambda p: Path(p).resolve(),
                   help='check a Latte Settings capture in an output directory')
    args = p.parse_args()
    out = args.out
    out.mkdir(parents=True, exist_ok=True)
    if args.self_test:
        plan = out / 'plan.json'
        write_plan(plan, 'catppuccin-latte', ['settings'])
        dirs = [out / f'qml-{i}' for i in (1, 2)]
        for d in dirs:
            meta = capture_qml(args.qml_bin, d, plan)
            assert 'error' not in meta['settings'], meta['settings']
        stats = compare(*(d / 'settings.png' for d in dirs))
        assert stats['bbox_left'] is not None and stats['bbox_left'] == stats['bbox_right'], stats
        print(f'P9A REPEAT qml MAE={stats["mean_abs_rgb"]:.5f} >16={stats["pct_over_threshold"]:.5f}%', flush=True)
        assert stats['mean_abs_rgb'] < .25 and stats['pct_over_threshold'] < .3, stats
        dump(out / 'self-test.json', {'qml': stats})
    if args.check_light:
        check_light(args.check_light)


if __name__ == '__main__':
    main()
