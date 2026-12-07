#!/usr/bin/env bash
# Repeat captures from fresh private sessions; verify contrast on real Latte pixels.
set -euo pipefail
scripts=$(cd -- "$(dirname -- "$0")" && pwd)
root=$(cd -- "$scripts/../.." && pwd)
if (($#)); then
    [[ $# == 2 && $1 == --out ]] || { printf 'Usage: %s [--out DIR]\n' "$0" >&2; exit 2; }
    out=$2
else
    scratch=${HERMES_SCRATCH_DIR:-$HOME/.hermes/cache/scratch}
    mkdir -p "$scratch"
    out=$(mktemp -d "$scratch/p9a-gate-XXXXXX")
fi
export CARGO_BUILD_JOBS=${CARGO_BUILD_JOBS:-16}
export CXX_QT_EXPORT_DIR="$root/island-qml/target/cxxqt"
trap 'findmnt /run/user/1000/doc >/dev/null || exit 1' EXIT
(cd "$root/island-qml" && cargo fmt --check && cargo test --locked --lib light_glass_keeps \
    && nice -n 15 ionice -c3 cargo build --release --locked --features test-probes --bin monolith-qml-island)
python3 "$scripts/p9a-check.py" --self-test --check-light "$out/qml-1" --out "$out"
git -C "$(dirname "$(git -C "$root" rev-parse --path-format=absolute --git-common-dir)")" diff --quiet
printf 'GATE P9A: PASS (%s)\n' "$out"
