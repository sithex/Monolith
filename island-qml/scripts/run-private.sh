#!/usr/bin/env bash
# Private headless KWin / offscreen QML harness for monolith-qml-island.
# Never touches /run/user/1000, the real Wayland/X display, Plasma, or user D-Bus.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
QML_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
WT_DIR="$(cd -- "$QML_DIR/.." && pwd)"
SCRATCH="${MONOLITH_SCRATCH:-${XDG_CACHE_HOME:-$HOME/.cache}/monolith-qml-port}"
RUN="$SCRATCH/run-$$"
SOCK="monolith-qml-wayland-$$"

BIN="${MONOLITH_BIN:-$QML_DIR/target/debug/monolith-qml-island}"
MODE="${1:-p3-bridge}"
PLATFORM="${2:-kwin}" # "kwin" or "offscreen"
OUT_DIR="${3:-$SCRATCH/evidence/$MODE-$PLATFORM}"
mkdir -p "$OUT_DIR"

rm -rf "$RUN"
mkdir -p "$RUN"/{run,scratch_home,config,data,cache,state,runtime}
chmod 700 "$RUN/run" "$RUN/data" "$RUN/config" "$RUN/runtime"

# Seed minimal Python launcher + skin-engine stub in scratch HOME so the real island/palette.py
# runs in isolation without touching real HOME or launching hermes CLI.
SCRATCH_HOME="$RUN/scratch_home"
mkdir -p "$SCRATCH_HOME/.hermes/hermes-agent/.hermes/bin" \
         "$SCRATCH_HOME/.hermes/hermes-agent/pm" \
         "$SCRATCH_HOME/.hermes/hermes-agent/hermes_cli" \
         "$SCRATCH_HOME/.hermes/skins"
printf 'exec /usr/bin/python3\n' > "$SCRATCH_HOME/.hermes/hermes-agent/.hermes/bin/hermes"
cat > "$SCRATCH_HOME/.hermes/hermes-agent/pm/environments.py" <<'PY'
def selected_venv(root):
    return root
def site_packages(venv):
    return venv
PY
cat > "$SCRATCH_HOME/.hermes/hermes-agent/hermes_cli/config.py" <<'PY'
def load_config_readonly():
    return {}
PY
cat > "$SCRATCH_HOME/.hermes/hermes-agent/hermes_cli/skin_engine.py" <<'PY'
class _Skin:
    name = "scratch"
    def get_color(self, key, fallback):
        return fallback
def init_skin_from_config(cfg):
    pass
def get_active_skin():
    return _Skin()
PY

cat > "$RUN/bus.conf" <<EOF
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:path=$RUN/sysbus</listen><auth>EXTERNAL</auth><policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>
EOF

PRIV_ENV=(env -i
  PATH=/usr/bin:/bin
  HOME="$SCRATCH_HOME"
  XDG_CONFIG_HOME="$RUN/config"
  XDG_DATA_HOME="$RUN/data"
  XDG_CACHE_HOME="$RUN/cache"
  XDG_STATE_HOME="$RUN/state"
  XDG_RUNTIME_DIR="$RUN/run"
  DBUS_SESSION_BUS_ADDRESS="unix:path=$RUN/sysbus"
  LANG=C.UTF-8
  QT_FORCE_STDERR_LOGGING=1
  TMPDIR="$RUN"
)

BUS_PID=""
KWIN_PID=""

cleanup() {
  for p in "$KWIN_PID" "$BUS_PID"; do
    if [ -n "$p" ] && kill -0 "$p" 2>/dev/null; then
      kill "$p" 2>/dev/null || true
      wait "$p" 2>/dev/null || true
    fi
  done
  rm -rf "$RUN"
}
trap cleanup EXIT

# 1. Private D-Bus
"${PRIV_ENV[@]}" dbus-daemon --nofork --nosyslog --config-file="$RUN/bus.conf" \
  > "$OUT_DIR/bus.log" 2>&1 &
BUS_PID=$!
hermes-wait file "$RUN/sysbus" 15 >/dev/null

COMMON_APP_ENV=(
  "${PRIV_ENV[@]}"
  HERMES_ISLAND_TEST=1
  MONOLITH_DATA_DIR="$RUN/data"
  MONOLITH_CONFIG_DIR="$RUN/config"
  MONOLITH_RUNTIME_DIR="$RUN/runtime"
  MONOLITH_REPO_ROOT="$WT_DIR"
  MONOLITH_TEST_MODE="$MODE"
  QML2_IMPORT_PATH="/usr/lib/qt6/qml"
)

APP_ARGS=(
  --test-instance
  --data-dir "$RUN/data"
  --fixture-pty
  --ui island
  --test-mode "$MODE"
)

if [ "$PLATFORM" = "offscreen" ]; then
  "${COMMON_APP_ENV[@]}" QT_QPA_PLATFORM=offscreen \
    nice -n 15 ionice -c3 "$BIN" "${APP_ARGS[@]}" > "$OUT_DIR/app.log" 2>&1
else
  "${PRIV_ENV[@]}" QT_QPA_PLATFORM=offscreen kwin_wayland --virtual --socket "$SOCK" \
    --width 1280 --height 800 --no-lockscreen --no-global-shortcuts --no-kactivities \
    > "$OUT_DIR/kwin.log" 2>&1 &
  KWIN_PID=$!
  hermes-wait file "$RUN/run/$SOCK" 30 >/dev/null

  "${COMMON_APP_ENV[@]}" WAYLAND_DISPLAY="$SOCK" QT_QPA_PLATFORM=wayland \
    nice -n 15 ionice -c3 "$BIN" "${APP_ARGS[@]}" > "$OUT_DIR/app.log" 2>&1
fi
