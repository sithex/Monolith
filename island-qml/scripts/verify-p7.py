#!/usr/bin/env python3
"""Independent verifier for Phase P7 QML Views B (Settings, LayoutEditor, SchemePicker, Calendar, QuickInfo, VoiceControls)."""
import json
import os
import re
import sys
from PIL import Image


def analyze_png(path: str):
    im = Image.open(path).convert("RGBA")
    w, h = im.size
    px = im.load()
    corners = [px[0, 0][3], px[w - 1, 0][3], px[0, h - 1][3], px[w - 1, h - 1][3]]
    min_x, max_x, min_y, max_y = w, -1, h, -1
    for y in range(h):
        for x in range(w):
            if px[x, y][3] > 8:
                if x < min_x:
                    min_x = x
                if x > max_x:
                    max_x = x
                if y < min_y:
                    min_y = y
                if y > max_y:
                    max_y = y
    painted_w = (max_x - min_x + 1) if max_x >= min_x else 0
    painted_h = (max_y - min_y + 1) if max_y >= min_y else 0
    center_x = (min_x + max_x + 1) / 2.0 if max_x >= min_x else -1.0
    center_err = abs(center_x - w / 2.0)
    bbox_corners = (
        [px[min_x, min_y][3], px[max_x, min_y][3], px[min_x, max_y][3], px[max_x, max_y][3]]
        if max_x >= min_x
        else []
    )
    return {
        "size": (w, h),
        "window_corners_alpha": corners,
        "bbox": (min_x, min_y, painted_w, painted_h),
        "bbox_corners_alpha": bbox_corners,
        "center_err_px": center_err,
    }


def main():
    if len(sys.argv) != 3:
        sys.exit("Usage: verify-p7.py <shots_dir> <app.log>")
    shots_dir, app_log = sys.argv[1], sys.argv[2]
    log_text = open(app_log, encoding="utf-8", errors="replace").read()

    assert "QML_TEST_DONE ok=true" in log_text, f"p7-views did not finish cleanly:\n{log_text[-1200:]}"

    shots = (
        "p7-settings-dark.png",
        "p7-calendar-dark.png",
        "p7-quickinfo-light.png",
        "p7-settings-light.png",
        "p7-terminal-voice-dark.png",
    )
    stats = {}
    for name in shots:
        p = os.path.join(shots_dir, name)
        assert os.path.isfile(p), f"Missing screenshot {p}"
        info = analyze_png(p)
        stats[name] = info
        print(f"[verify-p7] {name}: {info}")
        assert all(a == 0 for a in info["window_corners_alpha"]), f"{name} corners not transparent"
        assert all(a == 0 for a in info["bbox_corners_alpha"]), f"{name} rounded bbox corners not clipped"
        assert info["bbox"][2] >= 500 and info["bbox"][3] >= 350, f"{name} painted area too small: {info['bbox']}"
        assert info["center_err_px"] <= 2.5, f"{name} off center: err={info['center_err_px']}"

    im_dark = Image.open(os.path.join(shots_dir, "p7-settings-dark.png")).convert("RGBA")
    im_light = Image.open(os.path.join(shots_dir, "p7-settings-light.png")).convert("RGBA")
    get_px = lambda im: im.get_flattened_data() if hasattr(im, "get_flattened_data") else im.getdata()
    dark_px = list(get_px(im_dark))
    light_px = list(get_px(im_light))
    diff_px = sum(1 for a, b in zip(dark_px, light_px) if a != b)
    print(f"[verify-p7] settings dark vs light diff_px={diff_px}")
    assert diff_px > 20000, f"settings dark vs light did not differ significantly ({diff_px})"

    # Ensure central content region actually rendered controls/text (not just a smooth background gradient)
    w, h = im_dark.size
    crop = im_dark.crop((w // 4, h // 4, (3 * w) // 4, (3 * h) // 4))
    cw, ch = crop.size
    cpx = crop.load()
    crop_list = list(get_px(crop))
    distinct_colors = len(set(crop_list))
    sharp_edges = sum(
        1
        for y in range(ch)
        for x in range(cw - 1)
        if abs(cpx[x, y][0] - cpx[x + 1, y][0])
        + abs(cpx[x, y][1] - cpx[x + 1, y][1])
        + abs(cpx[x, y][2] - cpx[x + 1, y][2])
        > 18
    )
    print(f"[verify-p7] settings dark center distinct_colors={distinct_colors} sharp_edges={sharp_edges}")
    assert distinct_colors > 120 and sharp_edges > 250, (
        f"settings dark center appears blank ({distinct_colors} colors, {sharp_edges} edges)"
    )

    m_light = re.search(r"P7_STATE settings-light (\{.*\})", log_text)
    assert m_light, "missing P7_STATE settings-light"
    st_light = json.loads(m_light.group(1))
    assert st_light["scheme"] == "catppuccin-latte" and st_light["isLight"] is True, st_light

    print("P7_RENDER_CHECKS=PASS")


if __name__ == "__main__":
    main()
