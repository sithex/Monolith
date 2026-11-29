"""Fail closed on lost screen cells, wrong focus reports, or reopen accumulation."""
import json
from pathlib import Path
import sys

from PIL import Image, ImageChops




def check(run):
    log = (run / 'app.log').read_text(errors='replace').splitlines()
    caps = [json.loads(line.split('P13T_CAPTURE ', 1)[1]) for line in log if 'P13T_CAPTURE ' in line]
    hidden = [json.loads(line.split('P13T_HIDDEN_MODEL ', 1)[1]) for line in log if 'P13T_HIDDEN_MODEL ' in line]
    done = any('QML_TEST_DONE ok=true' in line for line in log)
    print('captures', len(caps), 'test done', done)
    if not done or len(caps) != 10:
        return False

    events = (run / 'home/p13t-pty.log').read_text().splitlines()
    first = caps[0]
    hidden_ok = hidden == [row_text(1, first['cols'], first['rows']).rstrip()]
    # Starts focused; every subsequent close/open must provide exactly one blur/focus.
    focus = [event.split()[0] for event in events if event.startswith('focus-')]
    focus_ok = focus == ['focus-in'] + ['focus-out', 'focus-in'] * 9
    # A real initial fit may resize the PTY; no reopen-driven WINCH/redraw is allowed.
    wins = [event for event in events if event.startswith('winch')]
    winch_ok = len(wins) <= first['resizes'] and not any(
        event.startswith('winch') for event in events[events.index('repeat-alt') + 1:])
    print('retained hidden model', hidden_ok, 'focus reports', focus, 'WINCH', wins)
    ok = hidden_ok and focus_ok and winch_ok
    refs = {}
    for cap in caps:
        cols, rows = cap['cols'], cap['rows']
        expected = [row_text(row, cols, rows).rstrip() for row in range(rows)]
        actual = [line.rstrip() for line in cap['lines']]
        # The first cell on the bottom row is the only varying digit.
        model_ok = len(actual) == rows and actual[:-1] == expected[:-1] \
            and bool(actual[-1]) and actual[-1][0] in '0123456789' and actual[-1][1:] == expected[-1][1:]
        same_session = (cap['pid'], cols, rows, cap['snapshots'], cap['resizes']) == (
            first['pid'], first['cols'], first['rows'], 1, first['resizes'])
        ink_missing, im = pixels(run, cap, expected)
        ref = refs.setdefault(cap['scheme'], im)
        diff = ImageChops.difference(im, ref).getbbox() if im.size == ref.size else 'grid moved'
        good = model_ok and same_session and not ink_missing and diff is None
        print(f"capture {cap['n']:2} {cap['scheme']:17} {cols}x{rows} "
              f"PSS {cap['pss'] / 1024:.1f} MiB model {model_ok} missing glyphs {ink_missing} "
              f"pixel diff bounding box {diff} {'ok' if good else 'BAD'}")
        ok &= good
    growth = (max(cap['pss'] for cap in caps[3:]) - caps[2]['pss']) / 1024
    print(f'PSS growth from capture 3 to subsequent peak: {growth:.1f} MiB')
    return ok and set(refs) == {'skin', 'catppuccin-latte'} and all(c['pss'] > 0 for c in caps) and growth <= 4


def pixels(run, cap, expected):
    x, y = round(cap['x']), round(cap['y'])
    cw, ch = cap['cw'], cap['ch']
    cols, rows = cap['cols'], cap['rows']
    im = Image.open(run / 'shots' / cap['file']).convert('RGB')
    im = im.crop((x, y, x + cols * cw, y + rows * ch))
    missing = 0
    for row, line in enumerate(expected):
        for col, char in enumerate(line):
            if char == ' ' or (row == rows - 1 and col == 0):
                continue
            cell = im.crop((col * cw, row * ch, (col + 1) * cw, (row + 1) * ch))
            histogram = cell.getcolors(cw * ch)
            bg = max(histogram)[1]
            ink = sum(n for n, px in histogram if sum(abs(a - b) for a, b in zip(px, bg)) > 30)
            missing += ink < 2
    # Mask one cell in both pixel references; compare the remaining image byte-for-byte.
    im.paste((0, 0, 0), (0, (rows - 1) * ch, cw, rows * ch))
    return missing, im


if __name__ == '__main__':
    import importlib.util

    spec = importlib.util.spec_from_file_location('fixture', Path(__file__).with_name('p13t-fixture.py'))
    fixture = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(fixture)
    row_text = fixture.row_text
    ok = check(Path(sys.argv[1]))
    print('P13T_RESULT', 'PASS' if ok else 'FAIL')
    sys.exit(0 if ok else 1)
