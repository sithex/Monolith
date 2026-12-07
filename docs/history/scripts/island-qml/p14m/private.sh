#!/usr/bin/env bash
# Run the view probes against the working tree or an archived 6fe03b4 qml tree.
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
source "$here/../wait-helper.sh"
qml=$(cd -- "$here/../../qml" && pwd)
source_qml=${1:-$qml}
: "${MONOLITH_SCRATCH:=$HOME/.hermes/cache/scratch/p14m}"
mkdir -p "$MONOLITH_SCRATCH"
dir=$(mktemp -d "$MONOLITH_SCRATCH/p14m-XXXXXX")
mkdir -m 700 "$dir"/{r,home,config,data,state,cache,tests}
cp "$here"/tst_*.qml "$dir/tests/"
ln -s "$source_qml" "$dir/qml"
sock=p14m-wl
priv=(env -i PATH=/usr/bin:/bin LANG=C.UTF-8 HOME="$dir/home" TMPDIR="$dir/r"
    XDG_RUNTIME_DIR="$dir/r" XDG_CONFIG_HOME="$dir/config" XDG_DATA_HOME="$dir/data"
    XDG_STATE_HOME="$dir/state" XDG_CACHE_HOME="$dir/cache" QT_FORCE_STDERR_LOGGING=1
    DBUS_SESSION_BUS_ADDRESS="unix:path=$dir/r/b" DBUS_SYSTEM_BUS_ADDRESS="unix:path=$dir/r/no-bus"
    PULSE_SERVER="unix:$dir/r/no-pulse" PIPEWIRE_REMOTE=no-pipewire ALSA_CONFIG_PATH=/dev/null)
bus= kwin=
cleanup() {
    if [[ -n $kwin ]]; then kill "$kwin" 2>/dev/null || :; wait "$kwin" || :; fi
    if [[ -n $bus ]]; then kill "$bus" 2>/dev/null || :; wait "$bus" || :; fi
    findmnt /run/user/1000/doc
}
trap cleanup EXIT
"${priv[@]}" dbus-daemon --session --nofork --address="unix:path=$dir/r/b" > "$dir/bus.log" 2>&1 & bus=$!
monolith_wait file "$dir/r/b" 15
"${priv[@]}" QT_QPA_PLATFORM=offscreen kwin_wayland --virtual --socket "$sock" --width 1280 --height 800 \
    --no-lockscreen --no-global-shortcuts --no-kactivities > "$dir/kwin.log" 2>&1 & kwin=$!
monolith_wait file "$dir/r/$sock" 20
printf 'Probe output: %s\n' "$dir/results.log"
if [[ ${2:-} == seat ]]; then
    cp "$here/settings-seat.qml" "$dir/tests/"
    "${priv[@]}" WAYLAND_DISPLAY="$sock" QT_QPA_PLATFORM=wayland python3 "$here/settings-seat.py" "$dir" "$qml/tests/p11m/imports"
    exit
fi
if [[ ${2:-} == rects ]]; then
    cp "$here/settings-rects.qml" "$dir/tests/"
    "${priv[@]}" WAYLAND_DISPLAY="$sock" QT_QPA_PLATFORM=wayland timeout -k 5s 30s /usr/lib/qt6/bin/qml \
        -I "$qml/tests/p11m/imports" "$dir/tests/settings-rects.qml" 2>&1 | tee "$dir/results.log"
    exit
fi
if [[ ${2:-} == cpu ]]; then
    cp "$here/lyrics-cpu.qml" "$dir/tests/"
    "${priv[@]}" WAYLAND_DISPLAY="$sock" QT_QPA_PLATFORM=wayland timeout -k 5s 60s python3 "$here/lyrics-cpu.py" "$dir" "$qml/tests/p11m/imports"
    exit
fi
test_input="$dir/tests"
if [[ ${2:-} == monitors ]]; then test_input="$dir/tests/tst_notch_monitors.qml"; fi
"${priv[@]}" WAYLAND_DISPLAY="$sock" QT_QPA_PLATFORM=wayland /usr/lib/qt6/bin/qmltestrunner \
    -import "$qml/tests/p11m/imports" -input "$test_input" | tee "$dir/results.log"
