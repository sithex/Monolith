#!/usr/bin/env python3
"""Diagnostic ONLY: dump presented output on wallpaper. Do not use PNG I/O runs for latency."""
import argparse
import bisect
import os
from pathlib import Path
import signal
from PIL import Image, ImageDraw
import bench

p = argparse.ArgumentParser()
p.add_argument('out', type=Path)
p.add_argument('wallpaper', type=Path)
a = p.parse_args()
assert a.wallpaper.is_file()
bench.check_portal_mount()
bench.GREEN_QML = bench.GREEN_QML.replace('    Rectangle', '    Image { anchors.fill: parent; fillMode: Image.PreserveAspectCrop; source: "' + a.wallpaper.resolve().as_uri() + '" }\n    Rectangle')
dumps = a.out / 'p13h-frames'  # existing dump probe safety check
comp = bench.SharedCompositor(a.out, 'strips', dumps)
rows = []
try:
    comp.start()
    for scheme in ('skin', 'catppuccin-latte'):
        for app, binary in [('tauri', bench.WT / 'island-tauri/src-tauri/target/release/hermes-island'), ('qml', bench.QML_DIR / 'target/release/monolith-qml-island')]:
            sess = bench.AppSession(comp, app, binary, 100, scheme, app + scheme)
            try:
                sess.start()
                for view in ('terminal', 'settings'):
                    if view == 'settings':
                        bench.switch_to_settings(sess)
                    for direction in ('open', 'close'):
                        t0 = bench.now_ns()
                        sess.after_action(lambda: sess.panel('pin 7'), 900, 6, 15)
                        bench.verify_view_and_mode(sess, 'pinned' if direction == 'open' else 'idle', view)
                        frames = sorted(int(f.stem.split('_')[1]) for f in dumps.glob('frame_*.png'))
                        row = Image.new('RGB', (7 * 180, 149), '#23252a')
                        draw = ImageDraw.Draw(row)
                        # Saving full wallpaper PNGs synchronously is expensive. Show
                        # actual observed frames across the transition, not seven copies
                        # of the pre-input pose when the diagnostic recorder falls behind.
                        start = max(0, bisect.bisect_left(frames, t0) - 1)
                        for i in range(7):
                            n = start + round((len(frames) - 1 - start) * i / 6)
                            ms = round(max(0, frames[n] - t0) / 1000000)
                            frame = dumps / f'frame_{frames[n]}.png'
                            def complete_png():
                                with frame.open('rb') as f:
                                    f.seek(-8, os.SEEK_END)
                                    return f.read(4) == b'IEND'
                            bench.wait_for('complete output PNG', complete_png)
                            with Image.open(frame) as im:
                                row.paste(im.crop((215, 0, 1065, 665)).resize((180, 127), Image.Resampling.LANCZOS), (i * 180, 22))
                            draw.text((i * 180 + 2, 5), f'{app} {view} {direction} {ms}ms', fill='white')
                        rows.append(row)
                        row.save(a.out / f'{app}-{scheme}-{view}-{direction}.png')
            finally:
                # Wallpaper deliberately invalidates green-mask width=0 exit witness.
                if sess.proc and sess.proc.poll() is None:
                    os.killpg(sess.proc.pid, signal.SIGTERM)
                    sess.proc.wait(10)
                if sess.log_handle:
                    sess.log_handle.close()
finally:
    comp.stop()
    bench.check_portal_mount()
for i, name in enumerate(('dark', 'latte')):
    sheet = Image.new('RGB', (1260, 149 * 8))
    for j, row in enumerate(rows[i * 8:i * 8 + 8]):
        sheet.paste(row, (0, 149 * j))
    sheet.save(a.out / f'{name}.png')
