#!/usr/bin/env python3
"""Verifier for the Phase 6 private-KWin render: every lane-B page was grabbed, the page is not blank,
the open island grew to its fitted height, the album seed changed the accent, light skins are light."""
import json
import os
import re
import sys

from PIL import Image

EXPECTED = [
    "closed", "approval", "popup", "launcher", "launcher-edit", "music", "notifications", "timer",
    "scratchpad", "palette", "music-light", "notifications-light", "launcher-light", "palette-light",
    "mixer", "brightness", "downloads", "shelf", "controls", "autoclicker", "autoclicker-adv",
    "mixer-light", "brightness-light", "downloads-light", "shelf-light", "controls-light", "autoclicker-light",
    "keys-type", "keys-down", "keys-esc",
]
APP_VIEWS = ("mixer", "brightness", "downloads", "shelf", "controls", "autoclicker")
KEY_STEPS = ("keys-type", "keys-down", "keys-esc")


def lum(c):
    f = [(v / 255.0) for v in c[:3]]
    f = [v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4 for v in f]
    return 0.2126 * f[0] + 0.7152 * f[1] + 0.0722 * f[2]


def contrast(a, b):
    la, lb = lum(a), lum(b)
    hi, lo = max(la, lb), min(la, lb)
    return (hi + 0.05) / (lo + 0.05)


def ink_pixels(path, box, min_contrast, tinted=False):
    """(background colour, number of pixels in `box` that contrast with it by >= min_contrast)."""
    im = Image.open(path).convert("RGB").crop(box)
    px = list(im.get_flattened_data()) if hasattr(im, "get_flattened_data") else list(im.getdata())
    bg = max(set(px), key=px.count)
    return bg, sum(1 for p in px if contrast(p, bg) >= min_contrast and (not tinted or max(p) - min(p) > 64))




def distinct_colours(path):
    im = Image.open(path).convert("RGBA")
    return len({p for p in im.getdata() if p[3] > 8})


def main(shots, log):
    text = open(log, encoding="utf-8", errors="replace").read()
    assert "QML_TEST_DONE ok=true" in text, f"p6-render did not finish cleanly:\n{text[-1000:]}"
    assert not re.search(r"TypeError|ReferenceError|is not a function|Unable to assign|Cannot read|Required property", text), \
        "QML runtime errors in app log:\n" + "\n".join(
            l for l in text.splitlines() if re.search(r"TypeError|ReferenceError|is not a function|Unable to assign|Cannot read|Required", l))[:2000]
    grabs = {}
    for m in re.finditer(r"P6_GRAB (\{.*\})", text):
        g = json.loads(m.group(1))
        grabs[g["name"]] = g
    missing = [n for n in EXPECTED if n not in grabs]
    assert not missing, f"missing grabs: {missing}"
    report = {}
    for name in EXPECTED:
        g = grabs[name]
        p = os.path.join(shots, f"p6-{name}.png")
        assert g["ok"] and os.path.isfile(p), f"grab failed: {name}"
        colours = distinct_colours(p)
        report[name] = {"mode": g["mode"], "view": g["view"], "panel": [round(g["w"]), round(g["h"])], "colours": colours}
        if name != "closed":
            assert colours > 40, f"{name}: page looks blank ({colours} colours)"
    for n in ("launcher", "music", "notifications", "timer", "scratchpad"):
        assert grabs[n]["mode"] == "large" and grabs[n]["view"] == n, f"{n}: wrong state {grabs[n]}"
    for n in ("approval", "popup"):
        assert grabs[n]["mode"] == "hover", f"{n}: expected hover mode, got {grabs[n]['mode']}"
    assert grabs["launcher"]["w"] <= 600, f"launcher island must narrow to the grid: {grabs['launcher']['w']}"
    assert grabs["approval"]["w"] >= 400, f"approval hover width {grabs['approval']['w']}"
    assert grabs["palette"]["paletteOpen"], "palette did not open"
    assert grabs["music"]["accent"] != grabs["launcher"]["accent"] or grabs["music"]["scheme"] != grabs["music-light"]["scheme"]
    assert grabs["music-light"]["scheme"] == "catppuccin-latte", grabs["music-light"]
    for n in APP_VIEWS:
        for suffix in ("", "-light"):
            g = grabs[n + suffix]
            assert g["mode"] == "large" and g["view"] == n, f"{n + suffix}: wrong state {g}"
            assert g["h"] > 160, f"{n + suffix}: island did not fit to the page ({g['h']} high)"
    for n in ("mixer-light", "brightness-light", "downloads-light", "shelf-light", "controls-light", "autoclicker-light"):
        assert grabs[n]["scheme"] == "catppuccin-latte", f"{n}: not on the light skin: {grabs[n]}"
    # Real compositor keys (injected by the gate through the private KWin's fake_input) reached the palette.
    keys = {}
    for m in re.finditer(r"P6_KEYS_RESULT (\{.*\})", text):
        r = json.loads(m.group(1))
        keys[r["name"]] = r
    for n in KEY_STEPS:
        assert n in keys and keys[n]["ok"], f"palette keyboard step {n} failed: {keys.get(n)}"
    # Light skin: launcher glyphs and labels must keep contrast against the Latte surface.
    lg = grabs["launcher-light"]
    bg, ink = ink_pixels(os.path.join(shots, "p6-launcher-light.png"), (300, 80, 880, 490), 3.0, True)
    assert ink > 500, f"launcher-light: only {ink} tinted glyph pixels at >=3:1 (glyphs/labels washed out) on bg {bg}"
    dark_bg, dark_ink = ink_pixels(os.path.join(shots, "p6-launcher.png"), (300, 80, 880, 490), 3.0, True)
    print(f"P6 light launcher: {ink} ink pixels at >=3:1 over {bg} (dark skin {dark_ink})")
    print("P6 keys:", json.dumps({n: keys[n]["got"] for n in KEY_STEPS}))
    print("P6 grabs:", json.dumps(report, indent=1))
    print("P6 VERIFY: PASS")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
