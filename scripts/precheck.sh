#!/usr/bin/env bash
# One-command local pre-push check. Runs every gate, prints a PASS/FAIL table, exits non-zero
# when anything failed. Runs at low CPU/IO priority by default (it is meant to be run while you
# work); the full log of each step goes to a temp directory whose path is printed on failure.
#
#   scripts/precheck.sh                run everything
#   scripts/precheck.sh --fast         skip the Rust steps (UI / QML / secrets / launcher only)
#   scripts/precheck.sh --skip a,b     skip steps by key (first column of the table)
#   scripts/precheck.sh --only a,b     run just these steps, while iterating
#   scripts/precheck.sh --full-speed   do not lower priority
#   scripts/precheck.sh --keep-logs    keep the log directory even when everything passes
#
# Steps: fmt (cargo fmt --check, all three crates), core-test (lib+units+services), core-clippy, qml-test, qml-clippy,
# node-models (P8 JS models), qml (notch widget) and qml-views (island pages), both with the offscreen Qt 6
# qmltestrunner (QT6_BIN=<dir> overrides), cutover (fake-HOME install/rollback/status tests), py-tests (island/tests),
# secrets (staged content), secrets-all (whole tree; informational).
# The two QML suites run in the background, eight files at a time, beside the other steps; their TIME is
# from the start of the run to that suite's last file.
set -uo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
CORE="$ROOT/core"
QML="$ROOT/island-qml"
all_steps=(fmt core-test core-clippy qml-test qml-clippy node-models qml qml-views cutover py-tests secrets secrets-all)
original_args=("$@")
fast=0 nice=1 keep=0 skip="," only=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --fast) fast=1 ;;
    --full-speed) nice=0 ;;
    --keep-logs) keep=1 ;;
    --skip) shift; skip=",${1-}," ;;
    --skip=*) skip=",${1#--skip=}," ;;
    --only) shift; only="${1-}"; [[ -n "$only" ]] || { echo "precheck: --only needs step names" >&2; exit 2; } ;;
    --only=*) only="${1#--only=}"; [[ -n "$only" ]] || { echo "precheck: --only needs step names" >&2; exit 2; } ;;
    -h | --help) sed -n '2,/^set /{/^#/p}' "$0"; exit 0 ;;
    *) printf 'precheck: unknown option %s\n' "$1" >&2; exit 2 ;;
  esac
  shift
done
if [[ "$fast" == 1 ]]; then skip="${skip}core-test,core-clippy,qml-test,qml-clippy,"; fi

if [[ -n "$only" ]]; then
  IFS=, read -r -a wanted <<<"$only"
  for key in "${wanted[@]}"; do
    [[ "$key" != *" "* && " ${all_steps[*]} " == *" $key "* ]] || { printf 'precheck: unknown step %s (steps: %s)\n' "$key" "${all_steps[*]}" >&2; exit 2; }
  done
  for key in "${all_steps[@]}"; do
    [[ ",$only," == *",$key,"* ]] || skip="$skip$key,"
  done
fi
skipped() { [[ "$skip" == *",$1,"* ]]; }
selected=0
for key in "${all_steps[@]}"; do skipped "$key" || selected=1; done
[[ "$selected" == 1 ]] || { echo "precheck: these options skip every step" >&2; exit 2; }

prefix=()
if [[ "$nice" == 1 ]]; then
  # One low-weight, memory-capped scope for the whole run, so steps that overlap share its limits.
  if [[ -z "${PRECHECK_IN_SCOPE:-}" ]] && command -v systemd-run >/dev/null 2>&1 && systemd-run --user --scope -q true 2>/dev/null; then
    PRECHECK_IN_SCOPE=1 exec systemd-run --user --scope -q -p CPUWeight=20 -p IOWeight=20 -p MemoryMax=8G \
      bash "${BASH_SOURCE[0]}" "${original_args[@]}"
  fi
  prefix=(nice -n 15)
  command -v ionice >/dev/null 2>&1 && prefix=(nice -n 15 ionice -c3)
fi
unset PRECHECK_IN_SCOPE
cd -- "$ROOT" || exit 1
logs="$(mktemp -d "${TMPDIR:-/tmp}/precheck.XXXXXX")"
keys=() results=() secs=()
failed=0

step() { # key, description, command...
  local key="$1" desc="$2" start rc=0
  shift 2
  keys+=("$key")
  if skipped "$key"; then
    results+=("SKIP")
    secs+=("-")
    return 0
  fi
  printf '... %-10s %s\n' "$key" "$desc" >&2
  start=$SECONDS
  "$@" >"$logs/$key.log" 2>&1 || rc=$?
  case "$key" in
    qml | qml-views) secs+=("$(qml_secs "$key")") ;; # ran beside the others: not its own wait
    *) secs+=("$((SECONDS - start))s") ;;
  esac
  if [[ "$rc" == 0 ]]; then
    results+=("PASS")
  else
    results+=("FAIL")
    failed=1
  fi
}
run() { "${prefix[@]}" "$@"; }
in_dir() { local d="$1"; shift; (cd -- "$d" && "$@"); }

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

# Every QML test file is its own qmltestrunner process, so a slow file holds up nothing else.
qml_files() { # suite
  case "$1" in
    qml) printf '%s\n' "$ROOT"/island/qmltests/tst_*.qml ;;
    qml-views) printf '%s\n' "$QML"/qml/tests/views/tst_*.qml ;;
  esac
}
qml_file() { # runner, imports, results directory, suite, file; writes <name>.log and <name>.rc ("exit-code finished-at")
  local runner="$1" imports="$2" out="$3/$4" file="$5" name rc=0
  name=$(basename -- "$file" .qml)
  local args=(-platform offscreen -input "$file")
  [[ "$4" == qml-views ]] && args+=(-import "$imports")
  QT_QPA_PLATFORM=offscreen "$runner" "${args[@]}" >"$out/$name.log" 2>&1 || rc=$?
  printf '%s %s\n' "$rc" "$(date +%s)" >"$out/$name.rc"
}
export -f qml_file
qml_pool=""
qml_started=$(date +%s)
start_qml_pool() {
  local suite runner
  local suites=()
  for suite in qml qml-views; do skipped "$suite" || suites+=("$suite"); done
  ((${#suites[@]})) || return 0
  runner=$(qt6_tool qmltestrunner) || return 0 # qml_suite reports it
  for suite in "${suites[@]}"; do mkdir -p "$logs/qml-files/$suite"; done
  # Its own process group, so an interrupted run can stop every worker.
  setsid "${prefix[@]}" xargs -0 -n 2 -P 8 bash -c 'qml_file "$0" "$1" "$2" "$3" "$4"' \
    "$runner" "$QML/qml/tests/p11m/imports" "$logs/qml-files" \
    < <(for suite in "${suites[@]}"; do qml_files "$suite" | while IFS= read -r file; do printf '%s\0%s\0' "$suite" "$file"; done; done) &
  qml_pool=$!
}
stop_qml_pool() { [[ -z "$qml_pool" ]] || kill -TERM -- "-$qml_pool" 2>/dev/null; }
trap stop_qml_pool EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
# Waits for the pool, then judges one suite: every file must have finished with exit code 0.
qml_suite() {
  local suite="$1" out="$logs/qml-files/$1" file name rc bad=0 count=0 passed=0 n
  local failures=()
  qt6_tool qmltestrunner >/dev/null || { echo "Qt 6 qmltestrunner not found (Arch: qt6-declarative, Fedora: qt6-qtdeclarative-devel)"; return 1; }
  wait "$qml_pool"
  while IFS= read -r file; do
    name=$(basename -- "$file" .qml)
    count=$((count + 1))
    rc=missing
    [[ -r "$out/$name.rc" ]] && read -r rc _ <"$out/$name.rc"
    n=$(sed -nE 's/^Totals: ([0-9]+) passed, .*/\1/p' "$out/$name.log" 2>/dev/null | tail -n 1)
    passed=$((passed + ${n:-0}))
    if [[ "$rc" == 0 && "${n:-0}" -gt 0 ]]; then
      cat -- "$out/$name.log"
    else
      bad=$((bad + 1))
      failures+=("$name (exit $rc)")
    fi
  done < <(qml_files "$suite")
  # Failing files last, where the tail of the step log shows them.
  for file in "${failures[@]}"; do
    printf '\n=== FAILED %s ===\n' "$file"
    grep -E '^(FAIL!|XPASS|QFATAL|QWARN .*(Error|error)|   (Actual|Expected|Loc:)|Totals:)' -- "$out/${file%% *}.log" || tail -n 10 -- "$out/${file%% *}.log"
  done
  printf '%s: %s files, %s passed, %s files failed\n' "$suite" "$count" "$passed" "$bad"
  ((count > 0 && bad == 0))
}
qml_secs() { # seconds from the start of the run to the suite's last file
  local last
  last=$(cat -- "$logs/qml-files/$1"/*.rc 2>/dev/null | awk '$2 > m { m = $2 } END { print m + 0 }')
  ((last)) && printf '%ss' "$((last - qml_started))" || printf -- '-'
}
start_qml_pool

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
step qml "qmltestrunner (offscreen) island/qmltests" qml_suite qml
step qml-views "qmltestrunner (offscreen) island-qml/qml/tests/views" qml_suite qml-views
step cutover "fake-HOME install/rollback/status tests" in_dir "$ROOT" bash "$QML/scripts/test-cutover.sh"
step py-tests "island/tests (python)" in_dir "$ROOT" run python3 -m unittest discover -s island/tests -p 'test_*.py'
step secrets "scripts/check-secrets.sh (staged, as the pre-commit hook)" in_dir "$ROOT" bash scripts/check-secrets.sh
# Informational: the tree already holds reviewed-by-eye hits (docs, test fixtures); it never fails
# the run, but a rising count is worth a look.
step_info() { # key, description, command...
  local key="$1" desc="$2" out
  shift 2
  keys+=("$key")
  if skipped "$key"; then results+=("SKIP"); secs+=("-"); return 0; fi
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
