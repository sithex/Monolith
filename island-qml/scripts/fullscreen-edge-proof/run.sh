#!/usr/bin/env bash
# Private-compositor gate: top-edge open over a fullscreen window. Never touches the live session.
# Usage: run.sh [OUT_DIR]   (needs a built island-qml/target/debug/monolith-qml-island)
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; WT="$(cd "$HERE/../../.." && pwd)"
OUT="${1:-/tmp/fsedge-out}"; mkdir -p "$OUT"
BIN="${MONOLITH_BIN:-$WT/island-qml/target/debug/monolith-qml-island}"
RUN="$(mktemp -d /tmp/fsedge.XXXXXX)"; chmod 700 "$RUN"; SOCK="monolith-fs-$$"
mkdir -p "$RUN"/{run,run/monolith,home,config,data,cache,state,runtime}; chmod 700 "$RUN"/{run,run/monolith,data,config,runtime}
PIDS=()
cleanup() { for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null; done; sleep 0.3; for p in "${PIDS[@]}"; do kill -9 "$p" 2>/dev/null; done; rm -rf "$RUN"; }
trap cleanup EXIT
fail() { echo "GATE FAIL: $*" | tee -a "$OUT/result.txt"; ls -laR "$RUN/run" > "$OUT/run-tree.txt" 2>&1; busctl --address="unix:path=$RUN/sysbus" --user list > "$OUT/bus-names.txt" 2>&1; exit 1; }
: > "$OUT/result.txt"
mkdir -p "$RUN/scratch-home/.hermes/hermes-agent/.hermes/bin" "$RUN/scratch-home/.hermes/hermes-agent/pm" "$RUN/scratch-home/.hermes/hermes-agent/hermes_cli" "$RUN/scratch-home/.hermes/skins"
printf 'exec /usr/bin/python3\n' > "$RUN/scratch-home/.hermes/hermes-agent/.hermes/bin/hermes"
printf 'def selected_venv(r): return r\ndef site_packages(v): return v\n' > "$RUN/scratch-home/.hermes/hermes-agent/pm/environments.py"
printf 'def load_config_readonly(): return {}\n' > "$RUN/scratch-home/.hermes/hermes-agent/hermes_cli/config.py"
printf 'class S:\n name="s"\n def get_color(self,k,d): return d\ndef init_skin_from_config(c): pass\ndef get_active_skin(): return S()\n' > "$RUN/scratch-home/.hermes/hermes-agent/hermes_cli/skin_engine.py"
cat > "$RUN/bus.conf" <<EOF
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:path=$RUN/sysbus</listen><auth>EXTERNAL</auth><policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>
EOF
P=(env -i PATH=/usr/bin:/bin HOME="$RUN/scratch-home" XDG_CONFIG_HOME="$RUN/config" XDG_DATA_HOME="$RUN/data" XDG_CACHE_HOME="$RUN/cache" XDG_STATE_HOME="$RUN/state" XDG_RUNTIME_DIR="$RUN/run" DBUS_SESSION_BUS_ADDRESS="unix:path=$RUN/sysbus" LANG=C.UTF-8 QT_FORCE_STDERR_LOGGING=1 TMPDIR="$RUN")
wait_for() { local d=$((SECONDS+${2:-20})); until [ -e "$1" ]; do [ $SECONDS -ge $d ] && return 1; sleep 0.1; done; }
status() { python3 -c "import json,sys;d=json.load(open('$RUN/data/status.json'));print(d.get('$1'))" 2>/dev/null; }
wait_status() { local d=$((SECONDS+${3:-15})); until [ "$(status "$1")" = "$2" ]; do [ $SECONDS -ge $d ] && return 1; sleep 0.1; done; }
note() { echo "$*" | tee -a "$OUT/result.txt"; }

# seat (fake input) build
xml=/usr/share/plasma-wayland-protocols/fake-input.xml
wayland-scanner client-header "$xml" "$RUN/fake-input-client.h" && wayland-scanner private-code "$xml" "$RUN/fake-input.c" &&
  cc -Wall -Wextra -Werror -I "$RUN" "$HERE/seat.c" "$RUN/fake-input.c" -lwayland-client -o "$RUN/seat" || fail "seat build"

"${P[@]}" dbus-daemon --nofork --nosyslog --config-file="$RUN/bus.conf" > "$OUT/bus.log" 2>&1 & PIDS+=($!)
wait_for "$RUN/sysbus" || fail "bus"
"${P[@]}" QT_QPA_PLATFORM=offscreen KWIN_SCREENSHOT_NO_PERMISSION_CHECKS=1 kwin_wayland --virtual --socket "$SOCK" --width 1280 --height 800 --no-lockscreen --no-global-shortcuts --no-kactivities > "$OUT/kwin.log" 2>&1 & PIDS+=($!)
wait_for "$RUN/run/$SOCK" 30 || fail "kwin socket"
sleep 1
W=(WAYLAND_DISPLAY="$SOCK" QT_QPA_PLATFORM=wayland)
# KWin names the island window after the executable; production runs it as hermes-island (the game-mode script ignores that class).
ln "$BIN" "$RUN/hermes-island" 2>/dev/null || cp "$BIN" "$RUN/hermes-island"
ANCHOR='{"output":"Virtual-1","panel":1,"widget":7,"native":true,"center":640,"top":0,"panelHeight":44,"left":0,"screenWidth":1280,"screenHeight":800,"screen":{"x":0,"y":0,"width":1280,"height":800},"pill":{"x":565,"y":4,"width":150,"height":36},"pillRadius":18}'
"${P[@]}" "${W[@]}" HERMES_ISLAND_TEST=1 MONOLITH_PRIVATE_KWIN_SERVICES=1 MONOLITH_TEST_ANCHOR_JSON="$ANCHOR" \
  MONOLITH_DATA_DIR="$RUN/data" MONOLITH_CONFIG_DIR="$RUN/config" MONOLITH_RUNTIME_DIR="$RUN/runtime" MONOLITH_REPO_ROOT="$WT" \
  MONOLITH_TEST_MODE=fs-edge QML2_IMPORT_PATH=/usr/lib/qt6/qml \
  nice -n 15 ionice -c3 "$RUN/hermes-island" --overlay --test-instance --data-dir "$RUN/data" --fixture-pty --ui island --test-mode fs-edge > "$OUT/app.log" 2>&1 & PIDS+=($!)
wait_status mode idle 40 || fail "island never reached status mode=idle"
note "island up: mode=$(status mode) gameMode=$(status gameMode) fullscreen=$(status fullscreen)"

stdbuf -oL dbus-monitor --address "unix:path=$RUN/sysbus" "interface=local.hermes.Monolith.GameMode" 2>&1 | while IFS= read -r l; do printf "%s %s\n" "$(date +%T.%N | cut -c1-12)" "$l"; done > "$OUT/dbus-gamemode.log" & PIDS+=($!)
mkfifo "$RUN/seat.in"; "${P[@]}" "${W[@]}" "$RUN/seat" < "$RUN/seat.in" > "$OUT/seat.log" 2>&1 & PIDS+=($!)
exec 9> "$RUN/seat.in"
wait_for_line() { local d=$((SECONDS+10)); until grep -q "$1" "$OUT/seat.log"; do [ $SECONDS -ge $d ] && return 1; sleep 0.1; done; }
wait_for_line SEAT_READY || fail "seat not ready: $(cat "$OUT/seat.log")"
seat() { echo "$*" >&9; sleep 0.4; }
shot() { "${P[@]}" "${W[@]}" XDG_SESSION_TYPE=wayland spectacle -b -n -f -o "$OUT/$1.png" > "$OUT/spectacle-$1.log" 2>&1; }

# 0. before any fullscreen window: edge push must do nothing
seat move 640 300; seat move 640 1; sleep 0.6
[ "$(status mode)" = idle ] && note "PASS no-fullscreen: edge push ignored (mode=idle)" || fail "opened without fullscreen"
seat move 640 300

# debug script: log windows KWin sees
mkdir -p "$RUN/dbgscript"; cp "$HERE/dbg/windows.qml" "$RUN/dbgscript/windows.qml"
busctl --address="unix:path=$RUN/sysbus" --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadDeclarativeScript ss "$RUN/dbgscript/windows.qml" fsdbg > "$OUT/dbgload.txt" 2>&1
id=$(awk '{print $2}' "$OUT/dbgload.txt"); busctl --address="unix:path=$RUN/sysbus" --user call org.kde.KWin /Scripting/Script$id org.kde.kwin.Script run >> "$OUT/dbgload.txt" 2>&1
# 1. fullscreen client
"${P[@]}" "${W[@]}" /usr/lib/qt6/bin/qml "$HERE/game.qml" > "$OUT/game.log" 2>&1 & PIDS+=($!)
wait_status fullscreen True 20 || fail "GameMode script never reported fullscreen (status fullscreen=$(status fullscreen)); see app.log"
note "PASS fullscreen detected: fullscreen=$(status fullscreen) gameMode=$(status gameMode) mode=$(status mode)"
sleep 1; seat move 100 300; sleep 0.5
shot before

# 2. brief graze (< dwell) must not open
echo "move 640 1" >&9; sleep 0.1; echo "move 640 300" >&9; sleep 0.8
[ "$(status mode)" = idle ] && note "PASS short graze (100 ms in strip): no open" || fail "graze opened"
# 3. off-centre top edge must not open
seat move 100 1; sleep 0.7
[ "$(status mode)" = idle ] && note "PASS top edge away from notch: no open" || fail "off-centre opened"
# 4. dwell at top-centre opens
seat move 640 1; sleep 1.5
wait_status mode pinned 5 && note "PASS edge dwell: mode=$(status mode) fullscreen=$(status fullscreen) gameMode=$(status gameMode)" || fail "edge push did not open (mode=$(status mode))"
sleep 1; shot open
# 5. click back into the game closes it
seat move 640 780; sleep 0.3
seat press; seat release; sleep 1.5
wait_status mode idle 6 && note "PASS click into the game: closed, mode=$(status mode) fullscreen=$(status fullscreen)" || note "FAIL click into game did not close (mode=$(status mode))"
shot closed
grep -E "GAME_" "$OUT/game.log" > "$OUT/game-focus.txt"; note "game focus log: $(tr '\n' ' ' < "$OUT/game-focus.txt")"
# 6. re-arm after close
seat move 640 300; seat move 640 1; sleep 1.5
note "re-arm after close: mode=$(status mode)"
echo quit >&9 2>/dev/null
exec 9>&-
cp "$RUN/data/status.json" "$OUT/status-final.json" 2>/dev/null
note "DONE"
