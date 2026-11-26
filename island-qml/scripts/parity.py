#!/usr/bin/env python3
"""Run the isolated Monolith parity captures, or compare saved captures (Pillow + NumPy)."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time

import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
GROUPS = {
    'A': 'launcher music notifications palette timer scratchpad clipboard mixer brightness downloads shelf controls autoclicker'.split(),
    'B': 'settings layout-editor schemes calendar quickInfo voice'.split(),
    'C': 'monitor processes updates ai agents claude-code error'.split(),
    'S': 'pill hover morph side-buttons topline'.split(),
    'T': ['terminal'],
}
ALIASES = {'palette': 'launcher', 'layout-editor': 'settings', 'schemes': 'settings',
           'voice': 'terminal', 'processes': 'monitor', 'claude-code': 'agents',
           'error': 'settings', 'side-buttons': 'launcher', 'topline': 'launcher'}
SKINS = ('skin', 'catppuccin-latte')
# Comparable pixels are not enough when a fixture or substate differs.
NON_MATCHING = {
    'agents': 'Tauri reads agent chips; QML still shows the loading state',
    'palette': 'the palette is open over different underlying views',
    'clipboard': 'history is disabled; a common populated list is unverified',
    'claude-code': 'common live session not verified',
    'calendar': 'calendar contents and selected substate not verified',
    'layout-editor': 'editor draft/scroll state not verified',
    'schemes': 'same skin, but picker scroll state not verified',
}
TIMES = (0, 80, 160, 240, 400, 600)
SIZE = (1280, 800)
THRESHOLD = 16


def read(path):
    return json.loads(path.read_text())


def dump(path, data):
    path.write_text(json.dumps(data, indent=2, allow_nan=False) + '\n')


def saved_backdrop(base):
    plan = base / 'plan.json'
    return read(plan).get('backdrop', '#000000') if plan.exists() else '#000000'


def capture(app, binary, out, plan, idle=5):
    out.mkdir(parents=True, exist_ok=True)
    for stale in ('meta.json', 'measurements.json', 'fixture-readback.json'):
        (out / stale).unlink(missing_ok=True)
    args = [sys.executable, str(HERE / f'parity-{app}.py'), '--bin', str(binary),
            '--out', str(out), '--plan', str(plan)]
    if app == 'tauri':
        args += ['--idle-seconds', str(idle)]
    elif os.environ.get('MONOLITH_SCRATCH'):
        args += ['--scratch', os.environ['MONOLITH_SCRATCH']]
    result = subprocess.run(args, timeout=310)
    subprocess.run(['findmnt', '/run/user/1000/doc'], check=True)
    if not (out / 'meta.json').is_file():
        raise RuntimeError(f'{app} capture produced no metadata (rc={result.returncode}); see {out}')
    meta = read(out / 'meta.json')
    if not (out / 'fixture-readback.json').is_file():
        raise RuntimeError(f'{app} did not verify the scratch settings/layout: {out}')
    if result.returncode and not any(v.get('error') for v in meta.values()):
        raise RuntimeError(f'{app} capture failed: {result.returncode}; see {out}')
    return meta


def rgb(path, backdrop='#000000'):
    im = Image.open(path).convert('RGBA')
    # QML's window is narrower than its private output. Keep output-centred
    # coordinates; do not rescale or independently centre the island crops.
    canvas = Image.new('RGBA', SIZE, backdrop)
    canvas.alpha_composite(im, ((SIZE[0] - im.width) // 2, 0))
    return np.asarray(canvas.convert('RGB'))


def ink_pixels(image, backdrop):
    rgb = np.array([int(backdrop[i:i+2], 16) for i in (1, 3, 5)])
    return np.any(np.abs(image.astype(np.int16) - rgb) > 7, axis=2)


def box(image, backdrop='#000000'):
    yy, xx = np.nonzero(ink_pixels(image, backdrop))
    if not len(xx):
        return None
    return [int(xx.min()), int(yy.min()), int(xx.max()) + 1, int(yy.max()) + 1]


def union(a, b):
    if a is None or b is None:
        return a or b or [0, 0, *SIZE]
    return [min(a[0], b[0]), min(a[1], b[1]), max(a[2], b[2]), max(a[3], b[3])]


def compare(left, right, backdrop='#000000'):
    a, b = rgb(left, backdrop), rgb(right, backdrop)
    abox, bbox = box(a, backdrop), box(b, backdrop)
    x, y, r, t = union(abox, bbox)
    a, b = a[y:t, x:r], b[y:t, x:r]
    d = np.abs(a.astype(np.int16) - b)
    return {'mean_abs_rgb': float(d.mean()), 'pct_over_threshold': float(100 * (d.max(axis=2) > THRESHOLD).mean()),
            'bbox_left': abox, 'bbox_right': bbox, 'roi': [x, y, r, t]}, a, b, d


def pair_image(a, b, names, size=760):
    ims = [Image.fromarray(x) for x in (a, b)]
    for im in ims:
        im.thumbnail((size, size))
    w, h = ims[0].size
    out = Image.new('RGB', (2 * w + 8, h + 25), '#202126')
    draw = ImageDraw.Draw(out)
    for i, (name, im) in enumerate(zip(names, ims)):
        x = i * (w + 8)
        draw.text((x + 4, 4), name, fill='white')
        out.paste(im, (x, 25))
    return out


def frame_meta(meta, key):
    if key in meta:
        return meta[key]
    direction, ms = key.split('-')
    frames = meta.get('morph', {}).get(direction, {})
    return frames.get(str(int(ms)), frames.get(ms, {'error': 'frame absent'}))


def report(out, groups, skins, names=('Tauri', 'QML')):
    rows, sizes = [], {}
    for skin in skins:
        base = out / skin
        backdrop = saved_backdrop(base)
        dirs = [base / 'tauri', base / 'qml']
        ma, mb = [read(d / 'meta.json') for d in dirs]
        sizes[skin] = {name: read(d / 'measurements.json') for name, d in zip(names, dirs)}
        for group in groups:
            for sid in GROUPS[group]:
                keys = [f'{d}-{t:03d}' for d in ('open', 'close') for t in TIMES] if sid == 'morph' else [sid]
                for key in keys:
                    row = {'group': group, 'skin': skin, 'state': key}
                    rows.append(row)
                    metas = [frame_meta(m, key) if sid == 'morph' else m.get(key, {'error': 'state absent'})
                             for m in (ma, mb)]
                    paths = [d / f'{key}.png' for d in dirs]
                    row['capture'] = [{k: v for k, v in m.items() if k not in ('probes',)} for m in metas]
                    if any('error' in m for m in metas) or not all(p.is_file() for p in paths):
                        row['status'] = 'EXCLUDED'
                        row['unverified'] = '; '.join(f'{n}: {m.get("error", "missing image")}' for n, p, m in zip(names, paths, metas)
                                                      if 'error' in m or not p.is_file())
                        continue
                    metric, a, b, d = compare(*paths, backdrop=backdrop)
                    if any(m.get('blank') for m in metas) or not metric['bbox_left'] or not metric['bbox_right']:
                        row.update(status='EXCLUDED', unverified='empty or opaque X11 backing tile at grab time')
                        continue
                    xa, ya, xb, yb = metric['bbox_left']
                    ox, oy, *_ = metric['roi']
                    ink = ink_pixels(a[ya-oy:yb-oy, xa-ox:xb-ox], backdrop)
                    panel = metas[0].get('bbox')
                    if (ink.mean() < .28 or
                            (key in ('monitor', 'quickInfo') and panel and panel[2] > 2 * (xb - xa))):
                        row.update(status='EXCLUDED', unverified='Tauri X11 grab only painted a fragment of the panel')
                        continue
                    if 'Malformed app snapshot' in (metas[0].get('content') or ''):
                        row.update(status='EXCLUDED', unverified='Tauri rejected the synthetic app snapshot')
                        continue
                    row.update(metric)
                    row['status'] = 'UNVERIFIED' if sid in NON_MATCHING else 'COMPARED'
                    if sid in NON_MATCHING:
                        row['unverified'] = NON_MATCHING[sid]
                    # Baselines are only comparable when both tools identify the same text run.
                    off_a, off_b = (m.get('baseline') for m in metas)
                    row['baseline_offset_px'] = off_b - off_a if (off_a is not None and off_b is not None
                        and metas[0].get('baseline_text') == metas[1].get('baseline_text') is not None) else None
                    dest = out / 'diffs' / group / skin
                    dest.mkdir(parents=True, exist_ok=True)
                    pair = dest / f'{key}-pair.png'
                    diff = dest / f'{key}-diff.png'
                    pair_image(a, b, names).save(pair)
                    Image.fromarray((d * 4).clip(0, 255).astype(np.uint8)).save(diff)
                    row.update(pair=str(pair.relative_to(out)), diff=str(diff.relative_to(out)))
    rows.sort(key=lambda r: (r['group'], {'COMPARED': 0, 'UNVERIFIED': 1, 'EXCLUDED': 2}[r['status']],
                             -r.get('mean_abs_rgb', -1), r['state'], r['skin']))
    dump(out / 'summary.json', {'schema': 1, 'threshold': THRESHOLD, 'rows': rows, 'measurements': sizes})
    md = ['# Monolith P9 parity', '', 'Unscaled RGB comparisons, centred on the output.',
          'Backdrops: ' + ', '.join(f'{skin}: {saved_backdrop(out / skin)}' for skin in skins) + '.',
          'ROI = union of visible pixels; bbox = [left, top, right, bottom), in output pixels.',
          f'MAE is on 0–255 RGB; threshold uses max channel > {THRESHOLD}. Diff image amplified 4×.',
          'Null baseline offset means there was no verified like-for-like text run.', '',
          '## SHARED findings / controls', '',
          '- Dark shell glass ramps through the body instead of ending at the 146 px Tauri lip.',
          '- Auto-fit, content insets, side buttons and topline affect the shell-wide dimensions.',
          '- Morph epochs and backends differ: Tauri Xvfb grabs use wall time; QML morph stills step its spring. See actual times in JSON.',
          '- Xvfb and private KWin frame callbacks are not presentation times; CPU/PSS are diagnostic, not a same-compositor benchmark.',
          '- Fixture data is injected into the isolated front ends; identical backend readbacks are saved separately. ',
          '- Rows marked EXCLUDED never contribute MAE. Metrics on other rows are image differences, not parity scores.', '']
    for group in groups:
        md += [f'## Group {group}', '', '| State | Skin | MAE | % > 16 | Status | Images / caveat |', '|---|---|---:|---:|---|---|']
        for r in filter(lambda r: r['group'] == group, rows):
            # An intentional per-view fit can legitimately differ at identical nominal size.
            # Keep the panel sizes in metadata and don't rescale them.
            links = f"[pair]({r['pair']}) [diff]({r['diff']})" if 'pair' in r else ''
            metrics = f"{r['mean_abs_rgb']:.3f} | {r['pct_over_threshold']:.2f}" if 'mean_abs_rgb' in r else '— | —'
            md.append(f"| {r['state']} | {r['skin']} | {metrics} | {r['status']} | {links} {r.get('unverified', '').replace('|', '/')} |")
        md.append('')
    (out / 'summary.md').write_text('\n'.join(md) + '\n')
    print(f'PARITY {len(rows)} rows; {sum(r["status"] == "EXCLUDED" for r in rows)} excluded; '
          f'{sum(r["status"] == "UNVERIFIED" for r in rows)} unverified; report: {out / "summary.md"}', flush=True)
    return rows


def luminance(pixels):
    srgb = pixels / 255.0
    return np.where(srgb <= .04045, srgb / 12.92, ((srgb + .055) / 1.055) ** 2.4) @ np.array([.2126, .7152, .0722])


def contrast(directory, sid, meta):
    if not meta.get('notext'):
        return []
    a = np.asarray(Image.open(directory / f'{sid}.png').convert('RGBA')).astype(np.float64)
    b = np.asarray(Image.open(directory / meta['notext']).convert('RGBA')).astype(np.float64)
    if a.shape != b.shape:
        raise ValueError(f'{sid}: mismatched no-text geometry')
    a = a[:, :, :3] * a[:, :, 3:] / 255
    b = b[:, :, :3] * b[:, :, 3:] / 255
    height, width, _ = a.shape
    results = []
    for p in meta.get('probes', []):
        x, y = max(0, int(p['x'])), max(0, int(p['y']))
        r, t = min(width, round(p['x'] + p['w'])), min(height, round(p['y'] + p['h']))
        if r <= x or t <= y:
            continue
        col = p['color'].lstrip('#')
        if len(col) not in (6, 8):
            continue
        ink = np.array([int(col[i:i + 2], 16) for i in (0, 2, 4)])
        opacity = p['opacity'] * (int(col[6:], 16) / 255 if len(col) == 8 else 1)
        bg, fg = b[y:t, x:r], a[y:t, x:r]
        expected = (ink - bg) * opacity
        delta = fg - bg
        proj = np.sum(delta * expected, axis=2) / np.maximum(np.sum(expected ** 2, axis=2), 1)
        residual = np.linalg.norm(delta - expected * proj[:, :, None], axis=2)
        mask = (proj > .65) & (proj < 1.14) & (residual < 6) & (np.linalg.norm(delta, axis=2) > 8)
        if mask.sum() < 4:
            continue  # clipped, icon/native glyph, or no confidently attributable glyph core
        l1, l2 = luminance(fg[mask]), luminance(bg[mask])
        ratio = (np.maximum(l1, l2) + .05) / (np.minimum(l1, l2) + .05)
        results.append({'text': p['text'], 'x': x, 'y': y, 'px': p['px'], 'color': p['color'],
                        'ratio': round(float(np.quantile(ratio, .9)), 3), 'core_pixels': int(mask.sum())})
    return results


def check_light(directory):
    meta = read(directory / 'meta.json')['settings']
    if meta.get('scheme') != 'catppuccin-latte':
        raise ValueError('light gate requires an actual Latte render')
    probes = {p['text']: p for p in contrast(directory, 'settings', meta)}
    # General at 760×640 clips Open shortcut below the fold. Probe a visible row instead.
    for label in ('Hover delay', 'Time format', 'Window/taskbar preference'):
        if label not in probes:
            raise ValueError(f'missing rendered glyph probe: {label}')
        ratio = probes[label]['ratio']
        print(f'P9A LIGHT {label}: {ratio:.3f}:1', flush=True)
        if ratio < 4.5:
            raise ValueError(f'low rendered contrast: {label}: {ratio:.3f}:1')


def contrast_report(before, after, out, skins=SKINS):
    rows = []
    for skin in skins:
        l, r = before / skin / 'qml', after / skin / 'qml'
        a, b = read(l / 'meta.json'), read(r / 'meta.json')
        for sid in sorted((a.keys() & b.keys()) - {'_run', 'morph'}):
            if 'error' in a[sid] or 'error' in b[sid]:
                continue
            metric, *_ = compare(l / f'{sid}.png', r / f'{sid}.png')
            row = {'skin': skin, 'state': sid, **metric}
            if skin != 'skin':
                row['before'] = contrast(l, sid, a[sid])
                row['after'] = contrast(r, sid, b[sid])
            rows.append(row)
    dump(out / 'light-contrast.json', rows)
    lines = ['# QML rendered text / local background', '',
             'Background is a second render with text hidden, composited onto black. For each text run we report the 90th percentile of the WCAG contrast ratios of attributable glyph-core pixels, not a guarantee for every glyph or pixel. Native terminal glyphs are not Qt Text probes.', '',
             '| Skin | State | Before minimum (runs) | After minimum (runs) | RGB MAE |', '|---|---|---:|---:|---:|']
    for row in rows:
        values = [f"{min((p['ratio'] for p in row[tag])):.2f} ({len(row[tag])})" if row.get(tag) else '—'
                  for tag in ('before', 'after')]
        lines.append(f"| {row['skin']} | {row['state']} | {values[0]} | {values[1]} | {row['mean_abs_rgb']:.3f} |")
    (out / 'light-contrast.md').write_text('\n'.join(lines) + '\n')
    print(f'CONTRAST {len(rows)} rows: {out / "light-contrast.md"}', flush=True)
    return rows


def contact(out, groups):
    w, h = 288, 240
    ids = [sid for g in groups for sid in GROUPS[g] if sid != 'morph']
    # One contact sheet per group plus the requested all-view sheet.
    for name, states in [('all', ids)] + [(g, [s for s in GROUPS[g] if s != 'morph']) for g in groups]:
        image = Image.new('RGB', (w * 4, h * ((len(states) + 1) // 2)), '#24252a')
        draw = ImageDraw.Draw(image)
        for i, sid in enumerate(states):
            for j, skin in enumerate(SKINS):
                x, y = w * ((i % 2) * 2 + j), h * (i // 2)
                path = out / skin / 'qml' / f'{sid}.png'
                draw.text((x + 5, y + 4), f'{sid} • {"default" if j == 0 else "Latte"}', fill='white')
                if path.exists():
                    backdrop = saved_backdrop(out / skin)
                    a = rgb(path, backdrop)
                    l, t, r, b = box(a, backdrop) or [0, 0, *SIZE]
                    im = Image.fromarray(a[t:b, l:r]); im.thumbnail((w - 10, h - 25))
                    image.paste(im, (x + (w - im.width) // 2, y + 23))
        image.save(out / f'contact-{name}.png')


def contact_pairs(out, groups, rows):
    """Tauri/QML pairs for each skin, preserving the same output origin per pair."""
    indexed = {(r['group'], r['state'], r['skin']): r for r in rows}
    w, h = 460, 208
    for group in groups:
        states = [key for sid in GROUPS[group] for key in (
            [f'{d}-{t:03d}' for d in ('open', 'close') for t in TIMES] if sid == 'morph' else [sid])]
        sheet = Image.new('RGB', (2 * w, h * len(states)), '#24252a')
        draw = ImageDraw.Draw(sheet)
        for i, state in enumerate(states):
            for j, skin in enumerate(SKINS):
                x, y = j * w, i * h
                row = indexed[group, state, skin]
                draw.text((x + 5, y + 4), f'{state} / {skin} / {row["status"]}', fill='white')
                if 'pair' in row:
                    with Image.open(out / row['pair']) as im:
                        im.thumbnail((w - 10, h - 25))
                        sheet.paste(im, (x + (w - im.width) // 2, y + 23))
                else:
                    draw.text((x + 5, y + 30), row.get('unverified', '')[:70], fill='white')
        sheet.save(out / f'contact-pairs-{group}.png')


def write_plan(path, skin, groups, states=None, measure=True, backdrop='#000000'):
    ids = states or [sid for g in groups for sid in GROUPS[g]]
    dump(path, {'scheme': skin, 'width': 760, 'height': 640,
                'backdrop': backdrop,
                'fixtureMs': int(time.time() * 1000),
                'measure': {'idleSec': 5} if measure else False,
                'states': [{'id': sid, 'view': ALIASES.get(sid, sid)} for sid in ids]})


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--group', choices=GROUPS, action='append')
    p.add_argument('--out', required=True, type=lambda p: Path(p).resolve())
    p.add_argument('--qml-bin', type=lambda p: Path(p).resolve(), default=ROOT / 'island-qml/target/release/monolith-qml-island')
    p.add_argument('--tauri-bin', type=lambda p: Path(p).resolve(), default=ROOT / 'island-tauri/src-tauri/target/release/hermes-island')
    p.add_argument('--baseline-qml', type=lambda p: Path(p).resolve(), help='same capture-instrumented binary with the light fix reverted')
    p.add_argument('--latte-backdrop', choices=['black', 'grey'], default='black',
                   help='compare Latte on black or a shared light-grey (#d6d7dc) backdrop')
    p.add_argument('--compare-only', action='store_true', help='recompute reports from existing captures')
    p.add_argument('--self-test', action='store_true', help='independent repeat captures, each renderer compared against itself')
    p.add_argument('--check-light', type=lambda p: Path(p).resolve(), help='check a Latte Settings capture in an output directory')
    args = p.parse_args()
    out = args.out
    out.mkdir(parents=True, exist_ok=True)
    groups = args.group or list(GROUPS)
    if args.check_light:
        check_light(args.check_light)
        return
    if args.self_test:
        plan = out / 'plan.json'
        write_plan(plan, 'catppuccin-latte', ['B'], ['settings'], measure=False)
        results = {}
        for app, binary in [('tauri', args.tauri_bin), ('qml', args.qml_bin)]:
            dirs = [out / f'{app}-{i}' for i in (1, 2)]
            for d in dirs:
                meta = capture(app, binary, d, plan, idle=0)
                assert 'error' not in meta['settings'], meta['settings']
            stats, *_ = compare(*(d / 'settings.png' for d in dirs))
            assert stats['bbox_left'] is not None and stats['bbox_left'] == stats['bbox_right'], stats
            print(f'P9A REPEAT {app} MAE={stats["mean_abs_rgb"]:.5f} >16={stats["pct_over_threshold"]:.5f}%', flush=True)
            assert stats['mean_abs_rgb'] < .25 and stats['pct_over_threshold'] < .3, stats
            results[app] = stats
        dump(out / 'self-test.json', results)
        return
    for skin in SKINS:
        if args.compare_only:
            continue
        base = out / skin
        base.mkdir(exist_ok=True)
        plan = base / 'plan.json'
        backdrop = '#d6d7dc' if skin == 'catppuccin-latte' and args.latte_backdrop == 'grey' else '#000000'
        write_plan(plan, skin, groups, backdrop=backdrop)
        tauri_meta = capture('tauri', args.tauri_bin, base / 'tauri', plan)
        if 'S' in groups:
            data = read(plan)
            data['morphTimes'] = {direction: {str(ms): m['actual_ms'] for ms in TIMES
                if (m := tauri_meta.get(f'{direction}-{ms:03d}', {})).get('actual_ms') is not None}
                for direction in ('open', 'close')}
            dump(plan, data)
        capture('qml', args.qml_bin, base / 'qml', plan)
        fixture_a, fixture_b = (read(base / app / 'fixture-readback.json') for app in ('tauri', 'qml'))
        if fixture_a != fixture_b:
            raise RuntimeError(f'{skin}: renderer settings/layout readbacks differ')
        if args.baseline_qml:
            before = out / 'before' / skin
            before.mkdir(parents=True, exist_ok=True)
            dump(before / 'plan.json', {**read(plan), 'measure': False})
            capture('qml', args.baseline_qml, before / 'qml', before / 'plan.json')
    rows = report(out, groups, SKINS)
    contact(out, groups)
    contact_pairs(out, groups, rows)
    if (out / 'before').is_dir():
        contrast_report(out / 'before', out, out)


if __name__ == '__main__':
    main()
