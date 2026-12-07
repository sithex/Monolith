#!/usr/bin/env bash
# Lane D acceptance: model parity, private Wayland views and dark/light paint.
set -euo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
QML_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
SCRATCH="${MONOLITH_SCRATCH:-${XDG_CACHE_HOME:-$HOME/.cache}/monolith-qml-p8}"
TARGET="${CARGO_TARGET_DIR:-$QML_DIR/target}"
OUT="$SCRATCH/p8-$$"
mkdir -p "$OUT"
echo "[gate-p8] evidence: $OUT"
trap 'findmnt /run/user/1000/doc >/dev/null || { echo "FAIL: portal mount missing" >&2; exit 1; }' EXIT
(
    cd "$QML_DIR"
    cargo fmt --check
    export CARGO_BUILD_JOBS=6
    run() { systemd-run --user --scope -q -p MemoryMax=12G -p MemoryHigh=10G nice -n 15 ionice -c3 "$@"; }
    run cargo clippy --locked --all-targets -- -D warnings
    run cargo test --locked --all-targets
    run cargo build --locked --bin monolith-qml-island
    mapfile -t files < <(find qml -name '*.qml' | sort)
    /usr/lib/qt6/bin/qmllint -W 0 -I "$TARGET/cxxqt/qml_modules" "${files[@]}"
) > "$OUT/build.log" 2>&1
bash "$QML_DIR/probe/p8live/run-model-tests.sh" > "$OUT/models.log" 2>&1
node --test "$QML_DIR/qml/notices/NoticeModel.test.mjs" >> "$OUT/models.log" 2>&1
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input "$QML_DIR/probe/p8live" >> "$OUT/models.log" 2>&1
grep -E 'pass [0-9]|Totals:' "$OUT/models.log"
# Keep filesystem Wayland/socket paths below sockaddr_un's 108-byte limit.
PRIVATE=$(mktemp -d "${HERMES_SCRATCH_DIR:-$HOME/.hermes/cache/scratch}/p8-XXXXXX")
trap 'rmdir "$PRIVATE"; findmnt /run/user/1000/doc >/dev/null || { echo "FAIL: portal mount missing" >&2; exit 1; }' EXIT
(
    cd "$OUT"
    MONOLITH_SCRATCH="$PRIVATE" MONOLITH_BIN="$TARGET/debug/monolith-qml-island" \
        timeout 45 bash "$SCRIPT_DIR/run-private.sh" p8-render kwin "$OUT"
)
if grep -E 'TypeError|ReferenceError|Cannot assign|Unable to assign|QQmlApplicationEngine failed|Binding loop' "$OUT/app.log"; then
    echo 'FAIL: QML runtime errors' >&2
    exit 1
fi
grep -q '^QML_TEST_DONE ok=true' "$OUT/app.log"
grep '^qml: P8_OK' "$OUT/app.log"
for name in monitor processes updates agent-live claude ai-overview ai-sessions preview error; do
    test -s "$OUT/p8-$name-dark.png"
    test -s "$OUT/p8-$name-light.png"
    if command -v hermes-sheet >/dev/null 2>&1; then
        hermes-sheet sheet "$OUT/p8-$name-sheet.png" "$OUT/p8-$name-dark.png" "$OUT/p8-$name-light.png"
    fi
done
echo 'P8 view gate: PASS'
