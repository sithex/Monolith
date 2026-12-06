#!/usr/bin/env bash
# One-command local pre-push check. Runs every gate, prints a PASS/FAIL table, exits non-zero
# when anything failed. Runs at low CPU/IO priority by default (it is meant to be run while you
# work); the full log of each step goes to a temp directory whose path is printed on failure.
#
#   scripts/precheck.sh                run everything
#   scripts/precheck.sh --fast         skip the Rust steps (UI / QML / secrets / launcher only)
#   scripts/precheck.sh --skip a,b     skip steps by key (first column of the table)
#   scripts/precheck.sh --full-speed   do not lower priority
#   scripts/precheck.sh --keep-logs    keep the log directory even when everything passes
#
# Steps: fmt (cargo fmt --check, all three crates), core-test (lib+units+services), core-clippy, qml-test, qml-clippy, qmllint,
# node-models (P8 JS models), qml (offscreen Qt 6 qmltestrunner; QT6_BIN=<dir> overrides),
# cutover (fake-HOME install/rollback/status tests), py-tests (island/tests), secrets (staged content; --all is informational).
set -uo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
CORE="$ROOT/core"
QML="$ROOT/island-qml"
fast=0 nice=1 keep=0 skip=","
while [[ $# -gt 0 ]]; do
  case "$1" in
    --fast) fast=1 ;;
    --full-speed) nice=0 ;;
    --keep-logs) keep=1 ;;
    --skip) shift; skip=",${1-}," ;;
    --skip=*) skip=",${1#--skip=}," ;;
    -h | --help) sed -n '2,15p' "$0"; exit 0 ;;
    *) printf 'precheck: unknown option %s\n' "$1" >&2; exit 2 ;;
  esac
  shift
done
if [[ "$fast" == 1 ]]; then skip="${skip}core-test,core-clippy,qml-test,qml-clippy,"; fi

prefix=() scope=()
if [[ "$nice" == 1 ]]; then
  prefix=(nice -n 15)
  command -v ionice >/dev/null 2>&1 && prefix=(nice -n 15 ionice -c3)
  # A low-weight, memory-capped scope when systemd user scopes work.
  if command -v systemd-run >/dev/null 2>&1 && systemd-run --user --scope -q true 2>/dev/null; then
    scope=(systemd-run --user --scope -q -p CPUWeight=20 -p IOWeight=20 -p MemoryMax=6G)
  fi
fi
logs="$(mktemp -d "${TMPDIR:-/tmp}/precheck.XXXXXX")"
keys=() results=() secs=()
failed=0

step() { # key, description, command...
  local key="$1" desc="$2" start rc=0
  shift 2
  keys+=("$key")
  if [[ "$skip" == *",$key,"* ]]; then
    results+=("SKIP")
    secs+=("-")
    return 0
  fi
  printf '... %-10s %s\n' "$key" "$desc" >&2
  start=$SECONDS
  "$@" >"$logs/$key.log" 2>&1 || rc=$?
  secs+=("$((SECONDS - start))s")
  if [[ "$rc" == 0 ]]; then
    results+=("PASS")
  else
    results+=("FAIL")
    failed=1
  fi
}
run() { "${scope[@]}" "${prefix[@]}" "$@"; }
in_dir() { local d="$1"; shift; (cd -- "$d" && "$@"); }

# TMPDIR=/tmp: test scratch dirs hold Unix sockets, and a long caller TMPDIR pushes their
# paths past the 108-byte sun_path limit (notification-pump tests then fail to bind).
fmt_check() {
  local d
  for d in "$CORE" "$QML" "$QML/probe"; do
    (cd -- "$d" && cargo fmt --check) || return 1
  done
}
step fmt "cargo fmt --check (core, island-qml, probe)" fmt_check
step core-test "core: cargo test --lib --test units --test services" \
  in_dir "$CORE" run env TMPDIR=/tmp cargo test --locked --features test-probes --no-fail-fast --lib --test units --test services
step core-clippy "core: cargo clippy --all-targets -D warnings" \
  in_dir "$CORE" run cargo clippy --locked --features test-probes --all-targets -- -D warnings
step qml-test "island-qml: cargo test --locked" \
  in_dir "$QML" run cargo test --locked --features test-probes
step qml-clippy "island-qml: cargo clippy --all-targets -D warnings" \
  in_dir "$QML" run cargo clippy --locked --features test-probes --all-targets -- -D warnings
step node-models "P8 JS model tests (node)" \
  in_dir "$ROOT" run bash "$QML/probe/p8live/run-model-tests.sh"
# A Qt 6 tool by name: QT6_BIN/<name>, Arch's /usr/lib/qt6/bin, Fedora's /usr/lib64/qt6/bin, then
# <name>-qt6 or <name>6 on PATH. Never the bare name: /usr/bin/qmltestrunner is a thin wrapper that
# exits 1 silently on Arch, and Qt 5's runner on Fedora.
qt6_tool() {
  local name="$1" candidate
  for candidate in ${QT6_BIN:+"$QT6_BIN/$name"} "/usr/lib/qt6/bin/$name" "/usr/lib64/qt6/bin/$name"; do
    [[ -x "$candidate" && -f "$candidate" ]] && { printf '%s\n' "$candidate"; return 0; }
  done
  command -v "$name-qt6" || command -v "${name}6"
}
qml_run() {
  local runner
  runner=$(qt6_tool qmltestrunner) || { echo "Qt 6 qmltestrunner not found (Arch: qt6-declarative, Fedora: qt6-qtdeclarative-devel)"; return 1; }
  QT_QPA_PLATFORM=offscreen run "$runner" -platform offscreen -input "$ROOT/island/qmltests"
}
qml_views_run() {
  local runner
  runner=$(qt6_tool qmltestrunner) || { echo "Qt 6 qmltestrunner not found (Arch: qt6-declarative, Fedora: qt6-qtdeclarative-devel)"; return 1; }
  QT_QPA_PLATFORM=offscreen run "$runner" -platform offscreen -input "$QML/qml/tests/views" -import "$QML/qml/tests/p11m/imports"
}
step qml "qmltestrunner (offscreen) island/qmltests" in_dir "$ROOT" qml_run
step qml-views "qmltestrunner (offscreen) island-qml/qml/tests/views" in_dir "$ROOT" qml_views_run
step cutover "fake-HOME install/rollback/status tests" in_dir "$ROOT" bash "$QML/scripts/test-cutover.sh"
step py-tests "island/tests (python)" in_dir "$ROOT" run python3 -m unittest discover -s island/tests -p 'test_*.py'
step secrets "scripts/check-secrets.sh (staged, as the pre-commit hook)" in_dir "$ROOT" bash scripts/check-secrets.sh
# Informational: the tree already holds reviewed-by-eye hits (docs, test fixtures); it never fails
# the run, but a rising count is worth a look.
step_info() { # key, description, command...
  local key="$1" desc="$2" out
  shift 2
  keys+=("$key")
  if [[ "$skip" == *",$key,"* ]]; then results+=("SKIP"); secs+=("-"); return 0; fi
  out=$("$@" 2>&1) && results+=("PASS") || results+=("WARN")
  printf '%s\n' "$out" >"$logs/$key.log"
  secs+=("-")
}
step_info secrets-all "scripts/check-secrets.sh --all (informational)" in_dir "$ROOT" bash scripts/check-secrets.sh --all

printf '\n%-11s %-6s %s\n' STEP RESULT TIME
for i in "${!keys[@]}"; do printf '%-11s %-6s %s\n' "${keys[$i]}" "${results[$i]}" "${secs[$i]}"; done
if [[ "$failed" == 1 ]]; then
  printf '\nprecheck: FAIL. Tail of each failing step:\n'
  for i in "${!keys[@]}"; do
    if [[ "${results[$i]}" == FAIL ]]; then
      printf '\n--- %s (%s) ---\n' "${keys[$i]}" "$logs/${keys[$i]}.log"
      tail -n 15 -- "$logs/${keys[$i]}.log"
    fi
  done
  printf '\nFull logs: %s\n' "$logs"
  exit 1
fi
printf '\nprecheck: PASS\n'
if [[ "$keep" == 1 ]]; then printf 'Logs kept in %s\n' "$logs"; else rm -rf -- "$logs"; fi
