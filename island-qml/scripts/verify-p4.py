#!/usr/bin/env python3
"""Independent verifier for Phase P4 QML shell: PNG alpha/geometry, KWin input/blur/focus,
panel.sock / anchor-client.py protocol, and singleton lock."""
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time
from PIL import Image


def analyze_png(path: str, alpha_threshold: int = 8):
    im = Image.open(path).convert("RGBA")
    w, h = im.size
    px = im.load()
    corners = [px[0, 0][3], px[w - 1, 0][3], px[0, h - 1][3], px[w - 1, h - 1][3]]
    min_x, max_x, min_y, max_y = w, -1, h, -1
    for y in range(h):
        for x in range(w):
            if px[x, y][3] > alpha_threshold:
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
        "center_x": center_x,
        "center_err_px": center_err,
    }


def verify_render(shots_dir: str, app_log: str):
    log_text = open(app_log, encoding="utf-8", errors="replace").read()
    assert "QML_TEST_DONE ok=true" in log_text, f"p4-render did not finish cleanly:\n{log_text[-800:]}"

    names = ("p4-closed.png", "p4-mid.png", "p4-open.png", "p4-side.png", "p4-themes.png")
    stats = {}
    for name in names:
        p = os.path.join(shots_dir, name)
        assert os.path.isfile(p), f"Missing screenshot {p}"
        info = analyze_png(p)
        stats[name] = info
        print(f"[verify-p4] {name}: {info}")
        assert all(a == 0 for a in info["window_corners_alpha"]), f"{name} window corners not transparent"
        assert all(a <= 8 for a in info["bbox_corners_alpha"]), f"{name} rounded bbox corners not clipped"
        assert info["center_err_px"] <= 2.5, f"{name} not horizontally centered (err={info['center_err_px']})"

    # Closed pill: measure its opaque face, not the translucent outer CSS shadow.
    # The lower threshold above still checks the entire window and open footprint.
    closed = analyze_png(os.path.join(shots_dir, "p4-closed.png"), alpha_threshold=160)
    assert all(a <= 160 for a in closed["bbox_corners_alpha"]), f"closed pill face is not rounded: {closed}"
    assert 135 <= closed["bbox"][2] <= 170, f"closed width off: {closed}"
    assert 38 <= closed["bbox"][3] <= 54, f"closed height off: {closed}"
    # Open island larger than closed
    assert stats["p4-open.png"]["bbox"][2] >= 600, f"open width too small: {stats['p4-open.png']}"
    assert stats["p4-open.png"]["bbox"][3] >= 500, f"open height too small: {stats['p4-open.png']}"
    # Side controls widen painted bounding box in launcher/open views
    assert stats["p4-side.png"]["bbox"][2] > 600, f"side buttons bbox too narrow: {stats['p4-side.png']}"

    # Theme check: catppuccin-latte vs dark green must differ visibly and report light theme
    im_dark = Image.open(os.path.join(shots_dir, "p4-side.png")).convert("RGBA")
    im_light = Image.open(os.path.join(shots_dir, "p4-themes.png")).convert("RGBA")
    diff_px = sum(1 for a, b in zip(im_dark.getdata(), im_light.getdata()) if a != b)
    print(f"[verify-p4] theme switch diff pixels: {diff_px}")
    assert diff_px > 10000, f"theme switch did not change visuals ({diff_px} px)"

    m_themes = re.search(r"P4_STATE render-themes (\{.*\})", log_text)
    assert m_themes, "missing P4_STATE render-themes"
    st_themes = json.loads(m_themes.group(1))
    assert st_themes["scheme"] == "catppuccin-latte", f"unexpected scheme: {st_themes}"
    assert st_themes["isLight"] is True, f"expected isLight=True for latte: {st_themes}"

    m_frames = re.search(r"P4_FRAME_STATS (\{.*\})", log_text)
    assert m_frames, "missing P4_FRAME_STATS"
    fstats = json.loads(m_frames.group(1))
    print(f"[verify-p4] frame stats: {fstats}")
    assert fstats["count"] >= 8, f"too few animation frames recorded: {fstats}"
    print("P4_RENDER_CHECKS=PASS")


def parse_states(log_path: str):
    out = []
    if not os.path.isfile(log_path):
        return out
    with open(log_path, encoding="utf-8", errors="replace") as fh:
        for line in fh:
            m = re.search(r"P4_STATE (\S+) (\{.*\})", line)
            if m:
                out.append((m.group(1), json.loads(m.group(2))))
    return out


def wait_for_state(log_path: str, predicate, timeout: float = 10.0, desc: str = "state"):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        states = parse_states(log_path)
        for tag, obj in reversed(states):
            if predicate(tag, obj):
                return tag, obj
        time.sleep(0.05)
    raise AssertionError(f"Timed out waiting for {desc}; saw: {parse_states(log_path)[-5:]}")


def run_probe_underlay(probe_bin: str, env: dict, out_log: str, dur_ms: int, kbd: bool):
    args = [probe_bin, "--underlay", "--duration-ms", str(dur_ms)]
    if kbd:
        args.append("--kbd")
    fh = open(out_log, "w", encoding="utf-8")
    proc = subprocess.Popen(args, env=env, stdout=fh, stderr=subprocess.STDOUT)
    deadline = time.monotonic() + 8.0
    while time.monotonic() < deadline:
        text = open(out_log, encoding="utf-8", errors="replace").read()
        if "UNDERLAY_READY" in text:
            return proc, fh
        time.sleep(0.03)
    proc.kill()
    fh.close()
    raise AssertionError(f"Underlay never became ready:\n{open(out_log).read()}")


def verify_kwin_suite(mode_kind: str, run_dir: str, app_bin: str, probe_bin: str, repo_root: str):
    run_sock_dir = os.path.join(run_dir, "run")
    runtime_dir = os.path.join(run_dir, "runtime")
    state_dir = os.path.join(run_dir, "state")
    data_dir = os.path.join(run_dir, "data")
    config_dir = os.path.join(run_dir, "config")
    wayland_disp = os.environ["WAYLAND_DISPLAY"]

    base_env = dict(os.environ)
    probe_env = dict(base_env)
    probe_env["MONOLITH_PRIVATE_RUNTIME"] = runtime_dir
    probe_env["MONOLITH_SCRATCH"] = run_dir
    token = "p4-seat-token"
    with open(os.path.join(runtime_dir, "seat-token"), "w", encoding="utf-8") as fh:
        fh.write(token)
    probe_env["MONOLITH_SEAT_TOKEN"] = token

    app_env = dict(base_env)
    app_env["HERMES_ISLAND_TEST"] = "1"
    app_env["MONOLITH_DATA_DIR"] = data_dir
    app_env["MONOLITH_CONFIG_DIR"] = config_dir
    app_env["MONOLITH_RUNTIME_DIR"] = runtime_dir
    app_env["MONOLITH_REPO_ROOT"] = repo_root
    app_env["MONOLITH_TEST_MODE"] = "p4-kwin-observe"
    app_env["QT_QPA_PLATFORM"] = "wayland"
    if mode_kind == "native":
        app_env["MONOLITH_TEST_ANCHOR_JSON"] = json.dumps({
            "output": "Virtual-1",
            "panel": 1,
            "widget": 7,
            "native": True,
            "center": 640,
            "top": 0,
            "panelHeight": 44,
            "left": 0,
            "screenWidth": 1280,
            "screenHeight": 800,
            "screen": {"x": 0, "y": 0, "width": 1280, "height": 800},
            "pill": {"x": 565, "y": 4, "width": 150, "height": 36},
            "pillRadius": 18,
        })
    else:
        app_env.pop("MONOLITH_TEST_ANCHOR_JSON", None)

    underlay_log = os.path.join(run_dir, f"underlay-{mode_kind}.log")
    underlay_proc, underlay_fh = run_probe_underlay(probe_bin, probe_env, underlay_log, 10000, True)

    app_log = os.path.join(run_dir, f"app-{mode_kind}.log")
    app_fh = open(app_log, "w", encoding="utf-8")
    app_args = [
        app_bin, "--test-instance", "--data-dir", data_dir, "--fixture-pty",
        "--ui", "island", "--test-mode", "p4-kwin-observe",
    ]
    app_proc = subprocess.Popen(app_args, env=app_env, stdout=app_fh, stderr=subprocess.STDOUT)

    try:
        # Wait for initial settled still state
        _, st_init = wait_for_state(
            app_log,
            lambda _t, o: o["mode"] == "still" and not o["animating"],
            timeout=10.0,
            desc="initial settled still",
        )
        wd = st_init["windowDebug"]
        print(f"[verify-p4] {mode_kind} init still: {wd}")
        assert wd["kbdMode"] == 0, f"initial still must have KeyboardInteractivityNone: {wd}"

        if mode_kind == "native":
            assert wd["transparentForInput"] is True, f"native still must be WindowTransparentForInput: {wd}"
            assert wd["maskEmpty"] is True, f"native still mask must be empty: {wd}"
            assert wd["blurRectCount"] == 0, f"native still must have 0 blur rects after release: {wd}"

            # 1. Singleton lock test: second instance must fail cleanly
            dup = subprocess.run(
                app_args, env=app_env, capture_output=True, text=True, timeout=5
            )
            assert dup.returncode != 0, "second instance unexpectedly acquired singleton lock"
            assert "lock" in (dup.stderr + dup.stdout).lower(), f"unexpected dup error: {dup.stderr}"

            # 2. Replica directory anchor-client.py status check
            replica = os.path.join(run_dir, "replica")
            os.makedirs(os.path.join(replica, "island"), exist_ok=True)
            shutil.copy2(os.path.join(repo_root, "island", "anchor-client.py"), os.path.join(replica, "island", "anchor-client.py"))
            overlay_link = os.path.join(replica, ".island-data-overlay")
            if os.path.lexists(overlay_link):
                os.unlink(overlay_link)
            os.symlink(runtime_dir, overlay_link)
            ac_status = subprocess.run(
                [sys.executable, os.path.join(replica, "island", "anchor-client.py"), "status"],
                env=app_env, capture_output=True, text=True, check=True, timeout=5
            )
            st_json = json.loads(ac_status.stdout)
            assert st_json["online"] is True and st_json["mode"] == "idle", f"anchor-client status bad: {st_json}"

            # 3. Closed native pill + outside must click-through to underlay
            subprocess.run(
                [probe_bin, "--pointer-inject", "outside:100,100;native_pill:640,20"],
                env=probe_env, check=True, timeout=5
            )
            time.sleep(0.25)
            ul_txt = open(underlay_log, encoding="utf-8", errors="replace").read()
            assert ul_txt.count("UNDERLAY_PRESS") >= 2, f"native still clicks did not pass through to underlay:\n{ul_txt}"

            # 4. Hover via panel.sock enter must stay KeyboardInteractivityNone (idle keyboard stays on underlay)
            panel_sock = os.path.join(runtime_dir, "panel.sock")
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                s.connect(panel_sock)
                s.sendall(b"enter\n")
                s.recv(4096)
            _, st_hover = wait_for_state(
                app_log, lambda _t, o: o["mode"] == "hover", timeout=5.0, desc="hover"
            )
            assert st_hover["windowDebug"]["kbdMode"] == 0, f"hover must keep KeyboardInteractivityNone: {st_hover}"
            assert st_hover["windowDebug"]["active"] is False, f"hover must not activate window: {st_hover}"

            # 5. anchor-client.py pin opens Large + OnDemand focus
            subprocess.run(
                [sys.executable, os.path.join(replica, "island", "anchor-client.py"), "pin"],
                env=app_env, check=True, timeout=5
            )
            _, st_open = wait_for_state(
                app_log,
                lambda _t, o: o["mode"] == "large" and not o["animating"],
                timeout=8.0,
                desc="open large settled",
            )
            wdo = st_open["windowDebug"]
            print(f"[verify-p4] {mode_kind} open settled: {wdo} panel=({st_open['panelX']},{st_open['panelY']},{st_open['panelW']},{st_open['panelH']})")
            assert wdo["transparentForInput"] is False
            assert wdo["blurRectCount"] > 0, f"open island must request KWin blur: {wdo}"
            assert wdo["kbdMode"] == 2, f"explicit open must set OnDemand keyboard interactivity (2): {wdo}"
            assert wdo["active"] is True, f"explicit open must activate window: {wdo}"
            assert wdo["cornerIn"] is False, f"rounded corner must NOT be in input mask: {wdo}"
            assert wdo["centerIn"] is True, f"center must be in input mask: {wdo}"
            assert len(st_open["sideButtons"]) >= 1, f"expected side buttons in Large: {st_open}"
            target_side = st_open["sideButtons"][0]

            # Verify anchor-client.py status reports pinned and read window bounds
            ac_pinned = subprocess.run(
                [sys.executable, os.path.join(replica, "island", "anchor-client.py"), "status"],
                env=app_env, capture_output=True, text=True, check=True, timeout=5
            )
            pinned_json = json.loads(ac_pinned.stdout)
            assert pinned_json["mode"] == "pinned"
            bounds = pinned_json["bounds"]
            win_x = bounds["x"]
            win_y = bounds["y"]

            # 6. Click corner outside rounded radius (passes through), click center (hits island),
            #    and click left side button (hits island & switches view from terminal -> target!)
            ul_before = open(underlay_log, encoding="utf-8", errors="replace").read().count("UNDERLAY_PRESS")
            gx_corner = int(round(win_x + st_open["panelX"] + 1))
            gy_corner = int(round(win_y + st_open["panelY"] + 1))
            gx_center = int(round(win_x + st_open["panelX"] + st_open["panelW"] / 2))
            gy_center = int(round(win_y + st_open["panelY"] + 260))
            gx_side = int(round(win_x + target_side["x"] + target_side["width"] / 2))
            gy_side = int(round(win_y + target_side["y"] + target_side["height"] / 2))
            print(f"[verify-p4] injecting clicks win=({win_x},{win_y}) corner=({gx_corner},{gy_corner}) center=({gx_center},{gy_center}) side=({gx_side},{gy_side}) btn={target_side}")
            subprocess.run(
                [probe_bin, "--pointer-inject", f"corner:{gx_corner},{gy_corner};center:{gx_center},{gy_center};side:{gx_side},{gy_side}"],
                env=probe_env, check=True, timeout=5
            )
            try:
                _, st_side_clicked = wait_for_state(
                    app_log,
                    lambda _t, o: o["mode"] == "large" and o["view"] != st_open["view"],
                    timeout=5.0,
                    desc="side button view switch",
                )
            except AssertionError:
                print("---UNDERLAY LOG---")
                print(open(underlay_log, encoding="utf-8", errors="replace").read())
                raise
            print(f"[verify-p4] side click switched view: {st_open['view']} -> {st_side_clicked['view']}")
            ul_after_corner = open(underlay_log, encoding="utf-8", errors="replace").read().count("UNDERLAY_PRESS")
            assert ul_after_corner == ul_before + 1, f"expected corner click to pass through once and center+side hit island: before={ul_before} after={ul_after_corner}"

            # 7. Real Escape key collapses island, deferred remap returns focus to underlay for KEY_A (30).
            # The remap is idle-gated like Tauri focus.rs remap_when_idle (150 ms min, 120 ms paint quiet,
            # 1500 ms cap), so wait for the underlay's NEXT keyboard enter instead of a fixed delay.
            def ul_read():
                return open(underlay_log, encoding="utf-8", errors="replace").read()
            enters_before_esc = ul_read().count("UNDERLAY_KBD_ENTER")
            subprocess.run([probe_bin, "--key-inject", "1"], env=probe_env, check=True, timeout=5)
            _, st_closed = wait_for_state(
                app_log,
                lambda _t, o: o["mode"] == "still" and not o["animating"],
                timeout=8.0,
                desc="collapsed after Esc",
            )
            enter_deadline = time.monotonic() + 3.0  # > Tauri MAX 1500 ms after release, plus slack
            while ul_read().count("UNDERLAY_KBD_ENTER") <= enters_before_esc:
                assert time.monotonic() < enter_deadline, f"underlay never regained keyboard focus after collapse:\n{ul_read()}"
                time.sleep(0.02)
            _, st_remapped = wait_for_state(
                app_log,
                lambda _t, o: o["mode"] == "still" and o["windowDebug"]["kbdMode"] == 0,
                timeout=3.0,
                desc="post-collapse kbdMode 0",
            )
            assert st_remapped["windowDebug"]["blurRectCount"] == 0, f"blur must release after collapse: {st_remapped}"
            subprocess.run([probe_bin, "--key-inject", "30"], env=probe_env, check=True, timeout=5)
            key_deadline = time.monotonic() + 1.0
            while "UNDERLAY_KEY code=30" not in ul_read() and time.monotonic() < key_deadline:
                time.sleep(0.02)
            ul_keys = ul_read()
            assert "UNDERLAY_KEY code=30" in ul_keys, f"keyboard focus did not return to underlay after collapse:\n{ul_keys}"
            print("P4_KWIN_NATIVE_CHECKS=PASS")
        else:
            # Generic standalone mode: still 150x42 pill is clickable & blurred; outside passes through
            assert wd["transparentForInput"] is False
            assert wd["blurRectCount"] > 0
            ul_before = open(underlay_log, encoding="utf-8", errors="replace").read().count("UNDERLAY_PRESS")
            gx_out = 100
            gy_out = 100
            win_x = (1280 - wd["width"]) / 2.0
            win_y = 0.0
            gx_pill = int(round(win_x + st_init["panelX"] + st_init["panelW"] / 2))
            gy_pill = int(round(win_y + st_init["panelY"] + st_init["panelH"] / 2))
            subprocess.run(
                [probe_bin, "--pointer-inject", f"outside:{gx_out},{gy_out};pill:{gx_pill},{gy_pill}"],
                env=probe_env, check=True, timeout=5
            )
            _, st_open = wait_for_state(
                app_log, lambda _t, o: o["mode"] == "large", timeout=6.0, desc="standalone open by pill click"
            )
            ul_after = open(underlay_log, encoding="utf-8", errors="replace").read().count("UNDERLAY_PRESS")
            assert ul_after == ul_before + 1, f"standalone outside click must pass through & pill click must open: {ul_before} -> {ul_after}"
            print("P4_KWIN_GENERIC_CHECKS=PASS")
    finally:
        app_proc.terminate()
        try:
            app_proc.wait(timeout=3)
        except subprocess.TimeoutExpired:
            app_proc.kill()
        app_fh.close()
        underlay_proc.terminate()
        try:
            underlay_proc.wait(timeout=3)
        except subprocess.TimeoutExpired:
            underlay_proc.kill()
        underlay_fh.close()


def main():
    cmd = sys.argv[1]
    if cmd == "render":
        verify_render(sys.argv[2], sys.argv[3])
    elif cmd in ("native", "generic"):
        verify_kwin_suite(cmd, sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5])
    else:
        raise SystemExit(f"Unknown subcommand: {cmd}")


if __name__ == "__main__":
    main()
