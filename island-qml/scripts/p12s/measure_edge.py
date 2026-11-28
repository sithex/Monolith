#!/usr/bin/python3
"""measure_edge.py shot.png x0 y0 x1 y1 [radius]: edge-quality metric for an island silhouette.
Reports, for the bottom edge (straight part) and the 4 corner arcs, the fraction of boundary pixels that are
'hard' (coverage<0.08 or >0.92 although the ideal boundary passes through them) -- aliased edges are hard."""
import sys, math
from PIL import Image
import numpy as np
im = np.array(Image.open(sys.argv[1]).convert('RGB')).astype(float)
x0, y0, x1, y1 = [float(v) for v in sys.argv[2:6]]
r = float(sys.argv[6]) if len(sys.argv) > 6 else 28.0

def sdf(px, py):  # signed distance to rounded rect, negative inside
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    hx, hy = (x1 - x0) / 2 - r, (y1 - y0) / 2 - r
    qx, qy = abs(px - cx) - hx, abs(py - cy) - hy
    return math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - r

def normal(px, py):
    e = 0.01
    gx = sdf(px + e, py) - sdf(px - e, py)
    gy = sdf(px, py + e) - sdf(px, py - e)
    n = math.hypot(gx, gy) or 1
    return gx / n, gy / n

def sample(px, py):
    return im[int(round(py - .5)), int(round(px - .5))]

def region(name, pts):
    hard = tot = 0
    for (px, py) in pts:
        d = sdf(px + .5, py + .5)
        if abs(d) > 0.45:
            continue  # ideal coverage is (almost) 0 or 1 here
        nx, ny = normal(px + .5, py + .5)
        out = sample(px + .5 + nx * 4, py + .5 + ny * 4)
        inn = sample(px + .5 - nx * 4, py + .5 - ny * 4)
        v = im[py, px]
        k = np.argmax(np.abs(out - inn))
        if abs(out[k] - inn[k]) < 12:
            continue
        c = (v[k] - out[k]) / (inn[k] - out[k])
        tot += 1
        hard += (c < 0.08 or c > 0.92)
    print(f'{name}: boundary px {tot}, hard {hard} ({100 * hard / max(tot, 1):.0f}%)')
    return hard, tot

X0, Y0, X1, Y1 = int(x0) - 4, int(y0) - 4, int(x1) + 4, int(y1) + 4
bottom = [(x, y) for x in range(int(x0 + r), int(x1 - r)) for y in range(Y1 - 8, Y1 + 1)]
region('bottom edge', bottom)
for nm, (ax, ay, bx, by) in {'BR': (x1 - r, y1 - r, X1, Y1), 'BL': (X0, y1 - r, x0 + r, Y1)}.items():
    region(nm, [(x, y) for x in range(int(ax), int(bx)) for y in range(int(ay), int(by))])
