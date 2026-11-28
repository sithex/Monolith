#!/usr/bin/python3
"""ring.py shot.png x0 y0 x1 y1 r  -- hairline-ring continuity on the 4 corner arcs + bottom edge.
For each of 90 sample angles per corner, take the max luminance within the 3px band across the ideal outline,
minus the luminance 4px inside; report how many samples have contrast < 6 (a gap in the hairline)."""
import sys, math
from PIL import Image
import numpy as np
im = np.array(Image.open(sys.argv[1]).convert('L')).astype(float)
x0, y0, x1, y1, r = [float(v) for v in sys.argv[2:7]]
def px(x, y): return im[int(y), int(x)]
tot = gaps = 0
out = {}
for name, (cx, cy, a0) in {'BR': (x1 - r, y1 - r, 0), 'BL': (x0 + r, y1 - r, 90), 'TR': (x1 - r, y0 + r, 270), 'TL': (x0 + r, y0 + r, 180)}.items():
    g = 0
    for k in range(90):
        t = math.radians(a0 + k + .5)
        best = -1
        for d in (-1.5, -1.0, -0.5, 0, 0.5, 1.0):
            best = max(best, px(cx + (r + d) * math.cos(t), cy + (r + d) * math.sin(t)))
        inner = px(cx + (r - 5) * math.cos(t), cy + (r - 5) * math.sin(t))
        if abs(best - inner) < 6: g += 1
    out[name] = g
print('ring gaps per corner (of 90):', out)
