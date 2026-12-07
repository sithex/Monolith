#!/usr/bin/env python3
"""Check the audited KWin trials, not an application-side hide/show timer."""
import argparse
import json
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument('results', type=Path, nargs='+')
args = parser.parse_args()
errors = []
for path in args.results:
    trials = json.loads(path.read_text())['trials']
    for key in ('terminal/close/minus', 'settings/close/minus', 'settings/close/esc', 'terminal/close/leave'):
        assert trials[key], f'missing trials: {key}'
        for i, trial in enumerate(trials[key]):
            if trial['content95_first_ms'] != trial['content95_ms']:
                errors.append(f'{path.name} {key} #{i}: departed content reappeared before settle')
            # Detect a remap ghost even when the metric finds no post-settle flash:
            # a closing pill must not grow >6px taller after reaching the last 6px.
            near = False
            final_h = trial['sizes'][1][1]
            for t, _, h, _ in trial['curve']:
                if t >= trial['size_settle_ms']:
                    break
                if near and h > final_h + 12:
                    errors.append(f'{path.name} {key} #{i}: remap silhouette before settle at {t:.1f}ms')
                    break
                near |= h <= final_h + 6
if errors:
    raise SystemExit('\n'.join(errors))
print('PASS: no pre-settle close ghost; first and settled content95 agree in all close trials')
