#!/usr/bin/env bash
set -euo pipefail
scripts=$(cd -- "$(dirname -- "$0")" && pwd)
qml=$(cd -- "$scripts/.." && pwd)
repo=$(dirname -- "$qml")
base=${MONOLITH_SCRATCH:-${XDG_CACHE_HOME:-$HOME/.cache}/monolith-qml-port}
mkdir -p "$base"
run=$(mktemp -d "$base/p5-XXXXXX")
export CARGO_BUILD_JOBS=6 TMPDIR=/tmp
limited=(systemd-run --user --scope -q -p MemoryMax=12G -p MemoryHigh=10G nice -n 15 ionice -c3)
if [[ ${1:-} != --runtime-only ]]; then
    cargo fmt --check --manifest-path "$qml/Cargo.toml"
    "${limited[@]}" cargo clippy --locked --all-targets --manifest-path "$qml/Cargo.toml" -- -D warnings
    "${limited[@]}" cargo test --locked --all-targets --manifest-path "$qml/Cargo.toml"
    "${limited[@]}" cargo build --locked --manifest-path "$qml/Cargo.toml"
    "${limited[@]}" cargo build --locked --offline --manifest-path "$qml/probe/Cargo.toml"
    /usr/lib/qt6/bin/qmllint -W 0 -I "$qml/target/cxxqt/qml_modules" "$qml"/qml/views/Terminal{View,Gate}.qml
fi
printf 'P5 evidence: %s\n' "$run"
mkdir -m 700 "$run"/{home,config,data,cache,state,runtime,xdg,shots}
# Short private path to stay below sockaddr_un.sun_path (even with a long artifact dir).
private_base=${XDG_CACHE_HOME:-$HOME/.cache}
mkdir -p "$private_base"
short=$(mktemp -d "$private_base/p5-qml.XXXXXX")
trap '[[ -z ${app:-} ]] || { kill "$app" 2>/dev/null || true; wait "$app" || true; }; [[ -z ${kwin:-} ]] || { kill "$kwin" 2>/dev/null || true; wait "$kwin" || true; }; [[ -z ${bus:-} ]] || { kill "$bus" 2>/dev/null || true; wait "$bus" || true; }; rm -rf "$short"; findmnt /run/user/1000/doc >/dev/null' EXIT
home=$run/home
mkdir -p "$home/.hermes/hermes-agent/"{.hermes/bin,pm,hermes_cli} "$home/.hermes/skins"
printf '#!/bin/sh\nexec /usr/bin/python3\n' > "$home/.hermes/hermes-agent/.hermes/bin/hermes"
printf 'def selected_venv(r): return r\ndef site_packages(v): return v\n' > "$home/.hermes/hermes-agent/pm/environments.py"
printf 'def load_config_readonly(): return {}\n' > "$home/.hermes/hermes-agent/hermes_cli/config.py"
printf 'class _S:\n name="scratch"\n def get_color(self,k,f): return f\ndef init_skin_from_config(c): pass\ndef get_active_skin(): return _S()\n' > "$home/.hermes/hermes-agent/hermes_cli/skin_engine.py"
socket=p5-virtual-$$
seat=p5-private-seat
printf '%s' "$seat" > "$short/seat-token"
private=(env -i PATH=/usr/bin:/bin "HOME=$home" LANG=C.UTF-8 QT_FORCE_STDERR_LOGGING=1
    "XDG_RUNTIME_DIR=$short" "XDG_CONFIG_HOME=$run/config" "XDG_DATA_HOME=$run/data"
    "XDG_STATE_HOME=$run/state" "XDG_CACHE_HOME=$run/cache" "DBUS_SESSION_BUS_ADDRESS=unix:path=$short/bus"
    "MONOLITH_SEAT_TOKEN=$seat" "MONOLITH_PRIVATE_RUNTIME=$short" "MONOLITH_SCRATCH=$private_base"
    "MONOLITH_CONFIG_DIR=$run/config" "MONOLITH_DATA_DIR=$run/data"
    "MONOLITH_RUNTIME_DIR=$short" "MONOLITH_REPO_ROOT=$repo" HERMES_ISLAND_TEST=1)
"${private[@]}" dbus-daemon --session --address="unix:path=$short/bus" --nofork --nosyslog > "$run/bus.log" 2>&1 &
bus=$!
hermes-wait file "$short/bus" 15
"${private[@]}" QT_QPA_PLATFORM=offscreen kwin_wayland --virtual --socket "$socket" --width 1280 --height 800 --no-lockscreen --no-global-shortcuts --no-kactivities > "$run/kwin.log" 2>&1 &
kwin=$!
hermes-wait file "$short/$socket" 25
seat_env=("${private[@]}" "WAYLAND_DISPLAY=$socket" QT_QPA_PLATFORM=wayland)
cd "$run/shots"
"${seat_env[@]}" "$qml/target/debug/monolith-qml-island" --test-instance --fixture-pty --data-dir "$run/data" --ui island --test-mode p5-terminal > "$run/app.log" 2>&1 &
app=$!
log() { hermes-wait log "$run/app.log" "$1" 12; }
probe() { "${seat_env[@]}" "$qml/probe/target/debug/monolith-qml-probe" "$@" > "$run/probe.log" 2>&1; }
log P5_READY
probe --pointer-inject 'pill:640,18'
log 'P5_OPEN 1 [1-9][0-9]*'
first=$(grep -oE 'P5_PID [0-9]+' "$run/app.log" | cut -d' ' -f2)
# Draft "echo p5draft" via actual seat keys, without Return.
probe --key-inject '18;46;35;24;57;25;6;32;19;30;33;20'
log 'P5_CLOSED'
log "P5_OPEN 2 $first"
probe --key-inject '28'
log 'P5_CAPTURES'
# exit -> delayed respawn -> different PID. Then clean Qt shutdown with a live PTY.
probe --key-inject '18;45;23;20;28'
log 'P5_RESPAWN [1-9][0-9]*'
second=$(grep -oE 'P5_PID [0-9]+' "$run/app.log" | tail -n 1 | cut -d' ' -f2)
[[ $first != "$second" ]]
probe --key-inject '18;46;35;24;57;25;6;31;35;22;20;32;24;17;49;28'
log 'QML_TEST_DONE ok=true'
wait "$app"
app=
[[ ! -d /proc/$second ]] || { printf 'PTY PID %s survived shutdown\n' "$second" >&2; exit 1; }
hermes-sheet sheet "$run/p5-sheet.png" p5-dark.png p5-light.png
findmnt /run/user/1000/doc >/dev/null
printf 'P5 seat draft, respawn %s -> %s, and PTY shutdown: PASS\n' "$first" "$second"
printf 'GATE P5: PASS\n'
