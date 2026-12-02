#!/usr/bin/env bash
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
source "$here/../wait-helper.sh"
qml=$(cd -- "$here/../../qml" && pwd)
: "${MONOLITH_SCRATCH:=$HOME/.hermes/cache/scratch/p15u}"
mkdir -p "$MONOLITH_SCRATCH"
dir=$(mktemp -d "$MONOLITH_SCRATCH/p15u-wheel-XXXXXX")
mkdir -m 700 "$dir"/{r,h,c,d,s,t}
cp "$here"/tst_*.qml "$dir/t/"
ln -s "${1:-$qml/views}" "$dir/views"
sock=p15u-wl
priv=(env -i PATH=/usr/bin:/bin LANG=C.UTF-8 HOME="$dir/h" TMPDIR="$dir/r"
    XDG_RUNTIME_DIR="$dir/r" XDG_CONFIG_HOME="$dir/c" XDG_DATA_HOME="$dir/d"
    XDG_STATE_HOME="$dir/s" XDG_CACHE_HOME="$dir/c" QT_FORCE_STDERR_LOGGING=1
    DBUS_SESSION_BUS_ADDRESS="unix:path=$dir/r/b" DBUS_SYSTEM_BUS_ADDRESS="unix:path=$dir/r/no-bus"
    PULSE_SERVER="unix:$dir/r/no-pulse" PIPEWIRE_REMOTE=no-pipewire ALSA_CONFIG_PATH=/dev/null)
bus= kwin=
cleanup() {
    if [[ -n $kwin ]]; then kill "$kwin" 2>/dev/null || :; wait "$kwin" || :; fi
    if [[ -n $bus ]]; then kill "$bus" 2>/dev/null || :; wait "$bus" || :; fi
}
trap cleanup EXIT
"${priv[@]}" dbus-daemon --session --nofork --address="unix:path=$dir/r/b" > "$dir/bus.log" 2>&1 & bus=$!
monolith_wait file "$dir/r/b" 15
"${priv[@]}" QT_QPA_PLATFORM=offscreen kwin_wayland --virtual --socket "$sock" --width 1280 --height 800 \
    --no-lockscreen --no-global-shortcuts --no-kactivities > "$dir/kwin.log" 2>&1 & kwin=$!
monolith_wait file "$dir/r/$sock" 20
(cd "$dir"; "${priv[@]}" WAYLAND_DISPLAY="$sock" QT_QPA_PLATFORM=wayland timeout -k 2s 25s /usr/lib/qt6/bin/qmltestrunner \
    -import "$qml/tests/p11m/imports" -input "$dir/t" "${@:2}") 2>&1 | tee "$dir/results.log"
