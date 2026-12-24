# Monolith Qt/QML Install, Rollback & Testing

This guide explains how to check status, preview changes, install this checkout as your active desktop island,
roll back to a prior backup, and run the test suites. All commands use standard POSIX `sh`.

---

## What install / rollback touch (and what they never touch)

- **User data directories (never moved, deleted, or overwritten):**
  - `~/.config/monolith/` (`settings.json`, `layout.json`, `appearance.json`)
  - `~/.local/state/monolith/` (`status.json`, `shelf.json`, `scratchpad.json`, `palette-usage.json`, `lyrics-cache`, `monolith.log`)
  Settings preserve unknown keys across upgrades and rollbacks.
- **Updated targets:**
  - `~/.config/autostart/hermes-island.desktop` (and `systemctl --user daemon-reload` for `app-hermes\x2disland@autostart.service`)
  - `~/.local/state/monolith/anchor-client.py` (symlink to `island-qml/scripts/anchor-client-qml.py`)
- **Safety locks on every script:**
  - `--dry-run` prints every planned step and touches nothing.
  - Running for real **requires** `--yes` **and** an attached interactive terminal.

---

## 1. Check status or preview (dry-run)

```sh
# Preview without touching or probing anything
./island-qml/scripts/status.sh --dry-run
./island-qml/scripts/install.sh --dry-run
./island-qml/scripts/rollback.sh --dry-run

# Read live status (process, autostart target, panel helper link, versions, backups)
./island-qml/scripts/status.sh --yes
```

---

## 2. Install from this checkout

Run from an external interactive terminal (not inside Monolith's own embedded terminal, since restarting the
island restarts its PTY):

```sh
./island-qml/scripts/install.sh --yes
```

What `install.sh` does:
1. Builds `monolith-qml-island` with `cargo build --release --locked --bin monolith-qml-island`.
2. Runs `cargo test --locked` and an isolated offscreen bridge self-test (`run-private.sh p3-bridge offscreen`).
3. Creates a verified backup in `~/Hermes/Backups/monolith-cutover/<UTC-timestamp>/` containing:
   - `files/hermes-island.desktop` (previous autostart entry, if present)
   - `files/anchor-client.py` / `anchor-client.py.target` (previous panel helper link/target, if present)
   - `config-snapshot/` (read-only snapshot of `settings.json`, `layout.json`, `appearance.json`)
   - `manifest.json`, `SHA256SUMS`, and `journal.log`
4. Stops any running island cleanly.
5. Writes `~/.config/autostart/hermes-island.desktop`, swaps `anchor-client.py` to this checkout's
   `island-qml/scripts/anchor-client-qml.py`, and reloads `systemd --user`.
6. Starts Monolith and health-checks `status.json`, `panel.sock`, live process PID, and mapped window bounds.
7. **Auto-rolls back** immediately if any health check fails.

---

## 3. Roll back to a previous backup

If an upgrade misbehaves or an install was interrupted mid-way:

```sh
./island-qml/scripts/rollback.sh --yes
```

Or restore a specific backup timestamp listed by `status.sh --yes`:

```sh
./island-qml/scripts/rollback.sh --yes --backup 20261201T120000Z
```

`rollback.sh` verifies `SHA256SUMS`, stops the running island (`SIGTERM`, escalating to `SIGKILL` if hung),
restores the backed-up autostart entry and `anchor-client.py` symlink from `manifest.json`, reloads `systemd --user`,
restarts the restored target, and checks health. It is idempotent.

---

## Testing

From the repository root, using low CPU/IO priority (`nice -n 15 ionice -c3`):

```sh
# 1. Core crate (pure unit + private D-Bus/PTY service tests; no display)
cd core && TMPDIR=/tmp nice -n 15 ionice -c3 cargo test --locked --lib --test units --test services
cd ..

# 2. QML desktop app tests, contract verification, and clippy
cd island-qml && nice -n 15 ionice -c3 cargo clippy --locked --all-targets -- -D warnings
cd island-qml && nice -n 15 ionice -c3 cargo test --locked --all-targets
cd ..

# 3. Node V8 semantic tests for the P8 QML JS models + Python helper tests
bash island-qml/probe/p8live/run-model-tests.sh
python3 -m unittest discover -s island/tests -p 'test_*.py'

# 4. Offscreen Plasma notch widget QML tests (use explicit Qt 6 qmltestrunner path)
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input island/qmltests     # Arch
# QT_QPA_PLATFORM=offscreen /usr/lib64/qt6/bin/qmltestrunner -input island/qmltests # Fedora
```

- `core/` tests use real private Unix/TCP sockets, `dbus-daemon`, and PTYs in `TMPDIR=/tmp` (kept short so UNIX
  socket paths stay under 108 bytes). Packages needed for `--test services`:
  `dbus python-gobject pipewire pipewire-audio wireplumber` on Arch, or
  `dbus-daemon python3-gobject-base pipewire wireplumber pipewire-utils` on Fedora.
- `export_contract_json_file` in `core/src/contract/registry.rs` is `#[ignore]`d and regenerates
  `island-qml/assets/contract.json` when contracts change; `contract_json_matches_core_types` in `island-qml`
  fails if the checked-in JSON drifts from `core`.
- **Phase gates (historical).** The sequential `gate-p2.sh`..`gate-p10.sh` harnesses, their verifiers and the
  per-phase probes were one-off tools for the QML port. They are archived (unmaintained) under
  `docs/history/scripts/island-qml/` and are no longer expected to run; current checks are the gates in
  `scripts/precheck.sh` below. (The archives covered core + QML builds, `qmllint`, fake-`HOME`
  cutover/rollback, repeat-capture stability + WCAG Latte contrast, and private nested
  `kwin_wayland --virtual` compositor checks.)
- `scripts/precheck.sh` runs the core, QML, JS model, notch QML, cutover, Python, and secret-scan checks in
  one pass (`--fast` skips Rust compilation steps). `scripts/fedora-container-check.sh` tests a clean
  `git archive HEAD` build inside a Fedora Docker container.

---

## UNVERIFIED — Items requiring your real desktop

Automated P2–P10 gates verified the builds, contracts, core services, settings round-trip compatibility,
private headless `kwin_wayland --virtual` rendering/input masks, and isolated fake-HOME install/rollback. The
following require your real KDE Plasma desktop:

1. **Real blur pixels (`KWindowEffects::enableBlurBehind`)**: private headless `kwin_wayland --virtual` lacks
   physical shader compositing; confirm frosted blur behind the notch, island, and side buttons looks right.
2. **Physical display pacing & refresh rate**: VRR / high-refresh pacing during morphs and view swipes.
3. **Fractional scaling (`dpr != 1.0`)**: input-region mask and rounded blur alignment on fractional-scaled outputs.
4. **Multi-monitor geometry & notch relocation**: moving across monitors, maximized-window panel relocation
   (`anchor-client-qml.py moved`), and per-monitor notch rendering.
5. **Real `hermes` CLI inside the embedded terminal**: interactive TUI rendering, keybindings, copy/paste, and
   session survival across close/reopen.
6. **System tray under real Plasma (`StatusNotifierWatcher`)**: icon rendering and menu actions.
7. **Plasma panel widget hand-off (`local.hermes.island.notch3`)**: click/hover hand-off via `anchor-client.py`
   -> `panel.sock` and `local.hermes.Monolith` D-Bus companion/copy/shelf signals on `plasmashell`.
