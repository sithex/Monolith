#!/usr/bin/env bash
# Phase 7 gate: Views B (Settings, LayoutEditor, SchemePicker, Calendar, QuickInfo, VoiceControls).
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/wait-helper.sh"
QML_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
WT_DIR="$(cd -- "$QML_DIR/.." && pwd)"
SCRATCH="${MONOLITH_SCRATCH:-${XDG_CACHE_HOME:-$HOME/.cache}/monolith-qml-port}"
EVIDENCE="$SCRATCH/gate-p7-$$"
mkdir -p "$EVIDENCE"
KEEP_EVIDENCE="${KEEP_P7_EVIDENCE:-0}"
cleanup_all() {
  if [[ "$KEEP_EVIDENCE" != "1" ]]; then
    rm -rf "$EVIDENCE"
  fi
}
trap cleanup_all EXIT

run_limited() {
  local scope=()
  if command -v systemd-run >/dev/null 2>&1 && systemd-run --user --scope -q true 2>/dev/null; then
    scope=(systemd-run --user --scope -q -p MemoryMax=12G -p MemoryHigh=10G)
  fi
  CARGO_BUILD_JOBS=6 "${scope[@]}" nice -n 15 ionice -c3 "$@"
}

echo "[gate-p7] 1/5 cargo fmt & forbidden-crates check"
(cd "$QML_DIR" && cargo fmt --check)
FORBIDDEN="$(cd "$QML_DIR" && cargo tree --locked --prefix none | awk '{print $1}' | sort -u | grep -iE '^(tauri|webkit|gtk|gdk|glib|cairo|tao|wry|x11rb)' || true)"
if [[ -n "$FORBIDDEN" ]]; then
  echo "FAIL: forbidden crates in island-qml dependency tree: $FORBIDDEN" >&2
  exit 1
fi

echo "[gate-p7] 2/5 clippy, unit tests & build (island-qml)"
(cd "$QML_DIR" && run_limited cargo clippy --locked --all-targets -- -D warnings)
(cd "$QML_DIR" && run_limited cargo test --locked --all-targets)
(cd "$QML_DIR" && run_limited cargo build --locked --bin monolith-qml-island)

echo "[gate-p7] 3/5 qmllint"
QMLLINT="/usr/lib/qt6/bin/qmllint"
mapfile -t QML_FILES < <(find "$QML_DIR/qml" -name '*.qml' | sort)
(cd "$QML_DIR" && "$QMLLINT" -W 0 -I "$QML_DIR/target/cxxqt/qml_modules" "${QML_FILES[@]}")

echo "[gate-p7] 4/5 private KWin live Views B render + interaction verification"
BIN="$QML_DIR/target/debug/monolith-qml-island"
RUN="$EVIDENCE/kwin-p7"
SOCK="p7-wl-$$"
mkdir -p "$RUN"/{run,scratch_home,config,data,cache,state,runtime,shots}
chmod 700 "$RUN/run" "$RUN/data" "$RUN/config" "$RUN/runtime" "$RUN/state"

SHOME="$RUN/scratch_home"
mkdir -p "$SHOME/.local/bin" \
         "$SHOME/Hermes/Voices" \
         "$SHOME/.hermes/hermes-agent/.hermes/bin" \
         "$SHOME/.hermes/hermes-agent/pm" \
         "$SHOME/.hermes/hermes-agent/hermes_cli" \
         "$SHOME/.hermes/skins"
printf '#!/bin/sh\nexec /usr/bin/python3\n' > "$SHOME/.hermes/hermes-agent/.hermes/bin/hermes"
chmod +x "$SHOME/.hermes/hermes-agent/.hermes/bin/hermes"
printf 'def selected_venv(r): return r\ndef site_packages(v): return v\n' > "$SHOME/.hermes/hermes-agent/pm/environments.py"
printf 'def load_config_readonly(): return {}\n' > "$SHOME/.hermes/hermes-agent/hermes_cli/config.py"
printf 'class _S:\n name="scratch"\n def get_color(self,k,f): return f\ndef init_skin_from_config(c): pass\ndef get_active_skin(): return _S()\n' > "$SHOME/.hermes/hermes-agent/hermes_cli/skin_engine.py"

# Mock voice helper executables in scratch HOME for VoiceControls verification
cat > "$SHOME/.local/bin/hermes-fish" <<EOF
#!/usr/bin/env bash
STATE="$RUN/voice-active"
ACTIVE="nova"
[[ -f "\$STATE" ]] && ACTIVE="\$(cat "\$STATE")"
if [[ -z "\${1:-}" || "\${1:-}" == "list" ]]; then
  for v in nova sol breeze; do
    if [[ "\$v" == "\$ACTIVE" ]]; then
      echo "  \$v  [active]"
    else
      echo "  \$v"
    fi
  done
elif [[ "\${1:-}" == "current" ]]; then
  echo "\$ACTIVE"
elif [[ -n "\${1:-}" ]]; then
  echo "\$1" > "\$STATE"
fi
EOF
chmod +x "$SHOME/.local/bin/hermes-fish"

cat > "$SHOME/Hermes/Voices/tts_mute.py" <<EOF
#!/usr/bin/env python3
import os, sys
STATE = "$RUN/voice-muted"
cur = os.path.exists(STATE)
cmd = sys.argv[1] if len(sys.argv) > 1 else "status"
if cmd == "toggle":
    if cur:
        os.remove(STATE)
    else:
        open(STATE, "w").close()
    cur = not cur
print("muted" if cur else "unmuted")
EOF
chmod +x "$SHOME/Hermes/Voices/tts_mute.py"

cat > "$RUN/bus.conf" <<EOF
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:path=$RUN/sysbus</listen><auth>EXTERNAL</auth><policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>
EOF

PRIV_ENV=(env -i
  PATH="$SHOME/.local/bin:/usr/bin:/bin"
  HOME="$SHOME"
  XDG_CONFIG_HOME="$RUN/config"
  XDG_DATA_HOME="$RUN/data"
  XDG_CACHE_HOME="$RUN/cache"
  XDG_STATE_HOME="$RUN/state"
  XDG_RUNTIME_DIR="$RUN/run"
  DBUS_SESSION_BUS_ADDRESS="unix:path=$RUN/sysbus"
  LANG=C.UTF-8
  QT_FORCE_STDERR_LOGGING=1
  TMPDIR="$RUN"
  QML2_IMPORT_PATH="/usr/lib/qt6/qml"
)

"${PRIV_ENV[@]}" dbus-daemon --nofork --nosyslog --config-file="$RUN/bus.conf" > "$RUN/bus.log" 2>&1 &
BUS_PID=$!
"${PRIV_ENV[@]}" QT_QPA_PLATFORM=offscreen kwin_wayland --virtual --socket "$SOCK" \
  --width 1280 --height 800 --no-lockscreen --no-global-shortcuts --no-kactivities \
  > "$RUN/kwin.log" 2>&1 &
KWIN_PID=$!

cleanup_kwin() {
  for p in "$KWIN_PID" "$BUS_PID"; do
    if kill -0 "$p" 2>/dev/null; then
      kill "$p" 2>/dev/null || true
      wait "$p" 2>/dev/null || true
    fi
  done
  cleanup_all
}
trap cleanup_kwin EXIT

monolith_wait file "$RUN/sysbus" 15
monolith_wait file "$RUN/run/$SOCK" 30

(
  cd "$RUN/shots"
  "${PRIV_ENV[@]}" \
    WAYLAND_DISPLAY="$SOCK" QT_QPA_PLATFORM=wayland \
    HERMES_ISLAND_TEST=1 MONOLITH_DATA_DIR="$RUN/data" MONOLITH_CONFIG_DIR="$RUN/config" \
    MONOLITH_RUNTIME_DIR="$RUN/runtime" MONOLITH_REPO_ROOT="$WT_DIR" MONOLITH_TEST_MODE="p7-views" \
    nice -n 15 ionice -c3 "$BIN" --test-instance --data-dir "$RUN/data" --fixture-pty --ui island --test-mode p7-views \
    > "$RUN/app.log" 2>&1
) || {
  echo "=== APP LOG ($RUN/app.log) ===" >&2
  tail -n 80 "$RUN/app.log" >&2 || true
  echo "=== KWIN LOG ($RUN/kwin.log) ===" >&2
  tail -n 30 "$RUN/kwin.log" >&2 || true
  exit 1
}

python3 "$SCRIPT_DIR/verify-p7.py" "$RUN/shots" "$RUN/app.log" || {
  echo "=== APP LOG ($RUN/app.log) ===" >&2
  tail -n 80 "$RUN/app.log" >&2 || true
  exit 1
}

if [[ -n "${P7_SHEET_OUT:-}" ]] && command -v hermes-sheet >/dev/null 2>&1; then
  mkdir -p "$(dirname -- "$P7_SHEET_OUT")"
  hermes-sheet sheet "$P7_SHEET_OUT" "$RUN/shots"/p7-{settings-dark,settings-light,calendar-dark,quickinfo-light,terminal-voice-dark}.png
fi

echo "[gate-p7] 5/5 hygiene checks"
findmnt /run/user/1000/doc >/dev/null || {
  echo "FAIL: /run/user/1000/doc portal mount missing" >&2
  exit 1
}
COMMON_GIT="$(git -C "$WT_DIR" rev-parse --git-common-dir)"
MAIN_REPO="$(cd -- "$(dirname -- "$COMMON_GIT")" && pwd)"
if [[ -n "$(git -C "$MAIN_REPO" status --porcelain)" ]]; then
  echo "FAIL: main checkout $MAIN_REPO has uncommitted changes" >&2
  exit 1
fi

echo "GATE P7: PASS"
