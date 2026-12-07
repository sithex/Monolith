#!/usr/bin/env bash
# Phase 3 gate: Generic Backend invoke/event bridge verification.
# Verifies:
# 1. island-qml formatting, clippy (-D warnings), unit tests (including full 86-cmd / 35-event
#    contract routing & settings schema/validation parity), and zero forbidden crates.
# 2. QML lint (/usr/lib/qt6/bin/qmllint -W 0) on all QML files under island-qml/qml.
# 3. Headless QML bridge test (QT_QPA_PLATFORM=offscreen) in private scratch dirs + private D-Bus.
# 4. Private headless KWin QML bridge test (kwin_wayland --virtual) in private scratch dirs.
# 5. Hygiene: portal mount intact, main checkout clean, no leaked processes.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
QML_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
WT_DIR="$(cd -- "$QML_DIR/.." && pwd)"
SCRATCH="${MONOLITH_SCRATCH:-${XDG_CACHE_HOME:-$HOME/.cache}/monolith-qml-port}"
EVIDENCE="$SCRATCH/gate-p3-$$"
mkdir -p "$EVIDENCE"
trap 'rm -rf "$EVIDENCE"' EXIT

run_limited() {
  local scope=()
  if command -v systemd-run >/dev/null 2>&1 && systemd-run --user --scope -q true 2>/dev/null; then
    scope=(systemd-run --user --scope -q -p MemoryMax=14G -p MemoryHigh=12G)
  fi
  CARGO_BUILD_JOBS=8 "${scope[@]}" nice -n 15 ionice -c3 "$@"
}

echo "[gate-p3] 1/6 cargo fmt --check (island-qml)"
(cd "$QML_DIR" && cargo fmt --check)

echo "[gate-p3] 2/6 cargo tree check (zero tauri/webkit/gtk crates in island-qml)"
FORBIDDEN="$(cd "$QML_DIR" && cargo tree --locked --prefix none | awk '{print $1}' | sort -u | grep -iE '^(tauri|webkit|gtk|gdk|glib|cairo|tao|wry|x11rb)' || true)"
if [[ -n "$FORBIDDEN" ]]; then
  echo "FAIL: forbidden crates in island-qml dependency tree:" >&2
  echo "$FORBIDDEN" >&2
  exit 1
fi

echo "[gate-p3] 3/6 cargo clippy, bin build & unit tests (island-qml)"
(cd "$QML_DIR" && run_limited cargo clippy --locked --all-targets -- -D warnings)
(cd "$QML_DIR" && run_limited cargo build --locked --bin monolith-qml-island)
(cd "$QML_DIR" && run_limited cargo test --locked)

echo "[gate-p3] 4/6 qmllint (island-qml)"
QMLLINT="/usr/lib/qt6/bin/qmllint"
if [[ ! -x "$QMLLINT" ]]; then
  echo "FAIL: $QMLLINT not found" >&2
  exit 1
fi
mapfile -t QML_FILES < <(find "$QML_DIR/qml" -name '*.qml' | sort)
if [[ ${#QML_FILES[@]} -eq 0 ]]; then
  echo "FAIL: no QML files found under $QML_DIR/qml" >&2
  exit 1
fi
(cd "$QML_DIR" && "$QMLLINT" -W 0 -I "$QML_DIR/target/cxxqt/qml_modules" "${QML_FILES[@]}")

echo "[gate-p3] 5/6 headless QML bridge test (offscreen + private D-Bus)"
"$SCRIPT_DIR/run-private.sh" p3-bridge offscreen "$EVIDENCE/offscreen"
grep -q "QML_TEST_DONE ok=true" "$EVIDENCE/offscreen/app.log" || {
  echo "FAIL: offscreen QML bridge test did not report ok=true" >&2
  cat "$EVIDENCE/offscreen/app.log" >&2 || true
  exit 1
}

echo "[gate-p3] 6/6 private KWin QML bridge test (kwin_wayland --virtual)"
"$SCRIPT_DIR/run-private.sh" p3-bridge-kwin kwin "$EVIDENCE/kwin"
grep -q "QML_TEST_DONE ok=true" "$EVIDENCE/kwin/app.log" || {
  echo "FAIL: private-KWin QML bridge test did not report ok=true" >&2
  cat "$EVIDENCE/kwin/app.log" >&2 || true
  exit 1
}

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

echo "GATE P3: PASS"
