#!/usr/bin/env python3
"""Compare WebKit CSS boxes and private-KWin Qt item boxes relative to Settings panel.

By default unmatched Settings sections/cards/rows/controls fail. --general is a
smaller regression useful while the bespoke editors are being brought to parity.
"""
import argparse
import json
from pathlib import Path


def load(file):
    data = Path(file).read_text()
    if not data.startswith('{'):
        matches = [line.split('P14M_RECTS ', 1)[1] for line in data.splitlines() if 'P14M_RECTS ' in line]
        assert len(matches) == 1, 'expected one complete private KWin probe result'
        data = matches[0]
    return json.loads(data)


def compare(reference, actual, general=False):
    failures = []
    n_rects = 0
    worst = 0
    pages = ['general'] if general else list(reference)
    assert len(reference) == 8 and set(reference) == set(actual)
    for tab in pages:
        expected, got = reference[tab], actual[tab]
        ox, oy = expected['panel'][:2]

        def rect(path, web, qt):
            nonlocal n_rects, worst
            if web is None or qt is None:
                if web != qt:
                    failures.append(f'{tab}/{path}: missing corresponding box')
                return
            web = [web[0] - ox, web[1] - oy, *web[2:]]
            delta = [round(q - w, 3) for q, w in zip(qt, web, strict=True)]
            err = max(map(abs, delta))
            worst = max(worst, err)
            n_rects += 1
            if err > 1:
                failures.append(f'{tab}/{path}: Δ(x,y,w,h)={delta}')

        cards = dict(got['cards'])
        for name, box in expected['cards']:
            rect(f'card/{name}', box, cards.get(name))
        for key, web in expected['rows'].items():
            qt = got['rows'].get(key)
            if qt is None:
                failures.append(f'{tab}/{key}: missing row')
                continue
            rect(key, web['rect'], qt['rect'])
            rect(f'{key}/label', web['label'], qt['label'])
            for index, (kind, box) in enumerate(web['controls']):
                controls = qt['controls']
                rect(f'{key}/{kind or "output"}', box, controls[index][1] if index < len(controls) else None)
    return failures, n_rects, worst


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('dom')
    parser.add_argument('qml')
    parser.add_argument('--general', action='store_true')
    args = parser.parse_args()
    failures, count, worst = compare(load(args.dom), load(args.qml), args.general)
    for failure in failures:
        print(failure)
    print(f'RECTS {"FAIL" if failures else "PASS"}: {count} paired rects; {len(failures)} mismatches; max matched delta {worst:.3f}px')
    return bool(failures)


if __name__ == '__main__':
    raise SystemExit(main())
