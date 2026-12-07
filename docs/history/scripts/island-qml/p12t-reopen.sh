#!/usr/bin/env bash
# P12-T reopen check: open terminal, collapse, change scheme, reopen; compare visible rows.
# usage: p12t-reopen.sh [expect-retained]   (default: baseline waits for the view-destroyed marker)
set -euo pipefail
repo=$(cd -- "$(dirname -- "$0")/../.." && pwd)
scripts=$repo/island-qml/scripts
source "$scripts/wait-helper.sh"
base=${MONOLITH_SCRATCH:-$HOME/.hermes/cache/scratch/p12t}
mkdir -p "$base"
run=$(mktemp -d "$base/p12t-XXXX")
printf 'P12T_EVIDENCE %s\n' "$run"
short=$(mktemp -d "$HOME/.cache/p12t-XXXXXX")
mkdir -m700 "$run"/{home,config,data,state,cache,shots,replica} "$run/replica/island"
cp "$repo/island/anchor-client.py" "$run/replica/island/"
ln -s "$short" "$run/replica/.island-data-overlay"
cleanup() {
    for pid in ${app:-} ${kwin:-} ${bus:-}; do kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; done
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
/usr/bin/python3 -c 'import json,shlex,sys; print(json.dumps({"terminalCommand":shlex.join(["/usr/bin/python3","-I",sys.argv[1]])}))' "$scripts/p12t-fixture.py" > "$run/config/settings.json"
private=(env -i PATH=/usr/bin:/bin LANG=C.UTF-8 QT_FORCE_STDERR_LOGGING=1 "HOME=$run/home" "XDG_RUNTIME_DIR=$short" "XDG_CONFIG_HOME=$run/config" "XDG_CACHE_HOME=$run/cache" "XDG_STATE_HOME=$run/state" "XDG_DATA_HOME=$run/data" "DBUS_SESSION_BUS_ADDRESS=unix:path=$short/bus" "DBUS_SYSTEM_BUS_ADDRESS=unix:path=$run/no-system" "PULSE_SERVER=unix:$run/no-pulse" "PIPEWIRE_REMOTE=$run/no-pipewire" ALSA_CONFIG_PATH=/dev/null)
"${private[@]}" dbus-daemon --session --nofork --address="unix:path=$short/bus" > "$run/bus.log" 2>&1 & bus=$!
monolith_wait file "$short/bus" 15
"${private[@]}" QT_QPA_PLATFORM=offscreen kwin_wayland --virtual --socket p12t-virtual --width 1280 --height 800 --no-lockscreen --no-global-shortcuts --no-kactivities > "$run/kwin.log" 2>&1 & kwin=$!
monolith_wait file "$short/p12t-virtual" 25
cd "$run/shots"
"${private[@]}" "MONOLITH_TEST_ANCHOR_JSON=$anchor" WAYLAND_DISPLAY=p12t-virtual QT_QPA_PLATFORM=wayland MONOLITH_REPO_ROOT="$repo" MONOLITH_CONFIG_DIR="$run/config" MONOLITH_DATA_DIR="$run/data" MONOLITH_RUNTIME_DIR="$short" MONOLITH_SCRATCH="$short" HERMES_ISLAND_TEST=1 "$repo/island-qml/target/debug/monolith-qml-island" --test-instance --data-dir "$run/data" --ui island --test-mode p12t-repro > "$run/app.log" 2>&1 & app=$!
monolith_wait file "$short/panel.sock" 15
ready() {
    for _ in $(seq 60); do
        "${private[@]}" /usr/bin/python3 -I -S "$run/replica/island/anchor-client.py" status 2>/dev/null | /usr/bin/python3 -c 'import json,sys; sys.exit(0 if json.load(sys.stdin).get("appearanceReady") else 1)' && return 0
        sleep 0.5
    done
    return 1
}
ready || true; "${private[@]}" /usr/bin/python3 -I -S "$run/replica/island/anchor-client.py" status | head -c 600; echo
pin() { "${private[@]}" /usr/bin/python3 -I -S "$run/replica/island/anchor-client.py" pin 7 > "$run/pin.json"; }
pin; cp "$run/pin.json" "$run/pin1.json"; /usr/bin/python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print({k:d[k] for k in (\"mode\",\"view\",\"rectangles\")})" "$run/pin.json"
monolith_wait log "$run/app.log" P12T_COLLAPSED 25
if [[ ${1:-} == expect-retained ]]; then monolith_wait log "$run/app.log" P12T_PAGER_RELEASED 15; else monolith_wait log "$run/app.log" P12T_VIEW_DESTROYED 15; fi
pin; cp "$run/pin.json" "$run/pin1.json"; /usr/bin/python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print({k:d[k] for k in (\"mode\",\"view\",\"rectangles\")})" "$run/pin.json"
monolith_wait log "$run/app.log" 'P12T_STATE.*catppuccin-latte' 25
/usr/bin/python3 - "$run/app.log" <<'PY'
import json, sys
s = [json.loads(l.split("P12T_STATE ", 1)[1]) for l in open(sys.argv[1]) if "P12T_STATE " in l]
a, b = s[0], s[-1]
destroyed = "P12T_VIEW_DESTROYED" in open(sys.argv[1], errors="replace").read()
print("same pid", a["pid"] == b["pid"], "same rows", a["lines"] == b["lines"], "grid", a["cols"], a["rows"], b["cols"], b["rows"],
      "snapshots", a["snapshots"], b["snapshots"], "resizes", a["resizes"], b["resizes"], "view destroyed", destroyed)
for x, y in zip(a["lines"], b["lines"]):
    if x or y:
        print("%-40.40s | %-40.40s" % (x, y))
ok = a["pid"] == b["pid"] and a["lines"] == b["lines"] and not destroyed and b["snapshots"] == a["snapshots"] == 1 and b["resizes"] == 1
from PIL import Image
import os
shots = os.path.dirname(sys.argv[1]) + "/shots/"
def px(state):
    im = Image.open(shots + "p12t-" + state["scheme"] + ".png").convert("RGB")
    return "#%02x%02x%02x" % im.getpixel((state["block"]["x"], state["block"]["y"]))
pa, pb = px(a), px(b)
print("red cell colour", a["scheme"], pa, "->", b["scheme"], pb, "(expect catppuccin-latte red #d20f39)")
ok = ok and pa != pb and all(abs(int(pb[i:i + 2], 16) - int("d20f39"[i - 1:i + 1], 16)) <= 4 for i in (1, 3, 5))
print("P12T_RESULT", "PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
PY
