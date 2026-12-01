#!/usr/bin/env python3
"""Report medians and paired deltas for exactly three completed A/B repeats."""
import argparse
import json
from pathlib import Path
from statistics import median

METRICS = {
    'closed PSS MiB': lambda r: r['closed_pss_mib'],
    'open PSS MiB': lambda r: r['open_pss_mib'],
    'closed CPU %': lambda r: r['closed_cpu_percent'],
    'reopen motion ms': lambda r: r['reopen']['first_geom_ms'],
    'reopen first 95%-ink ms': lambda r: r['reopen']['content95_first_ms'],
    'reopen settled ms': lambda r: max(r['reopen']['size_settle_ms'], r['reopen']['content95_ms']),
    'switch first ms': lambda r: r['switch']['first_ms'],
    'switch settled ms': lambda r: r['switch']['settle_ms'],
    'morph gap variance ms²': lambda r: r['morph_gap_variance_ms2'],
    'close missed refreshes': lambda r: r['close']['morph_missed_slots'],
    'reopen missed refreshes': lambda r: r['reopen']['morph_missed_slots'],
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('out', type=Path, nargs='+')
    args = parser.parse_args()
    for out in args.out:
        runs = [[json.loads((out / f'{label}{i}.json').read_text()) for i in range(1, 4)] for label in 'AB']
        metrics = METRICS.copy()
        if 'art95_ms' in runs[0][0]['reopen']:
            metrics['artwork first 95% ms'] = lambda r: r['reopen']['art95_ms']
            metrics['artwork settled 95% ms'] = lambda r: r['reopen']['art95_settle_ms']
        print(out.name)
        for name, metric in metrics.items():
            a, b = ([metric(r) for r in arm] for arm in runs)
            deltas = ', '.join(f'{y - x:+.2f}' for x, y in zip(a, b))
            print(f'  {name:25s} {median(a):8.2f} → {median(b):8.2f}   [{deltas}]')


if __name__ == '__main__':
    main()
