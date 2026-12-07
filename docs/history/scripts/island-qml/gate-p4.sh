#!/usr/bin/env bash
# Phase 4 gate: Window, LayerShell, Morph, Theme/OpenRunde, Tray, PanelSocket, KWin verification.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/wait-helper.sh"
QML_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
WT_DIR="$(cd -- "$QML_DIR/.." && pwd)"
SCRATCH="${MONOLITH_SCRATCH:-${XDG_CACHE_HOME:-$HOME/.cache}/monolith-qml-port}"
EVIDENCE="$SCRATCH/gate-p4-$$"
mkdir -p "$EVIDENCE"
KEEP_EVIDENCE="${KEEP_P4_EVIDENCE:-0}"
cleanup_all() {
  if [[ "$KEEP_EVIDENCE" != "1" ]]; then
    rm -rf "$EVIDENCE"
  fi
}
trap cleanup_all EXIT

run_limited() {
  local scope=()
  if command -v systemd-run >/dev/null 2>&1 && systemd-run --user --scope -q true 2>/dev/null; then
    scope=(systemd-run --user --scope -q -p MemoryMax=14G -p MemoryHigh=12G)
  fi
  CARGO_BUILD_JOBS=8 "${scope[@]}" nice -n 15 ionice -c3 "$@"
}

echo "[gate-p4] 1/7 cargo fmt & forbidden-crates check (island-qml)"
(cd "$QML_DIR" && cargo fmt --check)
FORBIDDEN="$(cd "$QML_DIR" && cargo tree --locked --prefix none | awk '{print $1}' | sort -u | grep -iE '^(tauri|webkit|gtk|gdk|glib|cairo|tao|wry|x11rb)' || true)"
if [[ -n "$FORBIDDEN" ]]; then
  echo "FAIL: forbidden crates in island-qml dependency tree:" >&2
  echo "$FORBIDDEN" >&2
  exit 1
fi

# CXX-Qt's automatic target discovery can choose target/debug/cxxqt on a
# warmed/copied Cargo target. Build and lint against the same explicit export.
export CXX_QT_EXPORT_DIR="$QML_DIR/target/cxxqt"
echo "[gate-p4] 2/7 clippy, unit tests & build (island-qml + probe)"
(cd "$QML_DIR" && run_limited cargo clippy --locked --all-targets -- -D warnings)
(cd "$QML_DIR" && run_limited cargo test --locked --all-targets)
(cd "$QML_DIR" && run_limited cargo build --locked --bin monolith-qml-island)
(cd "$QML_DIR" && run_limited cargo build --manifest-path probe/Cargo.toml --offline)

echo "[gate-p4] 3/7 qmllint"
QMLLINT="/usr/lib/qt6/bin/qmllint"
mapfile -t QML_FILES < <(find "$QML_DIR/qml" -name '*.qml' | sort)
(cd "$QML_DIR" && "$QMLLINT" -W 0 -I "$QML_DIR/target/cxxqt/qml_modules" "${QML_FILES[@]}")

echo "[gate-p4] 4/7 previous P3 gate check"
"$SCRIPT_DIR/gate-p3.sh"

BIN="$QML_DIR/target/debug/monolith-qml-island"
PROBE="$QML_DIR/probe/target/debug/monolith-qml-probe"

run_kwin_session() {
  local kind="$1"
  local run="$EVIDENCE/$kind"
  local sock="p4-wl-$kind-$$"
  rm -rf "$run"
  mkdir -p "$run"/{run,scratch_home,config,data,cache,state,runtime,shots}
  chmod 700 "$run/run" "$run/data" "$run/config" "$run/runtime" "$run/state"

  local shome="$run/scratch_home"
  mkdir -p "$shome/.hermes/hermes-agent/.hermes/bin" \
           "$shome/.hermes/hermes-agent/pm" \
           "$shome/.hermes/hermes-agent/hermes_cli" \
           "$shome/.hermes/skins"
  printf 'exec /usr/bin/python3\n' > "$shome/.hermes/hermes-agent/.hermes/bin/hermes"
  printf 'def selected_venv(r): return r\ndef site_packages(v): return v\n' > "$shome/.hermes/hermes-agent/pm/environments.py"
  printf 'def load_config_readonly(): return {}\n' > "$shome/.hermes/hermes-agent/hermes_cli/config.py"
  printf 'class _S:\n name="scratch"\n def get_color(self,k,f): return f\ndef init_skin_from_config(c): pass\ndef get_active_skin(): return _S()\n' > "$shome/.hermes/hermes-agent/hermes_cli/skin_engine.py"

  cat > "$run/bus.conf" <<EOF
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:path=$run/sysbus</listen><auth>EXTERNAL</auth><policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>
EOF

  local priv_env=(env -i
    PATH=/usr/bin:/bin
    HOME="$shome"
    XDG_CONFIG_HOME="$run/config"
    XDG_DATA_HOME="$run/data"
    XDG_CACHE_HOME="$run/cache"
    XDG_STATE_HOME="$run/state"
    XDG_RUNTIME_DIR="$run/run"
    DBUS_SESSION_BUS_ADDRESS="unix:path=$run/sysbus"
    LANG=C.UTF-8
    QT_FORCE_STDERR_LOGGING=1
    TMPDIR="$run"
    QML2_IMPORT_PATH="/usr/lib/qt6/qml"
  )

  "${priv_env[@]}" dbus-daemon --nofork --nosyslog --config-file="$run/bus.conf" > "$run/bus.log" 2>&1 &
  local bus_pid=$!
  monolith_wait file "$run/sysbus" 15

  "${priv_env[@]}" QT_QPA_PLATFORM=offscreen kwin_wayland --virtual --socket "$sock" \
    --width 1280 --height 800 --no-lockscreen --no-global-shortcuts --no-kactivities \
    > "$run/kwin.log" 2>&1 &
  local kwin_pid=$!
  monolith_wait file "$run/run/$sock" 30

  local rc=0
  if [[ "$kind" == "render" ]]; then
    (
      cd "$run/shots"
      "${priv_env[@]}" \
        WAYLAND_DISPLAY="$sock" QT_QPA_PLATFORM=wayland \
        HERMES_ISLAND_TEST=1 MONOLITH_DATA_DIR="$run/data" MONOLITH_CONFIG_DIR="$run/config" \
        MONOLITH_RUNTIME_DIR="$run/runtime" MONOLITH_REPO_ROOT="$WT_DIR" MONOLITH_TEST_MODE="p4-render" \
        nice -n 15 ionice -c3 "$BIN" --test-instance --data-dir "$run/data" --fixture-pty --ui island --test-mode p4-render \
        > "$run/app.log" 2>&1
    ) || rc=$?
    if [[ $rc -eq 0 ]]; then
      python3 "$SCRIPT_DIR/verify-p4.py" render "$run/shots" "$run/app.log" || rc=$?
    fi
    if [[ $rc -eq 0 && -n "${P4_SHEET_OUT:-}" ]] && command -v hermes-sheet >/dev/null 2>&1; then
      mkdir -p "$(dirname -- "$P4_SHEET_OUT")"
      hermes-sheet sheet "$P4_SHEET_OUT" "$run/shots"/p4-{closed,mid,open,side,themes}.png || true
    fi
  else
    "${priv_env[@]}" WAYLAND_DISPLAY="$sock" \
      python3 "$SCRIPT_DIR/verify-p4.py" "$kind" "$run" "$BIN" "$PROBE" "$WT_DIR" || rc=$?
  fi

  for p in "$kwin_pid" "$bus_pid"; do
    if kill -0 "$p" 2>/dev/null; then
      kill "$p" 2>/dev/null || true
      wait "$p" 2>/dev/null || true
    fi
  done
  return $rc
}

echo "[gate-p4] 5/7 private KWin render + pacing + theme verification"
run_kwin_session render

echo "[gate-p4] 6/7 private KWin native anchor + click-through + focus + anchor-client verification"
run_kwin_session native

echo "[gate-p4] 7/7 private KWin standalone mode + hygiene"
run_kwin_session generic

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

echo "GATE P4: PASS"
