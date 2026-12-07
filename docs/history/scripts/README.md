# Archived one-off phase scripts

Harnesses from finished QML-port phases. They are kept for reference only and are **not expected to run
from this location** (the relative paths, sibling helpers and `wait-helper.sh` lookups they used assumed
`island-qml/scripts/`). The current, maintained tools are `scripts/precheck.sh`,
`scripts/fedora-container-check.sh`, and `island-qml/scripts/{install,rollback,status,run-qml,run-private,test-cutover,cutover-common,wait-helper}.sh`
plus the visual-parity harness (`parity-qml.py`, `parity_fixture.py`, `parity_data.py`).

Archived under `docs/history/scripts/island-qml/`:

- `gate-p2.sh` — Phase 2 gate: core + QML build/test baseline, zero forbidden crates.
- `gate-p3.sh` — Phase 3 gate: generic Backend invoke/event bridge and contract routing.
- `gate-p4.sh` — Phase 4 gate: window, LayerShell, morph, theme/fonts, tray, panel socket, KWin.
- `gate-p5.sh` — Phase 5 gate: terminal PTY fixture, input seat, process ownership.
- `gate-p6.sh` — Phase 6 gate (lane B): album palette parity and private-KWin page render.
- `gate-p7.sh` — Phase 7 gate: Views B (Settings, LayoutEditor, SchemePicker, Calendar, QuickInfo, VoiceControls).
- `gate-p8.sh` — Lane D acceptance: model parity, private Wayland views, dark/light paint.
- `gate-p9a.sh` — Phase 9A: repeat-capture stability and WCAG Latte contrast.
- `gate-p10.sh` — Phase 10 gate: release build, fake-HOME cutover/rollback, shell/python checks.
- `p5-processes.py` — gate-p5 helper: checks owned PTY processes and reaps without signalling reused PIDs.
- `p5-seat.c` — fake Wayland input seat, copied/patched by several later phase harnesses.
- `p5-terminal-fixture.sh` — terminal fixture launched through the saved `terminalCommand` in gate-p5.
- `p5-terminal-protocol.py` — protocol peer running inside the P5 fixture PTY.
- `p9a-check.py` — QML repeat-capture and Latte-contrast checker for gate-p9a.
- `verify-p4.py` — independent P4 verifier: PNG alpha/geometry, KWin input/blur, panel.sock, singleton lock.
- `verify-p6.py` — P6 private-KWin render verifier (pages grabbed, not blank, fitted height, seed accent, light skins).
- `verify-p7.py` — P7 Views B verifier.
- `p11m-capture.py`, `p11m-run.sh` — P11-M music-page private-KWin capture with scenario fixtures.
- `p11s-probe.py` — Lane S P11 screensaver/tiles probe with one persistent fake seat.
- `p12s/` — Lane S P12 silhouette edge/hairline/halo capture and analysis scripts.
- `p12s-actions.py` — P12 click-every-side-quick-action regression in private KWin.
- `p12t-fixture.py`, `p12t-reopen.sh` — P12-T terminal reopen fixture and check.
- `p13c/` — P13-H open/close presentation benchmark (Tauri vs QML), recorder and output-clock helper.
- `p13m-capture.py`, `p13m-seat-harness.qml`, `p13m-seat-tests.py` — P13-M RangeBar and one-seat end-to-end tests.
- `p13t-check.py`, `p13t-fixture.py`, `p13t-reopen.sh` — P13-T terminal reopen paint check.
- `p14m/` — P14-M view probe suite (lyrics CPU, settings seat, gate runner).
- `p14n/` — P14-N colour-card, notification, copy and history probes.
- `p14s/` — P14-S startup, corner and pin checks; its fixtures fake the old `qdbus6` PATH shim.
- `p15f/` — P15-F swipe/input/JSON/startup private-KWin checks.
- `p15g/` — P15-G cache-release A/B benchmark and surface traces.
- `p15u/` — P15-U thumbnail and wheel private fixtures.
