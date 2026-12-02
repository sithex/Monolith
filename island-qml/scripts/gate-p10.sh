#!/usr/bin/env bash
# Phase 10 gate: release build + verification, settings round-trip compatibility,
# fake-HOME/XDG cutover/rollback tests, shell/python checks, and repo hygiene.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/wait-helper.sh"
QML_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
WT_DIR="$(cd -- "$QML_DIR/.." && pwd)"
SCRATCH="${MONOLITH_SCRATCH:-${XDG_CACHE_HOME:-$HOME/.cache}/monolith-qml-port}"
EVIDENCE="$SCRATCH/gate-p10-$$"
mkdir -p "$EVIDENCE"

RT_BUS_PID=""
cleanup() {
  if [[ -n "$RT_BUS_PID" ]] && kill -0 "$RT_BUS_PID" 2>/dev/null; then
    kill "$RT_BUS_PID" 2>/dev/null || true
    wait "$RT_BUS_PID" 2>/dev/null || true
  fi
  rm -rf -- "$EVIDENCE"
}
trap cleanup EXIT

run_limited() {
  local scope=()
  if command -v systemd-run >/dev/null 2>&1 && systemd-run --user --scope -q true 2>/dev/null; then
    scope=(systemd-run --user --scope -q -p MemoryMax=14G -p MemoryHigh=12G)
  fi
  CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-16}" "${scope[@]}" nice -n 15 ionice -c3 "$@"
}

echo "[gate-p10] 1/6 syntax & hygiene checks"
bash -n \
  "$SCRIPT_DIR/cutover-common.sh" \
  "$SCRIPT_DIR/run-qml.sh" \
  "$SCRIPT_DIR/install.sh" \
  "$SCRIPT_DIR/rollback.sh" \
  "$SCRIPT_DIR/status.sh" \
  "$SCRIPT_DIR/test-cutover.sh" \
  "$SCRIPT_DIR/gate-p10.sh"
python3 -m py_compile "$SCRIPT_DIR/anchor-client-qml.py"

if grep -rnE '/home/[A-Za-z0-9_.-]+' "$SCRIPT_DIR/cutover-common.sh" "$SCRIPT_DIR/run-qml.sh" \
  "$SCRIPT_DIR/anchor-client-qml.py" "$SCRIPT_DIR/install.sh" "$SCRIPT_DIR/rollback.sh" \
  "$SCRIPT_DIR/status.sh" "$SCRIPT_DIR/test-cutover.sh" "$SCRIPT_DIR/gate-p10.sh" \
  "$QML_DIR/INSTALL.md" 2>/dev/null; then
  echo "FAIL: hardcoded /home/<user> path in P10 files" >&2
  exit 1
fi

if [[ -e "$HOME/Hermes/backups" ]]; then
  echo "FAIL: lowercase $HOME/Hermes/backups directory exists" >&2
  exit 1
fi

echo "[gate-p10] 2/6 fresh release build of monolith-qml-island (CARGO_BUILD_JOBS=${CARGO_BUILD_JOBS:-16})"
export CXX_QT_EXPORT_DIR="$QML_DIR/target/cxxqt"
(
  cd "$QML_DIR"
  run_limited cargo build --release --locked --bin monolith-qml-island
)
REL_BIN="$QML_DIR/target/release/monolith-qml-island"
test -x "$REL_BIN"

echo "[gate-p10] 3/6 verify release binary (qmllint + unit tests + offscreen bridge self-test)"
mapfile -t QML_FILES < <(find "$QML_DIR/qml" -name '*.qml' | sort)
(cd "$QML_DIR" && /usr/lib/qt6/bin/qmllint -W 0 -I "$QML_DIR/target/cxxqt/qml_modules" "${QML_FILES[@]}")
(cd "$QML_DIR" && run_limited cargo test --locked)
MONOLITH_BIN="$REL_BIN" MONOLITH_SCRATCH="$EVIDENCE" \
  "$SCRIPT_DIR/run-private.sh" p3-bridge offscreen "$EVIDENCE/release-bridge"
grep -q '^QML_TEST_DONE ok=true' "$EVIDENCE/release-bridge/app.log"

echo "[gate-p10] 4/6 prove shared config/state settings round-trip compatibility"
RT_DIR="$EVIDENCE/roundtrip"
mkdir -p "$RT_DIR"/{scratch_home,config,data,cache,state,runtime}
chmod 700 "$RT_DIR/runtime" "$RT_DIR/config" "$RT_DIR/data"
mkdir -p "$RT_DIR/scratch_home/.hermes/hermes-agent/.hermes/bin" \
  "$RT_DIR/scratch_home/.hermes/hermes-agent/pm" \
  "$RT_DIR/scratch_home/.hermes/hermes-agent/hermes_cli" \
  "$RT_DIR/scratch_home/.hermes/skins"
printf 'exec /usr/bin/python3\n' > "$RT_DIR/scratch_home/.hermes/hermes-agent/.hermes/bin/hermes"
printf 'def selected_venv(r): return r\ndef site_packages(v): return v\n' > "$RT_DIR/scratch_home/.hermes/hermes-agent/pm/environments.py"
printf 'def load_config_readonly(): return {}\n' > "$RT_DIR/scratch_home/.hermes/hermes-agent/hermes_cli/config.py"
printf 'class _S:\n name="scratch"\n def get_color(self,k,f): return f\ndef init_skin_from_config(c): pass\ndef get_active_skin(): return _S()\n' > "$RT_DIR/scratch_home/.hermes/hermes-agent/hermes_cli/skin_engine.py"

cat > "$RT_DIR/config/settings.json" <<'JSON'
{
  "hoverDelay": 245,
  "notchWidth": 180,
  "notchHoverPeek": true,
  "animationSpeed": 75,
  "futureReservedKey": {"nested": [1, 2, 3]}
}
JSON
cat > "$RT_DIR/config/layout.json" <<'JSON'
{"version":1,"buttons":[]}
JSON
printf '"neutral"\n' > "$RT_DIR/config/appearance.json"

cat > "$RT_DIR/bus.conf" <<EOF
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:path=$RT_DIR/sysbus</listen><auth>EXTERNAL</auth><policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>
EOF

env -i PATH=/usr/bin:/bin HOME="$RT_DIR/scratch_home" XDG_CONFIG_HOME="$RT_DIR/config" \
  XDG_DATA_HOME="$RT_DIR/data" XDG_CACHE_HOME="$RT_DIR/cache" XDG_STATE_HOME="$RT_DIR/state" \
  XDG_RUNTIME_DIR="$RT_DIR/runtime" LANG=C.UTF-8 TMPDIR="$RT_DIR" \
  dbus-daemon --nofork --nosyslog --config-file="$RT_DIR/bus.conf" >"$RT_DIR/bus.log" 2>&1 &
RT_BUS_PID=$!
monolith_wait file "$RT_DIR/sysbus" 15

env -i PATH=/usr/bin:/bin HOME="$RT_DIR/scratch_home" XDG_CONFIG_HOME="$RT_DIR/config" \
  XDG_DATA_HOME="$RT_DIR/data" XDG_CACHE_HOME="$RT_DIR/cache" XDG_STATE_HOME="$RT_DIR/state" \
  XDG_RUNTIME_DIR="$RT_DIR/runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$RT_DIR/sysbus" \
  LANG=C.UTF-8 TMPDIR="$RT_DIR" QT_QPA_PLATFORM=offscreen \
  HERMES_ISLAND_TEST=1 MONOLITH_DATA_DIR="$RT_DIR/data" MONOLITH_CONFIG_DIR="$RT_DIR/config" \
  MONOLITH_RUNTIME_DIR="$RT_DIR/runtime" MONOLITH_REPO_ROOT="$WT_DIR" MONOLITH_TEST_MODE="p3-bridge" \
  QML2_IMPORT_PATH="/usr/lib/qt6/qml" \
  nice -n 15 ionice -c3 "$REL_BIN" --test-instance --data-dir "$RT_DIR/data" --fixture-pty --ui island --test-mode p3-bridge \
  >"$RT_DIR/app.log" 2>&1
kill "$RT_BUS_PID" 2>/dev/null || true
wait "$RT_BUS_PID" 2>/dev/null || true

grep -q '^QML_TEST_DONE ok=true' "$RT_DIR/app.log"
python3 - "$RT_DIR/config" <<'PY'
import json, os, sys
cfg_dir = sys.argv[1]
s = json.load(open(os.path.join(cfg_dir, "settings.json")))
assert s.get("notchWidth") == 180, f"notchWidth lost: {s}"
assert s.get("animationSpeed") == 75, f"animationSpeed lost: {s}"
assert s.get("notchHoverPeek") is True, f"notchHoverPeek lost: {s}"
assert s.get("hoverDelay") == 345, f"hoverDelay patch not persisted: {s}"
assert s.get("futureReservedKey") == {"nested": [1, 2, 3]}, f"unknown key lost: {s}"
l = json.load(open(os.path.join(cfg_dir, "layout.json")))
assert l.get("version") == 1, f"layout corrupted: {l}"
a = json.load(open(os.path.join(cfg_dir, "appearance.json")))
assert a == "ocean", f"appearance round-trip mismatch: {a}"
print("ROUNDTRIP_COMPAT_OK")
PY

echo "[gate-p10] 5/6 fake-HOME/XDG cutover, rollback, failure & dry-run tests"
MONOLITH_SCRATCH="$EVIDENCE" "$SCRIPT_DIR/test-cutover.sh"

echo "[gate-p10] 6/6 hygiene checks"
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

echo "GATE P10: PASS"
