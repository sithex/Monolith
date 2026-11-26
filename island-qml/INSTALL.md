# Monolith Qt/QML Cutover & Rollback Guide

This guide explains how to check status, preview changes, switch the live desktop island from **Tauri** (`hermes-island`) to **Qt/QML** (`monolith-qml-island`), and roll back immediately if anything feels off.

All commands below use **fish** shell syntax.

---

## What the cutover touches (and what it never touches)

- **Shared data directories (never moved, deleted, or overwritten):**
  - `~/.config/monolith/` (`settings.json`, `layout.json`, `appearance.json`)
  - `~/.local/state/monolith/` (`status.json`, `shelf.json`, `scratchpad.json`, `lyrics-cache`, `monolith.log`)
  Both Tauri and QML share the exact same schemas and preserve unknown keys, so your settings stay intact across cutover and rollback.
- **Swapped targets:**
  - `~/.config/autostart/hermes-island.desktop` (and `systemctl --user daemon-reload` for `app-hermes\x2disland@autostart.service`)
  - `~/.local/state/monolith/anchor-client.py` (symlink to `island-qml/scripts/anchor-client-qml.py` so Plasma notch clicks launch QML)
- **Safety locks on every script:**
  - `--dry-run` prints every planned step and touches nothing.
  - Running for real **requires** `--i-am-nick` **and** an attached interactive terminal.

---

## 1. Check current status or preview (dry-run)

```fish
# Preview without touching or probing anything
./island-qml/scripts/status.sh --dry-run
./island-qml/scripts/install.sh --dry-run
./island-qml/scripts/rollback.sh --dry-run

# Read real status (active app, versions, backup list)
./island-qml/scripts/status.sh --i-am-nick
```

---

## 2. Cut over to Qt/QML

Run from your Monolith checkout in an interactive terminal (note: restarting the island restarts the embedded Hermes session inside the notch terminal, so run this from an external terminal like Konsole):

```fish
./island-qml/scripts/install.sh --i-am-nick
```

What `install.sh` does:
1. Builds `monolith-qml-island` in `--release` mode (`CARGO_BUILD_JOBS=16`).
2. Runs unit tests + an isolated offscreen bridge self-test before touching anything live.
3. Creates a verified backup in `~/Hermes/Backups/monolith-cutover/<UTC-timestamp>/` containing:
   - `files/hermes-island` (the running/built Tauri binary)
   - `files/hermes-island.desktop` (original autostart entry)
   - `files/anchor-client.py` / `anchor-client.py.target` (original panel helper link/target)
   - `config-snapshot/` (read-only snapshot of `settings.json`, `layout.json`, `appearance.json`)
   - `manifest.json`, `SHA256SUMS`, and `journal.log`
4. Stops the Tauri island cleanly.
5. Swaps the autostart entry and `anchor-client.py` symlink to QML and reloads `systemd --user`.
6. Starts QML and health-checks **all four**: `status.json`, `panel.sock`, live process PID/binary, and mapped window bounds.
7. **Auto-rolls back** immediately if any health check fails.

---

## 3. Instant rollback to Tauri

If you want to return to Tauri at any time — even if the QML app is hung or an install was interrupted mid-way:

```fish
./island-qml/scripts/rollback.sh --i-am-nick
```

To restore a specific backup timestamp (listed by `status.sh --i-am-nick`):

```fish
./island-qml/scripts/rollback.sh --i-am-nick --backup 20261125T153000Z
```

What `rollback.sh` does:
1. Verifies `SHA256SUMS` on the selected backup before touching anything.
2. Stops QML (`SIGTERM`, escalating to `SIGKILL` if hung).
3. Restores the exact autostart desktop entry, `anchor-client.py` symlink, and Tauri binary (if missing/changed) from `manifest.json`, without touching your shared settings or state data.
4. Reloads `systemd --user`, restarts Tauri, and verifies Tauri health.
5. It is idempotent and safe to run more than once.

---

## UNVERIFIED — Items requiring your real desktop

Automated P2–P10 gates verified the build, contract, settings round-trip, private headless `kwin_wayland --virtual` rendering/input masks, and isolated fake-HOME cutover/rollback. The following require your real KDE Plasma desktop:

1. **Real blur pixels (`KWindowEffects::enableBlurBehind`)**: private headless `kwin_wayland --virtual` lacks real physical shader compositing inspection; confirm frosted blur behind the notch, island, and side buttons looks right on your real monitors.
2. **GPU frame pacing & refresh rate**: physical 144 Hz / VRR display pacing and tear-free motion during open/close morphs and view swipes (private KWin used `--virtual` software/offscreen frames).
3. **Fractional scaling (`dpr != 1.0`)**: input-region mask and rounded blur alignment at your real fractional display scale.
4. **Multi-monitor geometry & notch relocation**: moving across monitors, maximized-window floating/docking (`anchor-client.py moved`), and per-monitor notch rendering on your real multi-monitor layout.
5. **Real `hermes` CLI inside the embedded terminal**: interactive TUI rendering, keybindings, copy/paste, and session survival across close/reopen (automated tests used safe shell fixtures, never real `hermes`).
6. **System tray under real Plasma (`StatusNotifierWatcher`)**: tray icon rendering, tooltip updates, and menu actions (`Show/Hide`, `DND`, `Game mode`, `Start at login`, `Restart`, `Quit`).
7. **Plasma panel widget hand-off (`local.hermes.island.notch3`)**: real click/hover hand-off via `anchor-client.py` -> `panel.sock` and `local.hermes.Monolith` D-Bus companion/copy-progress/shelf signals on `plasmashell`.
