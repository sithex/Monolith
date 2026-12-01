#!/usr/bin/env python3
"""Run the unchanged P14-S and P13-C probes with this lane's socket prefix."""
import argparse
from pathlib import Path
import runpy
import sys

from private_kwin import LaneCompositor, SCRIPTS as scripts, bench, build_recorder


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('probe', choices=('pin', 'ghost'))
    parser.add_argument('--binary', type=Path, required=True)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()

    bench.SharedCompositor = LaneCompositor
    bench.build_recorder = build_recorder
    binary, out = str(args.binary.resolve()), str(args.out.resolve())
    if args.probe == 'pin':
        script = scripts / 'p14s/check-pin.py'
        sys.argv = [str(script), '--app', 'qml', '--binary', binary, '--out', out]
        runpy.run_path(str(script), run_name='__main__')
    else:
        sys.argv = ['bench.py', '--apps', 'qml', '--speeds', '100', '--runs', '10',
                    '--qml-bin', binary, '--out', out]
        bench.main()
        script = scripts / 'p13c/check-close.py'
        sys.argv = [str(script), str(Path(out) / 'results-qml_100.json')]
        runpy.run_path(str(script), run_name='__main__')


if __name__ == '__main__':
    main()
