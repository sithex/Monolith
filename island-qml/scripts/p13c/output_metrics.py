"""Milestones from primary-output pixels; times are KWin virtual output vblank, not PW PTS."""
import numpy as np


def measure(path, t0, end, opening=False):
    a = np.loadtxt(path, dtype=np.int64, ndmin=2)
    if a.shape[1] != 6 or np.any(np.diff(a[:, 0]) <= 0):
        raise ValueError('incomplete or nonmonotone output trace')
    if np.any(a[:, 1] < a[:, 0]) or np.any(a[:, 1] - a[:, 0] > 100_000_000):
        raise ValueError('output timestamp not in expected monotonic clock domain')
    before = a[a[:, 0] < t0]
    run = a[(a[:, 0] >= t0) & (a[:, 0] <= end)]
    if len(before) == 0 or len(run) < 3:
        raise ValueError('no observed transition')
    pre = before[-1, 2:5]
    final = run[-1, 2:5]
    closed, opened = (pre, final) if opening else (final, pre)
    extent = opened - closed
    if np.min(extent[:2]) < 64 or closed[2] != 0 or extent[2] < 512:
        raise ValueError(f'unresolved output endpoints: {pre.tolist()} -> {final.tolist()}')
    progress = (run[:, 2:5] - pre) / (final - pre)
    t = (run[:, 0] - t0) / 1e6
    # Side-control hover/press and the parked pointer cannot pass this test on their own:
    # require visible motion of the central body or change to its clipped content.
    first = np.flatnonzero(np.any(np.abs(run[:, 2:4] - pre[:2]) >= 2, axis=1) |
                           (progress[:, 2] >= 0.05))[0]
    at90 = np.flatnonzero(np.all(progress[:, :2] >= .90, axis=1))[0]
    # Last crossing (not a briefly blank or overshooting frame).
    below = np.flatnonzero(progress[:, 2] < .95)
    at95 = int(below[-1] + 1) if len(below) else 0
    last = max(at90, at95)
    gaps = np.diff(t[first:last+1]); missed = np.maximum(0, np.rint(gaps * 60 / 1000) - 1)
    return dict(first_ms=float(t[first]), size90_ms=float(t[at90]), content95_ms=float(t[at95]),
                gaps_ms=gaps.tolist(), missed_refresh_slots=int(missed.sum()), sizes=[pre.tolist(), final.tolist()],
                probe_cost_p90_ms=float(np.percentile(run[:, 5]/1e6, 90)),
                curve=np.column_stack((t, run[:, 2:5])).tolist())
