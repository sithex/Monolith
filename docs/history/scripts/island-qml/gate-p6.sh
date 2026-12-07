#!/usr/bin/env bash
# Phase 6 gate (lane B): album palette parity, view backends/QML, private-KWin render of the lane-B pages.
# Runs the P4 gate afterwards (which runs the P3 gate); pass P6_SKIP_P4=1 to skip it while iterating.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/wait-helper.sh"
QML_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
WT_DIR="$(cd -- "$QML_DIR/.." && pwd)"
SCRATCH="${MONOLITH_SCRATCH:-${XDG_CACHE_HOME:-$HOME/.cache}/monolith-qml-port}"
EVIDENCE="$SCRATCH/gate-p6-$$"
mkdir -p "$EVIDENCE"
cleanup_all() {
  if [[ "${KEEP_P6_EVIDENCE:-0}" != "1" ]]; then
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

echo "[gate-p6] 1/5 fmt, clippy, unit tests (album palette parity vs TypeScript), build"
(cd "$QML_DIR" && cargo fmt --check)
(cd "$QML_DIR" && run_limited cargo clippy --locked --all-targets -- -D warnings)
(cd "$QML_DIR" && run_limited cargo test --locked --all-targets)
(cd "$QML_DIR" && run_limited cargo build --locked --bin monolith-qml-island)
(cd "$QML_DIR" && run_limited cargo build --manifest-path probe/Cargo.toml --offline)

echo "[gate-p6] 2/5 qmllint (zero warnings)"
mapfile -t QML_FILES < <(find "$QML_DIR/qml" -name '*.qml' | sort)
(cd "$QML_DIR" && /usr/lib/qt6/bin/qmllint -W 0 -I "$QML_DIR/target/cxxqt/qml_modules" "${QML_FILES[@]}")

BIN="$QML_DIR/target/debug/monolith-qml-island"
run="$EVIDENCE/render"
sock="p6-wl-$$"
mkdir -p "$run"/{run,scratch_home,config,data,cache,state,runtime,shots}
chmod 700 "$run/run" "$run/data" "$run/config" "$run/runtime" "$run/state"
shome="$run/scratch_home"
mkdir -p "$shome/.hermes/hermes-agent/.hermes/bin" "$shome/.hermes/hermes-agent/pm" \
         "$shome/.hermes/hermes-agent/hermes_cli" "$shome/.hermes/skins"
printf 'exec /usr/bin/python3\n' > "$shome/.hermes/hermes-agent/.hermes/bin/hermes"
printf 'def selected_venv(r): return r\ndef site_packages(v): return v\n' > "$shome/.hermes/hermes-agent/pm/environments.py"
printf 'def load_config_readonly(): return {}\n' > "$shome/.hermes/hermes-agent/hermes_cli/config.py"
printf 'class _S:\n name="scratch"\n def get_color(self,k,f): return f\ndef init_skin_from_config(c): pass\ndef get_active_skin(): return _S()\n' > "$shome/.hermes/hermes-agent/hermes_cli/skin_engine.py"
cat > "$run/bus.conf" <<EOF
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:path=$run/sysbus</listen><auth>EXTERNAL</auth><policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>
EOF
priv_env=(env -i PATH=/usr/bin:/bin HOME="$shome" XDG_CONFIG_HOME="$run/config" XDG_DATA_HOME="$run/data"
  XDG_CACHE_HOME="$run/cache" XDG_STATE_HOME="$run/state" XDG_RUNTIME_DIR="$run/run"
  DBUS_SESSION_BUS_ADDRESS="unix:path=$run/sysbus" LANG=C.UTF-8 QT_FORCE_STDERR_LOGGING=1 TMPDIR="$run"
  QML2_IMPORT_PATH=/usr/lib/qt6/qml)

echo "[gate-p6] 3/5 private KWin render of the lane-B pages"
"${priv_env[@]}" dbus-daemon --nofork --nosyslog --config-file="$run/bus.conf" > "$run/bus.log" 2>&1 &
bus_pid=$!
monolith_wait file "$run/sysbus" 15
"${priv_env[@]}" QT_QPA_PLATFORM=offscreen kwin_wayland --virtual --socket "$sock" \
  --width 1280 --height 800 --no-lockscreen --no-global-shortcuts --no-kactivities > "$run/kwin.log" 2>&1 &
kwin_pid=$!
monolith_wait file "$run/run/$sock" 30
rc=0
probe_bin="$QML_DIR/probe/target/debug/monolith-qml-probe"
printf 'p6-seat-token' > "$run/runtime/seat-token"
app_env=("${priv_env[@]}" WAYLAND_DISPLAY="$sock" QT_QPA_PLATFORM=wayland HERMES_ISLAND_TEST=1
  MONOLITH_DATA_DIR="$run/data" MONOLITH_CONFIG_DIR="$run/config" MONOLITH_RUNTIME_DIR="$run/runtime"
  MONOLITH_REPO_ROOT="$WT_DIR" MONOLITH_TEST_MODE=p6-render)
(
  cd "$run/shots"
  "${app_env[@]}" timeout 150 nice -n 15 ionice -c3 "$BIN" --test-instance --data-dir "$run/data" --fixture-pty --ui island --test-mode p6-render \
    > "$run/app.log" 2>&1
) &
app_pid=$!
# Real compositor keys: when the harness reports the palette focused (P6_KEYS_READY <step>), inject the
# step's key codes through the private KWin's fake_input (probe). Steps and codes mirror P6Test.qml `keys`.
inject() {
  local name="$1" codes="$2"
  monolith_wait log "$run/app.log" "P6_KEYS_READY .*\"name\":\"$name\"" 100 || { echo "FAIL: $name never became ready" >&2; return 1; }
  "${priv_env[@]}" WAYLAND_DISPLAY="$sock" MONOLITH_PRIVATE_RUNTIME="$run/runtime" MONOLITH_SCRATCH="$run" \
    MONOLITH_SEAT_TOKEN=p6-seat-token "$probe_bin" --key-inject "$codes" > "$run/inject-$name.log" 2>&1
}
inject keys-type "50;23;45;108;103;28" || rc=1
inject keys-down "108;108" || rc=1
inject keys-esc "1" || rc=1
wait "$app_pid" || rc=$?
for p in "$kwin_pid" "$bus_pid"; do
  kill "$p" 2>/dev/null || true
  wait "$p" 2>/dev/null || true
done
if [[ $rc -ne 0 ]]; then
  echo "FAIL: p6-render exited $rc" >&2
  tail -40 "$run/app.log" >&2
  exit 1
fi

echo "[gate-p6] 4/5 verify grabs, contact sheet"
python3 "$SCRIPT_DIR/verify-p6.py" "$run/shots" "$run/app.log"
if [[ -n "${P6_SHEET_OUT:-}" ]] && command -v hermes-sheet >/dev/null 2>&1; then
  mkdir -p "$(dirname -- "$P6_SHEET_OUT")"
  hermes-sheet sheet "$P6_SHEET_OUT" "$run/shots"/p6-*.png
fi

if [[ "${P6_SKIP_P4:-0}" != "1" ]]; then
  echo "[gate-p6] 5/5 previous gate (P4, includes P3)"
  "$SCRIPT_DIR/gate-p4.sh"
else
  echo "[gate-p6] 5/5 skipped P4 gate (P6_SKIP_P4=1)"
fi

findmnt /run/user/1000/doc >/dev/null || {
  echo "FAIL: /run/user/1000/doc portal mount missing" >&2
  exit 1
}
echo "GATE P6: PASS"
