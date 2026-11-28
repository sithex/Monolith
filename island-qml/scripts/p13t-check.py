"""Checks a p13t-reopen.sh run: every reopen capture must show the whole fixture screen."""
import json
import os
import sys

from PIL import Image

run = sys.argv[1]
log = open(os.path.join(run, 'app.log'), errors='replace').read().splitlines()
caps = [json.loads(line.split('P13T_CAPTURE ', 1)[1]) for line in log if 'P13T_CAPTURE ' in line]
done = any('QML_TEST_DONE ok=true' in line for line in log)
nodes = [line for line in log if 'P13T_PAINTNODE' in line]
print('captures', len(caps), 'test done', done, 'paint-node updates', len(nodes),
      'new nodes', sum(' old=0 ' in line for line in nodes))
ok = done and len(caps) == 10


def crop(cap):
    im = Image.open(os.path.join(run, 'shots', cap['file'])).convert('RGB')
    box = (round(cap['x']), round(cap['y']), round(cap['x'] + cap['cols'] * cap['cw']),
           round(cap['y'] + (cap['rows'] - 1) * cap['ch']))  # the bottom (clock) row changes
    return im.crop(box)


def missing_glyphs(cap, im):
    px = im.load()
    hist = im.getcolors(1 << 24)
    bg = max(hist)[1]
    missing = []
    cw, ch = cap['cw'], cap['ch']
    for row in range(cap['rows'] - 1):
        text = cap['lines'][row]
        for col, char in enumerate(text[:cap['cols']]):
            if char == ' ':
                continue
            x0, y0 = int(col * cw), int(row * ch)
            cell = im.crop((x0, y0, min(im.width, x0 + cw), min(im.height, y0 + ch)))
            bg = max(cell.getcolors(cw * ch + 1))[1]  # the cell's own background
            ink = 0
            for y in range(y0, min(im.height, y0 + ch)):
                for x in range(x0, min(im.width, x0 + cw)):
                    p = px[x, y]
                    if abs(p[0] - bg[0]) + abs(p[1] - bg[1]) + abs(p[2] - bg[2]) > 30:
                        ink += 1
            if ink < 2:
                missing.append((row, col, char))
    return missing


refs = {}
first = caps[0] if caps else None
for cap in caps:
    im = crop(cap)
    miss = missing_glyphs(cap, im)
    ref = refs.setdefault(cap['scheme'], (cap, im))
    diff = 0
    if ref[0] is not cap and ref[1].size == im.size:
        a, b = ref[1].load(), im.load()
        for y in range(im.height):
            for x in range(im.width):
                p, q = a[x, y], b[x, y]
                if abs(p[0] - q[0]) + abs(p[1] - q[1]) + abs(p[2] - q[2]) > 60:
                    diff += 1
    share = diff / max(1, im.width * im.height)
    same = first is not None and cap['pid'] == first['pid'] and cap['snapshots'] == 1 \
        and cap['resizes'] == first['resizes'] and cap['lines'][:-1] == ref[0]['lines'][:-1]
    real = os.environ.get('P13T_REAL') == '1'
    good = not miss and (real or (share < 0.002 and same))
    ok = ok and good
    print('capture %2d %-17s grid %sx%s pss %6.1f MiB missing glyphs %4d diff vs ref %.4f model-same %s %s'
          % (cap['n'], cap['scheme'], cap['cols'], cap['rows'], cap['pss'] / 1024, len(miss), share, same,
             'ok' if good else 'BAD'))
    if miss:
        print('   first missing', miss[:6])
if len(caps) >= 10:
    growth = (caps[-1]['pss'] - caps[2]['pss']) / 1024
    print('PSS growth from capture 3 to 10: %.1f MiB' % growth)
    ok = ok and growth <= 4
print('P13T_RESULT', 'PASS' if ok else 'FAIL')
sys.exit(0 if ok else 1)
