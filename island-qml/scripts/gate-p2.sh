#!/usr/bin/env bash
# Phase 2 gate: Core + QML build & test baseline verification.
# Verifies:
# 1. island-qml formatting, clippy (-D warnings), unit tests, and QML lint.
# 2. island-qml links core with ZERO tauri/webkit/gtk/gdk/glib/cairo/tao/wry/x11rb crates.
# 3. core (`monolith-core`) formatting, clippy (-D warnings), and full lib+units+services test baseline.
# 4. Hygiene: portal mount intact and main checkout clean.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
QML_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
WT_DIR="$(cd -- "$QML_DIR/.." && pwd)"
CORE_DIR="$WT_DIR/core"
SCRATCH="/tmp/monolith-qml-gate-p2-$$"
mkdir -p "$SCRATCH"
trap 'rm -rf "$SCRATCH"' EXIT

run_limited() {
  local scope=()
  if command -v systemd-run >/dev/null 2>&1 && systemd-run --user --scope -q true 2>/dev/null; then
    scope=(systemd-run --user --scope -q -p MemoryMax=14G -p MemoryHigh=12G)
  fi
  CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-6}" "${scope[@]}" nice -n 15 ionice -c3 "$@"
}

echo "[gate-p2] 1/6 cargo fmt --check (island-qml)"
(cd "$QML_DIR" && cargo fmt --check)

echo "[gate-p2] 2/6 cargo tree check (zero tauri/webkit/gtk crates in island-qml)"
FORBIDDEN="$(cd "$QML_DIR" && cargo tree --locked --prefix none | awk '{print $1}' | sort -u | grep -iE '^(tauri|webkit|gtk|gdk|glib|cairo|tao|wry|x11rb)' || true)"
if [[ -n "$FORBIDDEN" ]]; then
  echo "FAIL: forbidden crates in island-qml dependency tree:" >&2
  echo "$FORBIDDEN" >&2
  exit 1
fi

echo "[gate-p2] 3/6 cargo clippy, bin build & test (island-qml)"
(cd "$QML_DIR" && run_limited cargo clippy --locked --all-targets -- -D warnings)
(cd "$QML_DIR" && run_limited cargo build --locked --bin monolith-qml-island)
(cd "$QML_DIR" && run_limited cargo test --locked)

echo "[gate-p2] 4/6 qmllint (island-qml)"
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
"$QMLLINT" -W 0 -I "$QML_DIR/target/cxxqt/qml_modules" "${QML_FILES[@]}"

echo "[gate-p2] 5/6 core fmt, clippy & baseline test counts (core/)"
(cd "$CORE_DIR" && cargo fmt --check && run_limited cargo clippy --locked --all-targets -- -D warnings)
TEST_LOG="$SCRATCH/core-tests.log"
(cd "$CORE_DIR" && TMPDIR=/tmp run_limited cargo test --locked --no-fail-fast --lib --test units --test services) | tee "$TEST_LOG"

# Verify exact P16 core baseline counts: lib=601 passed (5 ignored), services=108 passed (2 ignored), units=827 passed
grep -q "test result: ok\. 601 passed; 0 failed; 5 ignored;" "$TEST_LOG" || {
  echo "FAIL: core --lib test count changed from baseline (expected 601 passed; 5 ignored)" >&2
  exit 1
}
grep -q "test result: ok\. 108 passed; 0 failed; 2 ignored;" "$TEST_LOG" || {
  echo "FAIL: core --test services count changed from baseline (expected 108 passed; 2 ignored)" >&2
  exit 1
}
grep -q "test result: ok\. 827 passed; 0 failed; 0 ignored;" "$TEST_LOG" || {
  echo "FAIL: core --test units count changed from baseline (expected 827 passed)" >&2
  exit 1
}

echo "[gate-p2] 6/6 hygiene (portal mount & main checkout)"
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

echo "GATE P2: PASS"
