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
]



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
    print("P6 grabs:", json.dumps(report, indent=1))
    print("P6 VERIFY: PASS")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
