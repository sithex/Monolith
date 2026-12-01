# Monolith

A Dynamic Island for KDE Plasma, built around a Hermes Agent terminal.

Monolith lives in a small notch on the Plasma panel and shows the clock and date. Hover it and it shows you
what's playing. Click it and it grows into a panel with a full Hermes chat on the home page and an app grid
behind it. Click the notch again and it shrinks back. The terminal keeps running while it's collapsed, so a
long agent task survives being put away.

Monolith runs natively on Qt 6 / QML with a Rust core (`core/`) since v6.0.0 (releases up to 5.4.1 used Tauri 2
with WebKitGTK), and the notch is a native Plasma widget.

## What's in it

- **Hermes terminal.** A native QML terminal backed by a real PTY running Hermes. It picks up your Hermes skin
  colours, and you can set the exact launch command in Settings. Links that Hermes prints (OSC 8) open in your
  browser; only `http`/`https` links are allowed.
- **Notifications in the notch.** Desktop notifications drop out of the notch as a card, with a timer bar and a
  close button, and can replace KDE's own popups. You pick the sound, globally or per app, with a preview button.
  Agent approval prompts can show up there too.
- **AI Agents.** Two pages:
  - **Live** follows the Hermes session that's running right now: model, context use, cache, the current
    turn, recent tool steps and subagents. It needs the optional
    [`habby-metrics`](hermes-plugin/habby-metrics) Hermes plugin (local only, `install.sh` /
    `uninstall.sh`).
  - **Usage** shows token and cost history, session lists and 5-hour block history.
  - Both pages also read Claude Code (CLI, VS Code and Desktop) sessions, read-only: no message text ever
    leaves its log files. See [docs/agent-live.md](docs/agent-live.md) and
    [docs/claude-code-usage.md](docs/claude-code-usage.md).
- **System monitor.** CPU, memory, GPU and disk, plus a **Processes** tab: per-app CPU, memory and GPU use. You
  can end or force-kill your own processes, after a confirm step.
- **Apps.** Now Playing (any MPRIS player, with synced lyrics and a live equalizer), timer, calendar from an ICS
  link, scratchpad, recent downloads, clipboard history, a volume mixer, brightness, package updates (pacman/paru
  and Fedora's dnf5) and a launcher for your installed desktop apps.
- **Side buttons.** Round buttons along the island's edges that run quick actions: play/pause, Do Not Disturb,
  mic mute, power profile, keep-awake, screenshot, colour picker, open a desktop app, or jump straight to an
  app. A layout editor sets where they go.
- **Notch companions.** A small animated character sits in the notch and watches your pointer. There are
  thirteen companions to choose from (plus Null): Blob, Isaac, Companion Cube, Nurgling, Hollow Knight, Frog,
  Necron Warrior, Necron Overlord, Canoptek Scarab, Eye of Sauron, Mushroom and Sonichu.
  [docs/notch-companion-characters.md](docs/notch-companion-characters.md) explains how to add your own.
- **Settings.** Eight sections in a labelled rail on the left: General, Appearance, Notch, Companion,
  Notifications, Apps, Terminal and Advanced. A search box at the top finds any setting and jumps to it.
  Every setting has a control, and you can export and import your settings as a backup.
- **Customisation.** Colour schemes, including a custom one and one that follows your Hermes skin, plus size
  presets, glass/blur strength and notch colours. You can rearrange the launcher iPhone-style: hold a tile and
  drag.

Clipboard history, lyrics, the equalizer and the Live metrics plugin are off until you turn them on.

## Platform

Linux only, and really KDE Plasma 6 on Wayland only. Monolith leans on KWin for blur and layer-shell placement
and on Plasma for the notch widget, and it reads the desktop through D-Bus, PipeWire and `/proc`. Tested on
CachyOS/Arch and Fedora 45 KDE. `scripts/install-deps.sh` installs the build and runtime dependencies on either
one; [instructions.md](instructions.md) has the `pacman` and `dnf` commands it runs.

## Getting it running

### Download a release

Each [release](https://github.com/sithex/Monolith/releases) has a prebuilt `monolith-qml-island` binary for
x86_64 Linux. It needs glibc 2.43 or newer (current Arch, CachyOS and Fedora) plus the Qt 6 / KF6 runtime
libraries from [instructions.md](instructions.md), and a checkout of the repository at the same tag for
`run-qml.sh`, the notch widget and the helper scripts:

```sh
git clone --branch v6.0.0 https://github.com/sithex/Monolith.git ~/Hermes/Monolith
cd ~/Hermes/Monolith
mkdir -p island-qml/target/release
tar -xzf ~/Downloads/monolith-v6.0.0-x86_64-linux.tar.gz -C island-qml/target/release
island-qml/scripts/run-qml.sh --overlay --ui island
```

The release notes list the binary's SHA-256 checksum.

### Build it yourself

```sh
git clone https://github.com/sithex/Monolith.git ~/Hermes/Monolith
cd ~/Hermes/Monolith
scripts/install-deps.sh
cd island-qml
cargo build --release --locked --bin monolith-qml-island
cd ..
island-qml/scripts/run-qml.sh --overlay --ui island
```

Either way, then install the notch widget and add it to your panel. [instructions.md](instructions.md) walks
through setup, autostart (`island-qml/scripts/install.sh`), updating and troubleshooting.

Settings, layout and appearance are saved in `~/.config/monolith/`; history, calendar data, status and
logs are in `~/.local/state/monolith/`. Absolute `XDG_CONFIG_HOME` and `XDG_STATE_HOME` values override the
base directories. Back up both folders while Monolith is stopped. Deleting or re-cloning the checkout
keeps your data; removing both folders after uninstalling also erases it. Existing `.island-data-overlay/`
installs migrate automatically on first start (with verification and `MOVED-TO-XDG.txt`); see
[instructions.md](instructions.md) for details.

## Layout

| Path | What's there |
|---|---|
| `island-qml/` | Qt 6 / QML desktop island (`monolith-qml-island`) using CXX-Qt and a native QML terminal |
| `core/` | Rust core (`monolith-core`): settings, contracts, PTY, state machine/actor, and system integrations |
| `island/plasma-anchor/` | The Plasma notch widget (QML) |
| `island/*.py` | Helpers the notch and the theme sync call |
| `hermes-plugin/habby-metrics/` | Optional Hermes plugin that feeds AI Agents → Live (local files only) |
| `docs/` | Feature notes: Agent Live, Claude Code usage, notch companions, voice controls |
| `docs/history/` | Historical build logs from Tauri/5.x and the QML port (paths/runtimes in them reflect earlier builds) |

## Tests and secrets hook

See [testing and install/rollback](island-qml/INSTALL.md#testing).
Enable the tracked pre-commit hook from the repository root:

```sh
git config core.hooksPath .githooks
bash scripts/check-secrets.sh          # staged changes
bash scripts/check-secrets.sh --all    # every tracked index blob
bash scripts/tests/check-secrets.sh    # isolated hook regression checks
```

The hook reads the complete staged versions of added, copied, renamed, modified and
mode-changed files, selected by `git diff --cached`; unstaged edits cannot hide a staged
secret. `--all` also checks unchanged tracked files. Symlink targets are scanned as text,
without following them. It detects private-key headers, GitHub/OpenAI/Anthropic/Slack/AWS
tokens, `.env` and `.env.*` files, `100.x.y.z` addresses, and absolute Linux/macOS home
paths (including the committer's own paths, so results are consistent across machines).
Reports contain file/line/category and `[REDACTED]`, never matching values. Exit 1 means
findings; exit 2 or another nonzero status means the scan could not complete.

`scripts/secrets-allowlist.txt` contains one POSIX extended regex per line, with blank
lines and `#` comments ignored. Rules match `repository/path:category:matched-value`;
anchor both ends and scope exceptions to exact synthetic fixtures. Exceptions apply
per finding, so an allowed path cannot hide a token on the same line. The staged
allowlist is used too. Do not allowlist real credentials. Historical findings remain
visible to `--all`; they do not block commits that do not change those files.

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).

- Monolith began as a fork of Ripple (MIT), whose notice is kept in [LICENSE-RIPPLE](LICENSE-RIPPLE).
- Bundled UI icons (`island-qml/assets/icon-glyphs.json`) are glyphs from Framework7 Icons (MIT), documented in
  [LICENSE-FRAMEWORK7-ICONS](LICENSE-FRAMEWORK7-ICONS).
- Bundled UI fonts (`island-qml/assets/fonts/OpenRunde-*.woff2`) are Open Runde (Copyright 2023 Laurids Kern).
