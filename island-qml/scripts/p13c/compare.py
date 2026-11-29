#!/usr/bin/env python3
"""Render the controller's audited pre-fix matrices alongside one QML after-matrix."""
import argparse
import json
from pathlib import Path

p = argparse.ArgumentParser()
p.add_argument('baseline', type=Path, help='parent of matrix_100 and matrix_125')
p.add_argument('after', type=Path)
a = p.parse_args()
print('Times in ms, median/p90, 10 trials per row. Drops = missed refresh slots during the geometry phase (sum). First95 and stable95 measure clipped content contrast, not PTY attach or opacity.')
for speed in (100, 125):
    base = a.baseline / f'matrix_{speed}'
    r = base / 'results_rescored.json'
    print(f'\n### Speed {speed}\n\n|Cell|Build|First|Geom first|Size90|First95|Stable95|W90−geom|H90−geom|Drops|\n|---|---|---:|---:|---:|---:|---:|---:|---:|---:|')
    summaries = {}
    for label, app, root in [('Tauri', 'tauri', base), ('QML before', 'qml', base), ('QML after', 'qml', a.after)]:
        key = f'{app}_{speed}'
        data = json.loads(r.read_text())['sessions'][key] if root == base and r.exists() else json.loads((root / f'results-{key}.json').read_text())
        summaries[label] = data['summary']
    for cell in summaries['Tauri']:
        for label, summary in summaries.items():
            x = summary[cell]
            assert x['n'] == 10
            cols = [f"{x[k]['median']:.1f}/{x[k]['p90']:.1f}" for k in ('first_ms', 'first_geom_ms', 'size90_ms', 'content95_first_ms', 'content95_ms', 'w_curve_ms', 'h_curve_ms')]
            print('|' + '|'.join([cell, label, *cols, str(x['morph_missed_slots'])]) + '|')
