#!/usr/bin/env bash
set -euo pipefail
scripts=$(cd -- "$(dirname -- "$0")" && pwd)
source "$scripts/wait-helper.sh"
qml=$(cd -- "$scripts/.." && pwd)
repo=$(dirname -- "$qml")
base=${MONOLITH_SCRATCH:-${XDG_CACHE_HOME:-$HOME/.cache}/monolith-qml-port}
mkdir -p "$base"
run=$(mktemp -d "$base/p5-XXXXXX")
export CARGO_BUILD_JOBS=6 TMPDIR=/tmp
limited=(systemd-run --user --scope -q -p MemoryMax=12G -p MemoryHigh=10G nice -n 15 ionice -c3)
mode=FULL
build=1
case ${1:-} in
    '') ;;
    --runtime-only) mode=RUNTIME-ONLY; build=0 ;;
    --full-runtime) build=0 ;;
    *) printf 'usage: %s [--runtime-only | --full-runtime]\n' "$0" >&2; exit 2 ;;
esac
if [[ $build == 0 && $mode == FULL ]]; then mode=FULL-RUNTIME; fi
printf '[gate-p5] %s\n' "$mode"
export CXX_QT_EXPORT_DIR="$qml/target/cxxqt"
if [[ $build == 1 ]]; then
    cargo fmt --check --manifest-path "$qml/Cargo.toml"
    "${limited[@]}" cargo clippy --locked --features test-probes --all-targets --manifest-path "$qml/Cargo.toml" -- -D warnings
    "${limited[@]}" cargo test --locked --features test-probes --all-targets --manifest-path "$qml/Cargo.toml"
    "${limited[@]}" cargo build --locked --features test-probes --manifest-path "$qml/Cargo.toml"
    "${limited[@]}" cargo build --locked --offline --manifest-path "$qml/probe/Cargo.toml"
    /usr/lib/qt6/bin/qmllint -W 0 -I "$qml/target/cxxqt/qml_modules" "$qml"/qml/views/Terminal{View,Gate}.qml
fi
printf 'P5 evidence: %s\n' "$run"
mkdir -m 700 "$run"/{home,config,data,cache,state,runtime,xdg,shots}
# Short private path to stay below sockaddr_un.sun_path (even with a long artifact dir).
private_base=${XDG_CACHE_HOME:-$HOME/.cache}
mkdir -p "$private_base"
short=$(mktemp -d "$private_base/p5-qml.XXXXXX")
cleanup() {
    local rc=$?
    trap - EXIT
    for pid in "${app:-}" "${seat_pid:-}" "${kwin:-}" "${bus:-}"; do
        [[ -z $pid ]] || { kill "$pid" 2>/dev/null || true; wait "$pid" || true; }
    done
    if [[ $rc != 0 ]]; then /usr/bin/python3 "$scripts/p5-processes.py" "$run" cleanup || true; fi
    rm -rf "$short"
    findmnt /run/user/1000/doc >/dev/null || rc=1
    exit "$rc"
}
trap cleanup EXIT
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
monolith_wait file "$short/bus" 15
"${private[@]}" QT_QPA_PLATFORM=offscreen kwin_wayland --virtual --socket "$socket" --width 1280 --height 800 --no-lockscreen --no-global-shortcuts --no-kactivities > "$run/kwin.log" 2>&1 &
kwin=$!
monolith_wait file "$short/$socket" 25
seat_env=("${private[@]}" "WAYLAND_DISPLAY=$socket" QT_QPA_PLATFORM=wayland)
cd "$run/shots"
app_bin="$qml/target/debug/monolith-qml-island"
log() { monolith_wait log "$run/app.log" "$1" 12; }
probe() { "${seat_env[@]}" "$qml/probe/target/debug/monolith-qml-probe" "$@" >> "$run/probe.log" 2>&1; }
seat_sequence=0
seat_input() {
    printf '%s\n' "$*" >&"${SEAT[1]}"
    seat_sequence=$((seat_sequence + 1))
    monolith_wait log "$run/seat.log" "^P5_SEAT_ACK $seat_sequence\$" 5
}
keys() {
    if [[ $mode == RUNTIME-ONLY ]]; then probe --key-inject "$1"; else seat_input keys "$1"; fi
}
click() { seat_input move "$1" "$2"; seat_input press; seat_input release; }
drag() { seat_input move "$1" "$2"; seat_input press; seat_input move "$3" "$4"; seat_input release; }
if [[ $mode != RUNTIME-ONLY ]]; then
    xml=${P5_FAKE_INPUT_XML:-/usr/share/plasma-wayland-protocols/fake-input.xml}
    wayland-scanner client-header "$xml" "$run/fake-input-client.h"
    wayland-scanner private-code "$xml" "$run/fake-input.c"
    cc -Wall -Wextra -Werror -I "$run" "$scripts/p5-seat.c" "$run/fake-input.c" -lwayland-client -o "$run/p5-seat"
    # Bind the fake device before Qt connects, and retain it for both instances.
    coproc SEAT { exec "${seat_env[@]}" "$run/p5-seat" > "$run/seat.log"; }
    seat_pid=$SEAT_PID
    monolith_wait log "$run/seat.log" '^P5_SEAT_ACK 0$' 5
    # Capture actual backend opener argv, without running a browser (even privately).
    mkdir "$run/bin" "$short/replica" "$short/replica/island"
    cp "$repo/island/anchor-client.py" "$short/replica/island/"
    ln -s "$short" "$short/replica/.island-data-overlay"
    # Keep both shared opener paths inside the private fixture.
    printf '#!/bin/sh\n[ "$#" = 7 ] && [ "$6" = xdg-open ] || exit 99\nexec xdg-open "$7"\n' > "$run/bin/systemd-run"
    printf '#!/bin/sh\n[ "$#" = 1 ] || exit 99\nprintf "%%s\\n" "$1" >> "$P5_LINK_LOG"\n' > "$run/bin/xdg-open"
    chmod +x "$run/bin/"{systemd-run,xdg-open}
    touch "$run/links.log"
    anchor='{"output":"Virtual-1","panel":1,"widget":7,"native":true,"center":640,"top":0,"panelHeight":44,"left":0,"screenWidth":1280,"screenHeight":800,"screen":{"x":0,"y":0,"width":1280,"height":800},"pill":{"x":565,"y":4,"width":150,"height":36},"pillRadius":18}'
    fixture_env=("PATH=$run/bin:/usr/bin:/bin" "P5_LINK_LOG=$run/links.log" "MONOLITH_TEST_ANCHOR_JSON=$anchor")
    /usr/bin/python3 -c 'import json, shlex, sys; print(json.dumps({"terminalCommand": shlex.join(["/bin/bash", "--noprofile", "--norc", sys.argv[1], "p5 configured argv"])}))' \
        "$scripts/p5-terminal-fixture.sh" > "$run/config/settings.json"
    "${seat_env[@]}" "${fixture_env[@]}" "$app_bin" --test-instance --data-dir "$run/data" --ui island --test-mode p5-terminal-full > "$run/app.log" 2>&1 &
else
    "${seat_env[@]}" "$app_bin" --test-instance --data-dir "$run/data" --ui island --fixture-pty --test-mode p5-terminal > "$run/app.log" 2>&1 &
fi
app=$!
native_pin() {
    monolith_wait file "$short/panel.sock" 12
    "${seat_env[@]}" /usr/bin/python3 -I -S "$short/replica/island/anchor-client.py" pin 7 > "$run/pin.json"
    /usr/bin/python3 -c 'import json, sys; assert json.load(open(sys.argv[1]))["online"]' "$run/pin.json"
}
log P5_READY
if [[ $mode == RUNTIME-ONLY ]]; then probe --pointer-inject 'pill:640,18'; else native_pin; fi
log 'P5_OPEN 1 [1-9][0-9]*'
if [[ $mode != RUNTIME-ONLY ]]; then
    log P5_CUSTOM_ARGV_OK
    log 'P5_CHILD session [1-9][0-9]* [1-9][0-9]*'
fi
first=$(grep -oE 'P5_PID [0-9]+' "$run/app.log" | cut -d' ' -f2)
# Draft "echo p5draft" via actual seat keys, without Return.
keys '18;46;35;24;57;25;6;32;19;30;33;20'
log 'P5_CLOSED'
log "P5_OPEN 2 $first"
keys '28'
log 'P5_CAPTURES'
if [[ $mode != RUNTIME-ONLY ]]; then
    read -r rows cols < <(grep -oE 'P5_CAPTURES [0-9]+ [0-9]+' "$run/app.log" | cut -d' ' -f2-)
    # stty size, then p5 (both typed on the private seat).
    keys '31;20;20;21;57;31;23;44;18;28'
    log "P5_OUT .*${rows} ${cols}\\\\r\\\\n"
    # Cursor keys reach the PTY: "echo p5ab", Left Left, "x", Return -> p5xab (readline edit).
    keys '18;46;35;24;57;25;6;30;48;105;105;45;28'
    log 'P5_OUT .*p5xab\\r\\n'
    printf 'P5 cursor keys reach the PTY: PASS\n'
    keys '25;6;28'
    log 'P5_COLORS_OK [0-9a-f/]+'
    log 'P5_WIDTHS_OK'
    cells() {
        log "$1 [0-9 ]+"
        read -r x y dx dy < <(grep -oE "$1 [0-9 ]+" "$run/app.log" | cut -d' ' -f2-)
        read -r wx wy < <(/usr/bin/python3 -c 'import json,sys; b=json.load(open(sys.argv[1]))["bounds"]; print(b["x"], b["y"])' "$run/pin.json")
        x=$((x + wx + 1)); y=$((y + wy + 1))
    }
    hit() {
        click "$((x + $2 * dx + dx / 3))" "$((y + $1 * dy + dy / 2))"
    }
    link() { monolith_wait log "$run/links.log" "^https://example\\.invalid/$1$" 5; }
    clipboard() { timeout 5 "${seat_env[@]}" wl-paste --no-newline; }
    cells P5_LINK_CELLS
    hit 0 2; link labelled
    hit 1 8; link plain
    hit 2 2 # File URL must not reach the opener.
    copy_y=$((y + 3 * dy + dy / 2))
    drag "$x" "$copy_y" "$((x + 6 * dx))" "$copy_y"
    seat_input chord 29 46 # Ctrl+C
    log '^qml: P5_COPIED$'
    [[ $(clipboard) == COPYME ]]
    hit 3 10 # Clear selection. No-selection Ctrl+C must leave the clipboard alone.
    seat_input chord 29 46
    [[ $(clipboard) == COPYME ]]
    seat_input chord 29 42 46 # Ctrl+Shift+C, observed as ETX by the PTY.
    log P5_TUI_READY
    hit 0 2 # App gets SGR mouse press/release instead of duplicate activation.
    log P5_MOUSE_REPORT_OK
    log P5_PASTE_READY
    [[ $(clipboard) == 'P5 OSC 52 💾' ]]
    seat_input chord 29 47 # Ctrl+V
    log P5_CLIPBOARD_OK
    log 'P5_RESIZE_BEGIN [0-9]+ [0-9]+'
    log 'P5_RESIZED_GRID [0-9]+ [0-9]+'
    new_size=$(grep -oE 'P5_RESIZED_GRID [0-9]+ [0-9]+' "$run/app.log" | cut -d' ' -f2-)
    [[ $new_size != "$rows $cols" ]]
    keys '17' # w acknowledges the resize; peer observes SIGWINCH and kernel size.
    log "P5_RESIZE_OK $new_size"
    cells P5_HISTORY_CELLS
    log 'P5_SCROLLBACK [1-9][0-9]{2,}'
    # Drag from the actual thumb geometry; pace the injection by Qt's pressed,
    # scrolled image and released markers (the KWin roundtrip alone is not enough).
    read -r thumb_x thumb_y track_top < <(grep -oE 'P5_SCROLL_THUMB [0-9 ]+' "$run/app.log" | cut -d' ' -f2-)
    seat_input move "$((wx + thumb_x))" "$((wy + thumb_y))"
    seat_input press
    log '^qml: P5_SCROLL_PRESSED$'
    seat_input move "$((wx + thumb_x))" "$((wy + track_top))"
    log 'P5_SCROLL_POS 0 [1-9][0-9]{2,}'
    seat_input release
    log '^qml: P5_SCROLL_RELEASED$'
    hit 0 3; link history
    keys '35' # h completes the PTY protocol probe.
    log P5_PROTOCOL_OK
    diff -u <(printf 'https://example.invalid/%s\n' labelled plain history) "$run/links.log"
    read -r new_rows new_cols <<< "$new_size"
    printf 'P5 native notch, OSC colours, emoji widths, links, clipboard, PTY resize %sx%s -> %sx%s, scrollback: PASS\n' "$cols" "$rows" "$new_cols" "$new_rows"
fi
# exit -> delayed respawn -> different PID. Then clean Qt shutdown with a live PTY.
keys '18;45;23;20;28'
log 'P5_RESPAWN [1-9][0-9]*'
second=$(grep -oE 'P5_PID [0-9]+' "$run/app.log" | tail -n 1 | cut -d' ' -f2)
[[ $first != "$second" ]]
if [[ $mode != RUNTIME-ONLY ]]; then
    log 'P5_CHILD session '"$second"' [1-9][0-9]*'
    log 'P5_CHILD group '"$second"' [1-9][0-9]*'
fi
keys '18;46;35;24;57;25;6;31;35;22;20;32;24;17;49;28'
log 'QML_TEST_DONE ok=true'
wait "$app"
app=
[[ ! -d /proc/$second ]] || { printf 'PTY PID %s survived shutdown\n' "$second" >&2; exit 1; }
if [[ $mode != RUNTIME-ONLY ]]; then
    /usr/bin/python3 "$scripts/p5-processes.py" "$run"
    printf 'P5 configured argv and owned child cleanup: PASS\n'
fi
if command -v hermes-sheet >/dev/null 2>&1; then
    hermes-sheet sheet "$run/p5-sheet.png" p5-dark.png p5-light.png
fi
printf 'P5 seat draft, respawn %s -> %s, and PTY shutdown: PASS\n' "$first" "$second"
if [[ $mode != RUNTIME-ONLY ]]; then
    # A separate private instance, with a genuinely failing configured command.
    printf '%s\n' '{"terminalCommand":"/bin/bash -c '\''read -r _; exit 7'\''"}' > "$run/config/settings.json"
    mv "$run/app.log" "$run/protocol.log"
    "${seat_env[@]}" "${fixture_env[@]}" "$app_bin" --test-instance --data-dir "$run/data" --ui island --test-mode p5-terminal-rapid > "$run/app.log" 2>&1 &
    app=$!
    log P5_READY
    native_pin
    log 'P5_OPEN 1 [1-9][0-9]*'
    keys '28'
    log 'P5_RESPAWN [1-9][0-9]*'
    rapid_pids() { grep -oE '^qml: P5_PID [0-9]+' "$run/app.log" | cut -d' ' -f3; }
    rapid_second=$(rapid_pids | tail -n 1)
    keys '28'
    log 'P5_THIRD_RUN [1-9][0-9]*'
    [[ $(rapid_pids | tail -n 1) != "$rapid_second" ]]
    keys '28'
    log P5_CUTOFF
    log 'QML_TEST_DONE ok=true'
    wait "$app"
    app=
    [[ $(rapid_pids | sort -u | wc -l) == 3 ]]
    while read -r pid; do [[ ! -d /proc/$pid ]]; done < <(rapid_pids)
    printf 'P5 stops after three rapid exits: PASS\n'
    printf 'quit\n' >&"${SEAT[1]}"
    wait "$seat_pid"
    seat_pid=
fi
findmnt /run/user/1000/doc >/dev/null
if [[ $mode == FULL ]]; then
    printf 'GATE P5 FULL: PASS\n'
else
    printf 'GATE P5 %s: PASS (not full acceptance)\n' "$mode"
fi
