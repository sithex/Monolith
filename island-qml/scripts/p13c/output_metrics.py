"""Milestones and phase-aware gap accounting from primary-output pixels (KWin VirtualEglLayer + OutputFrame::presented)."""
import numpy as np


FRAME_MS = 1000.0 / 60.0


def _bucket_hist(gaps):
    hist = {'le_20ms': 0, '20_25ms': 0, '25_42ms': 0, '42_58ms': 0, 'gt_58ms': 0}
    for g in gaps:
        if g <= 20.0:
            hist['le_20ms'] += 1
        elif g <= 25.0:
            hist['20_25ms'] += 1
        elif g <= 42.0:
            hist['25_42ms'] += 1
        elif g <= 58.0:
            hist['42_58ms'] += 1
        else:
            hist['gt_58ms'] += 1
    return hist


def _phase_stats(t, start_i, end_i):
    if end_i <= start_i:
        return {
            'gaps_ms': [],
            'count': 0,
            'missed_slots': 0,
            'dropped_gt_25ms': 0,
            'max_gap_ms': None,
            'hist': _bucket_hist([]),
        }
    gaps = np.diff(t[start_i:end_i + 1])
    missed = np.maximum(0, np.rint(gaps * 60.0 / 1000.0) - 1).astype(np.int64)
    g_list = [round(float(x), 3) for x in gaps]
    return {
        'gaps_ms': g_list,
        'count': len(g_list),
        'missed_slots': int(missed.sum()),
        'dropped_gt_25ms': int(np.sum(gaps > 1.5 * FRAME_MS)),
        'max_gap_ms': round(float(gaps.max()), 3),
        'hist': _bucket_hist(g_list),
    }


def measure(path, t0, end, opening=False, min_extent_w=64, min_extent_h=40, min_content_extent=200):
    a = np.loadtxt(path, dtype=np.int64, ndmin=2)
    if a.shape[1] < 6 or np.any(np.diff(a[:, 0]) <= 0):
        raise ValueError('incomplete or nonmonotone output trace')
    if np.any(a[:, 1] < a[:, 0]) or np.any(a[:, 1] - a[:, 0] > 100_000_000):
        raise ValueError('output timestamp not in expected monotonic clock domain')
    before = a[a[:, 0] < t0]
    run = a[(a[:, 0] >= t0) & (a[:, 0] <= end)]
    if len(before) == 0 or len(run) < 3:
        raise ValueError(f'no observed transition (before={len(before)}, run={len(run)})')

    pre = before[-1, 2:5]
    final = run[-1, 2:5]
    closed, opened = (pre, final) if opening else (final, pre)
    extent = opened - closed
    if extent[0] < min_extent_w or extent[1] < min_extent_h or closed[2] > 16 or extent[2] < min_content_extent:
        raise ValueError(f'unresolved output endpoints: {pre.tolist()} -> {final.tolist()} (extent={extent.tolist()})')

    denom = final - pre
    if np.any(denom == 0):
        raise ValueError(f'zero axis/content travel: {pre.tolist()} -> {final.tolist()}')
    progress = (run[:, 2:5] - pre) / denom
    t = (run[:, 0] - t0) / 1e6

    geom_changed = np.any(np.abs(run[:, 2:4] - pre[:2]) >= 2, axis=1)
    first_idx = np.flatnonzero(geom_changed | (progress[:, 2] >= 0.05))
    first_geom_idx = np.flatnonzero(geom_changed)
    w90_idx = np.flatnonzero(progress[:, 0] >= 0.90)
    h90_idx = np.flatnonzero(progress[:, 1] >= 0.90)
    at90_idx = np.flatnonzero(np.all(progress[:, :2] >= 0.90, axis=1))
    if not (len(first_idx) and len(first_geom_idx) and len(w90_idx) and len(h90_idx) and len(at90_idx)):
        raise ValueError(
            f'missing milestone(s): first={len(first_idx)} geom={len(first_geom_idx)} '
            f'w90={len(w90_idx)} h90={len(h90_idx)} size90={len(at90_idx)}'
        )

    first = int(first_idx[0])
    first_geom = int(first_geom_idx[0])
    w90 = int(w90_idx[0])
    h90 = int(h90_idx[0])
    at90 = int(at90_idx[0])

    # Find when size first settles within 2 px of final for >= 3 consecutive frames (or end of run),
    # so a later post-settle remap (e.g. Tauri focus.rs / QML qt_app.cpp hide/show) does not drag
    # morph_phase across an intentional quiet gap.
    settled_mask = np.all(np.abs(run[:, 2:4] - final[:2]) <= 2, axis=1)
    size_settle = len(run) - 1
    for idx in range(at90, len(run)):
        if np.all(settled_mask[idx:min(idx + 3, len(run))]):
            size_settle = idx
            break

    # Last crossing (not a briefly blank or overshooting frame), plus first >= 0.95 crossing.
    # On close, inspect through size_settle so a post-settle hide/show remap ghost does not
    # masquerade as departing view content.
    content_end = len(run) if opening else (size_settle + 1)
    first95_idx = np.flatnonzero(progress[:content_end, 2] >= 0.95)
    first95 = int(first95_idx[0]) if len(first95_idx) else 0
    below = np.flatnonzero(progress[:content_end, 2] < 0.95)
    at95 = int(below[-1] + 1) if len(below) else 0
    if at95 >= content_end:
        raise ValueError(f'content95 never settled before end (at95={at95}, end={content_end})')

    remap_flash_ms = None
    remap_peak_h = None
    if not opening and size_settle + 1 < len(run):
        post = run[size_settle + 1:]
        flash = np.flatnonzero((post[:, 3] > final[1] + 6) | (post[:, 4] > 0))
        if len(flash):
            remap_flash_ms = float(t[size_settle + 1 + int(flash[0])])
            remap_peak_h = int(post[flash, 3].max())
    last = max(at90, at95)

    # Phase-specific gap accounting (pre-input quiet [t0, first) is NEVER counted as dropped).
    lead_phase = _phase_stats(t, first, first_geom) if first < first_geom else _phase_stats(t, 0, 0)
    morph_phase = _phase_stats(t, first_geom, size_settle)
    tail_phase = _phase_stats(t, size_settle, at95) if at95 > size_settle else _phase_stats(t, 0, 0)
    total_phase = _phase_stats(t, first, last)

    return dict(
        first_ms=float(t[first]),
        first_geom_ms=float(t[first_geom]),
        w90_ms=float(t[w90]),
        h90_ms=float(t[h90]),
        size90_ms=float(t[at90]),
        w_curve_ms=float(t[w90] - t[first_geom]),
        h_curve_ms=float(t[h90] - t[first_geom]),
        geom_curve_ms=float(t[at90] - t[first_geom]),
        size90_minus_first_ms=float(t[at90] - t[first]),
        content95_first_ms=float(t[first95]),
        content95_ms=float(t[at95]),
        size_settle_ms=float(t[size_settle]),
        pre_first_quiet_ms=float(t[first]),
        remap_flash_ms=remap_flash_ms,
        remap_peak_h=remap_peak_h,
        gaps_ms=total_phase['gaps_ms'],
        missed_refresh_slots=total_phase['missed_slots'],
        morph_missed_slots=morph_phase['missed_slots'],
        lead_quiet_slots=lead_phase['missed_slots'],
        tail_quiet_slots=tail_phase['missed_slots'],
        phases={
            'lead': lead_phase,
            'morph': morph_phase,
            'tail': tail_phase,
            'total': total_phase,
        },
        sizes=[pre.tolist(), final.tolist()],
        probe_cost_p90_ms=float(np.percentile(run[:, 5] / 1e6, 90)),
        curve=np.column_stack((t, run[:, 2:5])).tolist(),
    )
