# Setting up Monolith

This covers a fresh install on KDE Plasma 6 (Wayland), day-to-day use, updating, and common troubleshooting.

Supported: Arch/CachyOS and Fedora KDE (Plasma 6, Wayland). Other distros provide the same Qt 6 and KDE
Frameworks 6 libraries under different package names; `scripts/install-deps.sh` prints the required pieces if
it does not recognize your distro.

## 1. Dependencies

From a clone of the repo:

```sh
scripts/install-deps.sh --print           # shows the command for your distro, runs nothing
scripts/install-deps.sh                   # runs it (through sudo)
scripts/install-deps.sh --with-optional   # also installs the per-feature tools in the table below
```

It reads `/etc/os-release` and runs `pacman` on Arch/CachyOS or `dnf` on Fedora. The commands are:

```sh
# Arch / CachyOS
sudo pacman -S --needed rust base-devel cmake qt6-base qt6-declarative qt6-wayland layer-shell-qt \
  kwindowsystem woff2 python kpackage qt6-tools

# Fedora KDE
sudo dnf install gcc gcc-c++ make cmake pkgconf rust cargo qt6-qtbase-devel qt6-qtdeclarative-devel \
  qt6-qtwayland layer-shell-qt-devel kf6-kwindowsystem-devel woff2-tools lld python3 kf6-kpackage qt6-qttools
```

Why each piece is needed:

- **Runtime libraries** (linked by `monolith-qml-island`): Qt 6 (`Core`, `Gui`, `Quick`, `QuickControls2`,
  `Widgets`, `DBus`, `Network`, `OpenGL`, `WaylandClient`), `LayerShellQt`, `KF6WindowSystem`, Wayland client,
  and D-Bus. On prebuilt release binaries without building from source, you do not need `rust`, `cmake`,
  `woff2`, or `-devel` headers — just the runtime Qt 6 / LayerShellQt / KF6WindowSystem libraries plus
  `python`/`kpackage`/`qt6-tools`.
- **Build-only tools**: `rust`/`cargo`, C/C++ compiler + `make` + `cmake` + `pkgconf` (CXX-Qt, `qmake6` for the
  native QML terminal module, and native crates), Qt 6 / KF6 / LayerShellQt headers, and `woff2_decompress`
  (converts the bundled Open Runde `.woff2` fonts into `.ttf` at build time), and a linker other than GNU
  `ld.bfd` (CXX-Qt picks `lld`, `gold` or `mold`; Arch's `binutils` has `gold`, Fedora needs `lld`).
- **Notch & helpers**: `kpackagetool6` (`kpackage` / `kf6-kpackage`) installs the Plasma widget. Qt 6
  tools (`qt6-tools` / `qt6-qttools`) are development-only: `qmltestrunner`, `qmllint` and `qmlcachegen`
  from them run the QML tests and lint; the app itself talks to KWin and PlasmaShell over D-Bus directly,
  with no external command-line helper.

You also need [Hermes Agent](https://hermes-agent.nousresearch.com) installed and working in a normal
terminal, since that is what the island's terminal runs.

Optional extras (`--with-optional` installs all of them):

| Arch package | Fedora package | Feature |
|---|---|---|
| `pipewire`, `pipewire-pulse`, `pipewire-audio`, `libpulse` | `pipewire-utils`, `pulseaudio-utils` | Volume mixer, mic mute, equalizer, timer sound (`pactl`, `pw-record`, `pw-play`, `paplay`) |
| `libcanberra`, `sound-theme-freedesktop` | `libcanberra-gtk3`, `sound-theme-freedesktop` | Notification and timer sounds |
| `power-profiles-daemon` | `tuned-ppd` (installed by default) | Power profile button |
| `pacman-contrib` (`checkupdates`), `paru` | built-in (`dnf`) | Updates app |
| `bluez`, `bluez-utils` | `bluez` | Bluetooth status |
| `libkscreen`, `spectacle`, `fontconfig`, `xdg-utils` | `libkscreen`, `spectacle`, `fontconfig`, `xdg-utils` | Screen list (`kscreen-doctor`), screenshot tile, font picker (`fc-list`), opening downloads (`xdg-open`) |

On Fedora, do not install `power-profiles-daemon` — Fedora KDE ships `tuned-ppd`, which conflicts with it.

## 2. Clone the repository

Clone it anywhere (examples below use `~/Hermes/Monolith`):

```sh
git clone https://github.com/sithex/Monolith.git ~/Hermes/Monolith
```

## 3. Build

```sh
cd ~/Hermes/Monolith/island-qml
nice -n 15 ionice -c3 cargo build --release --locked --bin monolith-qml-island
```

The first build compiles `core` (`monolith-core`), Qt/C++ bindings via CXX-Qt, and the native QML terminal
module, producing `island-qml/target/release/monolith-qml-island`. Rebuilds only recompile changed crates.

## 4. Install the Plasma notch widget

Install the Plasma widget and add it to a horizontal panel:

```sh
kpackagetool6 -t Plasma/Applet -i ~/Hermes/Monolith/island/plasma-anchor
case "$XDG_STATE_HOME" in
  /*) monolith_state="$XDG_STATE_HOME/monolith" ;;
  *) monolith_state="$HOME/.local/state/monolith" ;;
esac
(umask 077; mkdir -p "$monolith_state")
ln -sf ~/Hermes/Monolith/island-qml/scripts/anchor-client-qml.py "$monolith_state/anchor-client.py"
```

Right-click the panel, choose **Add or Manage Widgets**, find **Hermes Island Notch**, and place it (typically
in the center of a top horizontal panel). On future QML updates to `island/plasma-anchor/`, upgrade with
`kpackagetool6 -t Plasma/Applet -u ~/Hermes/Monolith/island/plasma-anchor` (and restart Plasma or re-add the
widget if Plasma caches the old QML).

## 5. First run

```sh
~/Hermes/Monolith/island-qml/scripts/run-qml.sh --overlay --ui island
```

Click the notch in your panel to expand the island onto the Hermes terminal.

With **Settings → General → Terminal** left empty, the island runs `hermes chat --tui` from your `PATH`.
Custom launch commands take an executable and arguments directly (**not a shell**: `~`, `$HOME`, pipes, and
aliases are passed literally — use absolute paths). Changes apply the next time a terminal starts.

## 6. Autostart on login

The recommended way to configure autostart, update the panel helper symlink, start the island, and verify
health (with automatic backup + rollback on failure) is:

```sh
~/Hermes/Monolith/island-qml/scripts/install.sh --dry-run
~/Hermes/Monolith/island-qml/scripts/install.sh --yes
```

Or enable **Start at login** in the tray menu, or write `~/.config/autostart/hermes-island.desktop` by hand:

```ini
[Desktop Entry]
Type=Application
Name=Monolith
Comment=Monolith dynamic island overlay
Exec="/home/YOU/Hermes/Monolith/island-qml/scripts/run-qml.sh" --overlay --ui island
Path=/home/YOU/Hermes/Monolith
Terminal=false
X-KDE-autostart-phase=2
```

Replace `YOU` with your username (`.desktop` files do not expand `~`). See
[island-qml/INSTALL.md](island-qml/INSTALL.md) for status and rollback details.

## Using it & data directories

- **Click the notch** to open or collapse the island. Collapsing keeps the terminal PTY alive.
- **Hover the notch** for hover feedback / preview.
- **App grid** sits behind the terminal; hold a tile or open `⋯` to reorder/hide tiles.
- **Tray icon** provides Show/Hide, Do Not Disturb, Game mode, Restart Monolith, Restart terminal, Restart
  Plasma panel, Open folder/data, View log (`~/.local/state/monolith/monolith.log`), Start at login, and Quit.

User data lives in:

- `~/.config/monolith/` (`settings.json`, `layout.json`, `appearance.json`)
- `~/.local/state/monolith/` (`status.json`, `shelf.json`, `scratchpad.json`, `palette-usage.json`, clipboard history, lyrics/calendar cache, `anchor-client.py`, `monolith.log`)

Absolute `XDG_CONFIG_HOME` / `XDG_STATE_HOME` override those base directories. Runtime sockets/locks live in
`.island-data-overlay/`.

Versions before 5.3.0 kept this data in `.island-data-overlay/` inside the checkout. Monolith no longer copies it
for you, and never deletes it. To bring it over, quit Monolith, copy `settings.json`, `layout.json` and
`appearance.json` from there to `~/.config/monolith/`, and copy your other saved data to
`~/.local/state/monolith/`. Leave the sockets, locks, `status.json` and `click.wav` behind.

## Updating

```sh
cd ~/Hermes/Monolith
git pull
~/Hermes/Monolith/island-qml/scripts/install.sh --yes
```

`install.sh` builds in `--release --locked`, runs self-tests, backs up your previous autostart/anchor setup,
restarts the island cleanly, and rolls back automatically if the health check fails. If you build manually with
`cargo build --release --locked --bin monolith-qml-island`, restart Monolith from the tray icon afterwards.

## Troubleshooting

- **Clicking the notch does nothing.** Check `pgrep -a monolith-qml-island`, verify
  `~/.local/state/monolith/anchor-client.py` links to `island-qml/scripts/anchor-client-qml.py`, and test the
  socket helper directly with `python3 ~/Hermes/Monolith/island-qml/scripts/anchor-client-qml.py pin`.
- **"Cannot bind ingest socket" after an unclean crash.** Confirm no `monolith-qml-island` process is running,
  then delete `.island-data-overlay/ingest.sock` and relaunch.
- **Terminal shows an error instead of Hermes.** Check `which hermes` and set an absolute path in
  Settings → General → Terminal if `hermes` is outside the login `PATH`.
- **No blur or wrong window placement.** Monolith requires KDE Plasma / KWin on Wayland (`kwin_wayland` +
  `LayerShellQt` + `KF6WindowSystem`).

## Development

See [island-qml/INSTALL.md#testing](island-qml/INSTALL.md#testing) for all unit, service, QML, and gated
compositor test commands (`core/`, `island-qml/`, `island/qmltests/`, `scripts/precheck.sh`, and
`scripts/fedora-container-check.sh`). The old one-off phase gates and probes (`gate-p*.sh`, `verify-p*.py`)
are archived, unmaintained, under `docs/history/scripts/island-qml/`.

If you change commands or contract types under `core/src/contract/`, regenerate `island-qml/assets/contract.json`:

```sh
cd core && cargo test --locked --lib export_contract_json_file -- --ignored
```
