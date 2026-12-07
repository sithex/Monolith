#!/usr/bin/env python3
"""Private-KWin persistent-seat probe for P15-F item 3 (ViewPager drag/swipe)."""
import argparse
import json
from pathlib import Path
import time

from private_kwin import LaneCompositor, bench, build_recorder


def drag_steps(comp, x0, y0, x1, y1, steps=20, step_delay=0.015):
    comp.seat(f'move {x0} {y0}')
    comp.seat('press')
    for i in range(1, steps + 1):
        x = int(round(x0 + (x1 - x0) * i / steps))
        y = int(round(y0 + (y1 - y0) * i / steps))
        time.sleep(step_delay)
        comp.seat(f'move {x} {y}')
    time.sleep(step_delay)
    comp.seat('release')


def click_at(comp, x, y):
    comp.seat(f'move {x} {y}')
    comp.seat('press')
    time.sleep(0.02)
    comp.seat('release')


def parse_offsets_since(log_path, start_pos):
    text = log_path.read_text()[start_pos:]
    offsets = []
    for line in text.splitlines():
        if 'P15F_OFFSET ' in line:
            offsets.append(float(line.split('P15F_OFFSET ', 1)[1].strip()))
    return offsets


def status_bbox_height(st):
    rects = st.get('rectangles') or []
    if not rects:
        return 0
    min_y = min(r['y'] for r in rects)
    max_y = max(r['y'] + r['height'] for r in rects)
    return max_y - min_y


def open_on_settings(sess):
    comp = sess.comp
    # Click pill to open terminal
    comp.seat(f'move {bench.PILL_XY[0]} {bench.PILL_XY[1]}')
    sess.after_action(lambda: (comp.seat('press'), comp.seat('release')), 700, 6, 12)
    bench.verify_view_and_mode(sess, 'pinned', 'terminal')
    # Click right side button slot 0 -> settings (width=760 centered on 1280 => left=260, right=1020)
    sx, sy = 260 + 760 + 10 + 20, 8 + 20
    comp.seat(f'move {sx} {sy}')
    sess.after_action(lambda: (comp.seat('press'), comp.seat('release')), 750, 6, 12)
    bench.verify_view_and_mode(sess, 'pinned', 'settings')


def run_probe(binary: Path, out_dir: Path, expect_pass: bool):
    out_dir.mkdir(parents=True, exist_ok=True)
    build_recorder()

    orig_settings_fixture = bench.settings_fixture
    def swipe_settings_fixture(speed):
        s = orig_settings_fixture(speed)
        s['swipeNavigation'] = True
        s['hardwareMonitor'] = True
        return s

    bench.settings_fixture = swipe_settings_fixture
    comp = LaneCompositor(out_dir, 'swipe')
    results = {'binary': str(binary), 'expect_pass': expect_pass, 'checks': {}}
    try:
        comp.start()
        test_mode = 'p15f-probe' if expect_pass else ''
        sess = bench.AppSession(comp, 'qml', binary.resolve(), 100, 'catppuccin-mocha', 'swipe', test_mode=test_mode)
        sess.start()
        try:
            open_on_settings(sess)

            # 1. Swipe right on Settings body (non-interactive label/card gap area: x=480..740, y=195)
            mark = len(sess.log_path.read_text())
            sess.after_action(lambda: drag_steps(comp, 480, 195, 740, 195, steps=20), 650, 6, 12)
            st1 = sess.status()
            offs1 = parse_offsets_since(sess.log_path, mark)
            results['checks']['settings_to_ai'] = {
                'view_after': st1.get('view'),
                'offset_count': len(offs1),
                'offsets_sample': offs1[:5] + offs1[-3:] if len(offs1) > 8 else offs1,
            }
            if expect_pass:
                assert st1.get('view') == 'ai', f"expected settings -> ai, got {st1}"
                nonzero1 = [v for v in offs1 if abs(v) > 0.5]
                assert len(nonzero1) >= 18, f"dropped drag steps on settings->ai: {offs1}"
                assert all(nonzero1[i] <= nonzero1[i + 1] + 0.01 for i in range(len(nonzero1) - 1)), f"non-monotonic offsets: {nonzero1}"
                assert abs(offs1[-1]) < 0.01, f"offset did not reset on release: {offs1}"
            else:
                assert st1.get('view') != 'ai', f"expected baseline to drop drag, got {st1}"
                return results

            # 2. Swipe right on AI Stats body -> Monitor
            mark = len(sess.log_path.read_text())
            sess.after_action(lambda: drag_steps(comp, 460, 220, 760, 220, steps=20), 650, 6, 12)
            st2 = sess.status()
            offs2 = parse_offsets_since(sess.log_path, mark)
            nonzero2 = [v for v in offs2 if abs(v) > 0.5]
            results['checks']['ai_to_monitor'] = {
                'view_after': st2.get('view'),
                'nonzero_steps': len(nonzero2),
            }
            assert st2.get('view') == 'monitor', f"expected ai -> monitor, got {st2}"
            assert len(nonzero2) >= 18, f"dropped drag steps on ai->monitor: {offs2}"

            # 3. Swipe right on Monitor body -> Terminal
            mark = len(sess.log_path.read_text())
            sess.after_action(lambda: drag_steps(comp, 460, 220, 760, 220, steps=20), 650, 6, 12)
            st3 = sess.status()
            offs3 = parse_offsets_since(sess.log_path, mark)
            nonzero3 = [v for v in offs3 if abs(v) > 0.5]
            results['checks']['monitor_to_terminal'] = {
                'view_after': st3.get('view'),
                'nonzero_steps': len(nonzero3),
            }
            assert st3.get('view') == 'terminal', f"expected monitor -> terminal, got {st3}"
            assert len(nonzero3) >= 18, f"dropped drag steps on monitor->terminal: {offs3}"

            # 4. Interactive-start filtering on TerminalDisplay: dragging left across terminal must NOT swipe
            mark = len(sess.log_path.read_text())
            drag_steps(comp, 740, 250, 440, 250, steps=18)
            time.sleep(0.25)
            st4 = sess.status()
            offs4 = parse_offsets_since(sess.log_path, mark)
            results['checks']['terminal_blocked'] = {
                'view_after': st4.get('view'),
                'offset_count': len(offs4),
            }
            assert st4.get('view') == 'terminal', f"terminal drag must be blocked, got {st4}"
            assert len(offs4) == 0, f"terminal drag leaked offsets: {offs4}"

            # 5. Switch back to Settings via side button
            sx, sy = 260 + 760 + 10 + 20, 8 + 20
            comp.seat(f'move {sx} {sy}')
            sess.after_action(lambda: (comp.seat('press'), comp.seat('release')), 750, 6, 12)
            bench.verify_view_and_mode(sess, 'pinned', 'settings')

            # Click "Appearance" in Settings left rail (x=330, y=193)
            sess.after_action(lambda: click_at(comp, 330, 193), 400, 6, 12)

            # Drag horizontally starting on an interactive SchemePicker card row (x=480, y=220) -> must NOT swipe!
            mark = len(sess.log_path.read_text())
            drag_steps(comp, 480, 220, 740, 220, steps=15)
            time.sleep(0.2)
            st5a = sess.status()
            offs5a = parse_offsets_since(sess.log_path, mark)
            results['checks']['scheme_row_blocked'] = {
                'view_after': st5a.get('view'),
                'offset_count': len(offs5a),
            }
            assert st5a.get('view') == 'settings', f"drag on SchemePicker row must not swipe: {st5a}"
            assert len(offs5a) == 0, f"SchemePicker drag leaked offsets: {offs5a}"

            # Vertical scroll on Settings contentScroll does NOT swipe:
            mark = len(sess.log_path.read_text())
            drag_steps(comp, 500, 350, 500, 210, steps=15)
            time.sleep(0.2)
            st5 = sess.status()
            offs5 = parse_offsets_since(sess.log_path, mark)
            results['checks']['vertical_scroll_not_swiped'] = {
                'view_after': st5.get('view'),
                'offset_count': len(offs5),
            }
            assert st5.get('view') == 'settings', f"vertical scroll swiped view: {st5}"
            assert len(offs5) == 0, f"vertical scroll produced horizontal offsets: {offs5}"

            # Click "General" in Settings left rail (x=330, y=155) to reset scroll, then swipe -> ai -> monitor
            sess.after_action(lambda: click_at(comp, 330, 155), 400, 6, 12)
            sess.after_action(lambda: drag_steps(comp, 480, 195, 740, 195, steps=20), 650, 6, 12)
            assert sess.status().get('view') == 'ai', f"expected settings -> ai from General, got {sess.status()}"
            sess.after_action(lambda: drag_steps(comp, 480, 195, 740, 195, steps=20), 650, 6, 12)
            assert sess.status().get('view') == 'monitor', f"expected ai -> monitor, got {sess.status()}"

            # 6. On Monitor, drag horizontally starting ON the "Overview" tab button (x=310, y=98) -> must NOT swipe!
            h_before = status_bbox_height(sess.status())
            mark = len(sess.log_path.read_text())
            drag_steps(comp, 310, 98, 560, 98, steps=15)
            time.sleep(0.2)
            st6 = sess.status()
            offs6 = parse_offsets_since(sess.log_path, mark)
            results['checks']['button_drag_blocked'] = {
                'view_after': st6.get('view'),
                'offset_count': len(offs6),
            }
            assert st6.get('view') == 'monitor', f"drag on button must not swipe: {st6}"
            assert len(offs6) == 0, f"drag on button leaked offsets: {offs6}"

            # 7. Inner button click still works: click "Processes" tab button (x=390, y=98) and back to "Overview" (x=310, y=98)
            sess.after_action(lambda: click_at(comp, 390, 98), 650, 6, 12)
            st7 = sess.status()
            h_proc = status_bbox_height(st7)
            assert st7.get('view') == 'monitor'
            assert h_proc != h_before and abs(h_proc - h_before) >= 50, f"expected Processes tab click to change height ({h_before} -> {h_proc})"
            sess.after_action(lambda: click_at(comp, 310, 98), 650, 6, 12)
            st8 = sess.status()
            h_back = status_bbox_height(st8)
            results['checks']['inner_button_click'] = {
                'view_after': st8.get('view'),
                'height_overview': h_before,
                'height_processes': h_proc,
                'height_back_overview': h_back,
            }
            assert st8.get('view') == 'monitor'
            assert abs(h_back - h_before) <= 2, f"expected Overview tab click to restore height ({h_before} -> {h_back})"
        finally:
            sess.stop()
    finally:
        bench.settings_fixture = orig_settings_fixture
        comp.stop()

    (out_dir / 'results.json').write_text(json.dumps(results, indent=2))
    print(json.dumps(results, indent=2))
    return results


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--binary', type=Path, required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--expect', choices=('pass', 'fail'), default='pass')
    args = ap.parse_args()
    run_probe(args.binary, args.out, expect_pass=(args.expect == 'pass'))


if __name__ == '__main__':
    main()
