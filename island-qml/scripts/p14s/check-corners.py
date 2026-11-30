#!/usr/bin/env python3
"""Probe all four rounded corners on presented frames of the anchored shell."""
import argparse
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image


def run_edges(row):
    # Ignore the detached side controls. Only count the foreground segment at x=640.
    center = 640
    if not row[center]:
        return None
    left = np.flatnonzero(~row[:center])
    right = np.flatnonzero(~row[center:])
    return int(left[-1]) + 1, center + int(right[0]) - 1


def probe(path):
    rgb = np.asarray(Image.open(path).convert('RGB'))
    # The flat green backdrop and its soft shadow are >110 green. The painted
    # Mocha body is <110. Keep a threshold margin for its antialiased border.
    body = rgb[:, :, 1] < 110
    col = body[32:720, [615, 640, 665]].sum(axis=1) >= 2
    ys = np.flatnonzero(col)
    if not len(ys):
        return None
    bottom = int(ys[-1]) + 32
    height = bottom + 1
    if height < 110:
        # The external notch fixture overlaps the shoulders; probe the two
        # exposed lower corners of the cubic silhouette here.
        p = max(0, 1 - (height - 32) / 72)
        radius = min(28, height * .34)
        lower_r = radius + (10 - radius) * p
        if height < 47:
            return None  # mostly handed off to fixture / top 32 px obscured
        mid = run_edges(body[bottom - min(28, (height - 32) // 2)])
        if mid is None:
            return None
        near = run_edges(body[bottom - 3])
        if near is None:
            return None
        lower_inset = [near[0] - mid[0], mid[1] - near[1]]
        return dict(width=mid[1] - mid[0] + 1, height=height, bottom=lower_inset,
                    expected_bottom=round(lower_r - math.sqrt(6 * lower_r - 9), 2))
    mid = run_edges(body[bottom - 32])
    lower = run_edges(body[bottom - 3])
    if mid is None or lower is None:
        return None

    def inset(row):
        return [row[0] - mid[0], mid[1] - row[1]]

    result = dict(width=mid[1] - mid[0] + 1, height=height, bottom=inset(lower),
                  expected_bottom=round(28 - math.sqrt(6 * 28 - 9), 2))
    # Find the actual crown outside the fixture, not the fixture's y=0 edge.
    # The QML top can be a few pixels below it on the first growing frame.
    if mid[0] + 30 < 490 and mid[1] - 30 >= 790:
        crown = np.flatnonzero(body[:32, mid[0] + 30] & body[:32, mid[1] - 30])
        upper = run_edges(body[crown[0] + 3]) if len(crown) and crown[0] < 29 else None
        if upper is not None:
            result['top'] = inset(upper)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('capture', type=Path)
    args = parser.parse_args()
    root = args.capture
    actions = json.loads((root / 'actions.json').read_text())
    output = [list(map(int, row.split())) for row in (root / 'output.tsv').read_text().splitlines()]
    records, errors = {}, []
    for action, next_action in zip(actions, actions[1:] + [None]):
        mode = action['mode']
        end = min(action['end'], next_action['sent']) if next_action else action['end']
        rows = []
        for stamp, _, _, _, _, _, _, changed in output:
            if stamp < action['sent'] or stamp > end or not changed:
                continue
            frame = root / 'frames' / f'frame_{stamp}.bmp'
            if not frame.exists():
                raise SystemExit(f'missing presented frame {frame}')
            result = probe(frame)
            if result is None:
                continue
            result.update(ms=(stamp - action['sent']) / 1e6, frame=frame.name)
            rows.append(result)
        records[mode] = rows
        wide = [r for r in rows if r['height'] >= 110]
        morph = [r for r in wide if r['height'] < 610 and 'top' in r]
        narrow = [r for r in rows if r['height'] < 110]
        # The open can traverse the cubic phase within one displayed frame;
        # require a sampled cubic phase on close, and four exposed moving
        # corners on both transitions.
        if len(morph) < 3 or (mode == 'idle' and not narrow):
            errors.append(f'{mode}: insufficient frames through both phases ({len(morph)} round, {len(narrow)} notch)')
        print(f'{mode}: {len(wide)} round + {len(narrow)} notch frames', flush=True)
        for r in rows:
            # Quantization of the box/sample rows plus the antialias threshold
            # shifts measured contours by a few pixels; square corners give 0.
            corners = r.get('top', []) + r['bottom']
            if min(corners) < max(1, r['expected_bottom'] - 6) or max(corners) > r['expected_bottom'] + 6:
                errors.append(f'{mode} {r["ms"]:.1f}ms {r["width"]}x{r["height"]}: '
                              f'insets {corners}, expected about {r["expected_bottom"]:.1f}px')
    (root / 'corner-probes.json').write_text(json.dumps(records, indent=2))
    if errors:
        raise SystemExit('\n'.join(errors))
    print('PASS: rounded silhouette throughout the anchored open and close')


if __name__ == '__main__':
    main()
