#!/usr/bin/env python3
"""Private-KWin open+close probe for P15-F item 1 (per-frame JSON dedup + geometry parity)."""
import argparse
import json
from pathlib import Path

from private_kwin import LaneCompositor, bench, build_recorder


def parse_perf_lines(log_path):
    rows = []
    for line in log_path.read_text().splitlines():
        if 'P15F_PERF ' in line:
            _, rest = line.split('P15F_PERF ', 1)
            mode_tok, json_str = rest.split(' ', 1)
            rows.append({'mode': mode_tok.split('=', 1)[1], **json.loads(json_str)})
    return rows


def run_probe(binary: Path, out_dir: Path, is_tip: bool):
    out_dir.mkdir(parents=True, exist_ok=True)
    build_recorder()
    comp = LaneCompositor(out_dir, 'json')
    results = {'binary': str(binary), 'is_tip': is_tip, 'open_close': {}}
    try:
        comp.start()
        test_mode = 'p15f-probe' if is_tip else ''
        sess = bench.AppSession(comp, 'qml', binary.resolve(), 100, 'catppuccin-mocha', 'json', test_mode=test_mode)
        sess.start()
        try:
            comp.seat(f'move {bench.PILL_XY[0]} {bench.PILL_XY[1]}')
            sess.after_action(lambda: (comp.seat('press'), comp.seat('release')), 750, 6, 12)
            bench.verify_view_and_mode(sess, 'pinned', 'terminal')
            open_rects = sess.status().get('rectangles') or []
            open_bbox = [
                min(r['x'] for r in open_rects),
                min(r['y'] for r in open_rects),
                max(r['x'] + r['width'] for r in open_rects) - min(r['x'] for r in open_rects),
                max(r['y'] + r['height'] for r in open_rects) - min(r['y'] for r in open_rects),
            ]

            comp.seat(f'move {bench.PARK[0]} {bench.PARK[1]}')
            sess.after_action(lambda: sess.panel('pin 7'), 750, 6, 12)
            bench.verify_view_and_mode(sess, 'idle', 'terminal')
            close_rects = sess.status().get('rectangles') or []
            close_bbox = [
                min(r['x'] for r in close_rects),
                min(r['y'] for r in close_rects),
                max(r['x'] + r['width'] for r in close_rects) - min(r['x'] for r in close_rects),
                max(r['y'] + r['height'] for r in close_rects) - min(r['y'] for r in close_rects),
            ]

            results['open_close'] = {
                'open_bbox': open_bbox,
                'close_bbox': close_bbox,
                'open_rect_count': len(open_rects),
                'close_rect_count': len(close_rects),
            }
            if is_tip:
                rows = parse_perf_lines(sess.log_path)
                results['perf_snapshots'] = rows
                assert len(rows) >= 2, f'expected P15F_PERF snapshots on open+close, got {rows}'
                final = rows[-1]
                # On 281d216 baseline, syncCalls == viewsJsonSerializations == viewsJsonPushes == sideButtonsJsonSerializations == sideButtonsJsonPushes.
                # On tip, views_json is built once at startup (never on open+close ticks), side_buttons_json is skipped on static/empty/frost ticks, and geometryKeyStringFormats == 0.
                assert final['geometryKeyStringFormats'] == 0, final
                assert final['viewsJsonSerializations'] <= 2, f"views_json rebuilt during morph: {final}"
                assert final['viewsJsonPushes'] <= 2, f"views_json pushed during morph: {final}"
                assert final['actionJsonSerializations'] <= 10, f"action_json rebuilt during morph: {final}"
                assert final['sideButtonsJsonSerializations'] < final['syncCalls'], f"side_buttons_json not deduped: {final}"
                assert final['sideButtonsJsonPushes'] < final['syncCalls'], f"side_buttons_json pushes not deduped: {final}"
        finally:
            sess.stop()
    finally:
        comp.stop()

    (out_dir / 'results.json').write_text(json.dumps(results, indent=2))
    print(json.dumps(results, indent=2))
    return results


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--binary', type=Path, required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--tip', action='store_true')
    args = ap.parse_args()
    run_probe(args.binary, args.out, is_tip=args.tip)


if __name__ == '__main__':
    main()
