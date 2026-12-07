#!/usr/bin/python3
"""halo2.py shot.png x0 y0 x1 y1 r : outer-shadow halo check. Outside the island the shadow only darkens and its
falloff is monotone, so a pixel 0.7-1.7px outside the outline must not be brighter than the pixel 3px further out.
Samples 360 outline points on the lower half (bottom edge + both lower arcs), reports violations > 8 levels."""
import sys, math
from PIL import Image
import numpy as np
im = np.array(Image.open(sys.argv[1]).convert('L')).astype(float)
x0, y0, x1, y1, r = [float(v) for v in sys.argv[2:7]]
cxs = [(x0 + r, y1 - r), (x1 - r, y1 - r)]
bad = n = 0
pts = []
for k in range(0, 180):  # bottom-right arc 0..90deg and bottom-left arc 90..180deg
    t = math.radians(k * 0.5 + 0.25)
    pts.append((x1 - r + r * math.cos(t), y1 - r + r * math.sin(t), math.cos(t), math.sin(t)))
    t2 = math.radians(90 + k * 0.5 + 0.25)
    pts.append((x0 + r + r * math.cos(t2), y1 - r + r * math.sin(t2), math.cos(t2), math.sin(t2)))
for x in np.arange(x0 + r, x1 - r, 3.0):
    pts.append((x, y1, 0.0, 1.0))
worst = 0
for (px, py, nx, ny) in pts:
    a = max(im[int(py + ny * d), int(px + nx * d)] for d in (0.7, 1.2, 1.7))
    b = im[int(py + ny * 4.7), int(px + nx * 4.7)]
    n += 1
    if a > b + 8:
        bad += 1
        worst = max(worst, a - b)
print(f'halo violations: {bad}/{n}  worst +{worst:.0f}')
