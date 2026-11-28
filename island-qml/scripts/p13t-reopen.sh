#!/usr/bin/env bash
# P13-T reopen paint check (private KWin, fixture TUI, never the live island or real Hermes).
# Opens the terminal, then closes and reopens it 9 times (quick reopen, after the pager release,
# across a Catppuccin Latte switch and back) while the fixture keeps changing one clock cell.
# Every reopen capture must show every glyph of the full screen, equal the same-scheme
# reference capture outside the clock cells, and reopening must not grow PSS.
# usage: p13t-reopen.sh            exit 0 = PASS
set -euo pipefail
repo=$(cd -- "$(dirname -- "$0")/../.." && pwd)
scripts=$repo/island-qml/scripts
base=${MONOLITH_SCRATCH:-$HOME/.hermes/cache/scratch/p13t}
mkdir -p "$base"
run=$(mktemp -d "$base/p13t-XXXX")
printf 'P13T_EVIDENCE %s\n' "$run"
short=$(mktemp -d "$HOME/.cache/p13t-XXXXXX")
mkdir -m700 "$run"/{home,config,data,state,cache,shots,replica} "$run/replica/island"
cp "$repo/island/anchor-client.py" "$run/replica/island/"
ln -s "$short" "$run/replica/.island-data-overlay"
cleanup() {
    for pid in ${app:-} ${kwin:-} ${bus:-}; do kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; done
    rm -rf "$short"
    findmnt /run/user/1000/doc >/dev/null
}
trap cleanup EXIT
home=$run/home
mkdir -p "$home/.hermes/hermes-agent/"{.hermes/bin,pm,hermes_cli} "$home/.hermes/skins"
printf '#!/bin/sh\nexec /usr/bin/python3\n' > "$home/.hermes/hermes-agent/.hermes/bin/hermes"
printf 'def selected_venv(r): return r\ndef site_packages(v): return v\n' > "$home/.hermes/hermes-agent/pm/environments.py"
printf 'def load_config_readonly(): return {}\n' > "$home/.hermes/hermes-agent/hermes_cli/config.py"
printf 'class _S:\n name="scratch"\n def get_color(self,k,f): return f\ndef init_skin_from_config(c): pass\ndef get_active_skin(): return _S()\n' > "$home/.hermes/hermes-agent/hermes_cli/skin_engine.py"
anchor='{"output":"Virtual-1","panel":1,"widget":7,"native":true,"center":640,"top":0,"panelHeight":44,"left":0,"screenWidth":1280,"screenHeight":800,"screen":{"x":0,"y":0,"width":1280,"height":800},"pill":{"x":565,"y":4,"width":150,"height":36},"pillRadius":18}'
/usr/bin/python3 -c 'import json,shlex,sys; print(json.dumps({"terminalCommand":sys.argv[2] or shlex.join(["/usr/bin/python3","-I",sys.argv[1]])}))' "$scripts/p13t-fixture.py" "${P13T_COMMAND:-}" > "$run/config/settings.json"
private=(env -i PATH=/usr/bin:/bin LANG=C.UTF-8 QT_FORCE_STDERR_LOGGING=1 "HOME=$run/home" "XDG_RUNTIME_DIR=$short" "XDG_CONFIG_HOME=$run/config" "XDG_CACHE_HOME=$run/cache" "XDG_STATE_HOME=$run/state" "XDG_DATA_HOME=$run/data" "DBUS_SESSION_BUS_ADDRESS=unix:path=$short/bus" "DBUS_SYSTEM_BUS_ADDRESS=unix:path=$run/no-system" "PULSE_SERVER=unix:$run/no-pulse" "PIPEWIRE_REMOTE=$run/no-pipewire" ALSA_CONFIG_PATH=/dev/null)
"${private[@]}" dbus-daemon --session --nofork --address="unix:path=$short/bus" > "$run/bus.log" 2>&1 & bus=$!
hermes-wait file "$short/bus" 15
"${private[@]}" QT_QPA_PLATFORM=offscreen kwin_wayland --virtual --socket p13t-virtual --width 1280 --height 800 --no-lockscreen --no-global-shortcuts --no-kactivities > "$run/kwin.log" 2>&1 & kwin=$!
hermes-wait file "$short/p13t-virtual" 25
cd "$run/shots"
"${private[@]}" "MONOLITH_TEST_ANCHOR_JSON=$anchor" QML_XHR_ALLOW_FILE_READ=1 MONOLITH_TERMINAL_PAINT_TRACE=1 ${P13T_LOGGING:+QT_LOGGING_RULES=$P13T_LOGGING} WAYLAND_DISPLAY=p13t-virtual QT_QPA_PLATFORM=wayland MONOLITH_REPO_ROOT="$repo" MONOLITH_CONFIG_DIR="$run/config" MONOLITH_DATA_DIR="$run/data" MONOLITH_RUNTIME_DIR="$short" MONOLITH_SCRATCH="$short" HERMES_ISLAND_TEST=1 "${P13T_BIN:-$repo/island-qml/target/debug/monolith-qml-island}" --test-instance --data-dir "$run/data" --ui island --test-mode p13t-reopen > "$run/app.log" 2>&1 & app=$!
hermes-wait file "$short/panel.sock" 15
client() { "${private[@]}" /usr/bin/python3 -I -S "$run/replica/island/anchor-client.py" "$@"; }
# Wait (bounded) for the shell to report its appearance before the first native pin.
{ printf '#!/bin/sh\nexec '; printf '%q ' "${private[@]}" /usr/bin/python3 -I -S "$run/replica/island/anchor-client.py" status; printf '\n'; } > "$run/status.sh"
chmod +x "$run/status.sh"
hermes-wait cmd "$run/status.sh | /usr/bin/grep -q '\"appearanceReady\": *true'" 1 30 > /dev/null || true
client pin 7 > "$run/pin1.json"
hermes-wait log "$run/app.log" 'QML_TEST_DONE' 240 > /dev/null || true
grep -c P13T_PAINTNODE "$run/app.log" > "$run/paintnodes.txt" || true
/usr/bin/python3 "$scripts/p13t-check.py" "$run"
