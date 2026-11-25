#!/usr/bin/env bash
# Default: build and capture both worktree apps. --no-build iterates on current binaries.
set -euo pipefail
scripts=$(cd -- "$(dirname -- "$0")" && pwd)
root=$(cd -- "$scripts/../.." && pwd)
export CARGO_BUILD_JOBS=${CARGO_BUILD_JOBS:-16}
build=true
args=()
while (($#)); do
    case "$1" in
        --no-build) build=false ;;
        --compare-only|--help|-h) build=false; args+=("$1") ;;
        *) args+=("$1") ;;
    esac
    shift
done
if "$build"; then
    # Explicit absolute export path: cxx-qt embeds paths in generated modules.
    (cd "$root/island-qml" && CXX_QT_EXPORT_DIR="$root/island-qml/target/cxxqt" \
        cargo build --release --locked --bin monolith-qml-island)
    (cd "$root/island-tauri" && npm run build:ui && cd src-tauri && cargo build --release --locked --bin hermes-island)
fi
has_out=false
for a in "${args[@]}"; do [[ "$a" != --out && "$a" != --out=* ]] || has_out=true; done
if ! "$has_out"; then
    scratch=${HERMES_SCRATCH_DIR:-$HOME/.hermes/cache/scratch}
    mkdir -p "$scratch"
    args+=(--out "$(mktemp -d "$scratch/p9a-parity-XXXXXX")")
fi
exec python3 "$scripts/parity.py" "${args[@]}"
