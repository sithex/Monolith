#!/usr/bin/env bash
# P11-M: build (low priority) then capture the given music scenarios into $MONOLITH_SCRATCH/<tag>-<scenario>[-latte].
# usage: p11m-run.sh TAG scenario[:scheme] ...
set -euo pipefail
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
QML="$(dirname "$HERE")"
export MONOLITH_SCRATCH="${MONOLITH_SCRATCH:-$HOME/.hermes/cache/scratch/p11m}" CARGO_BUILD_JOBS=5
TAG="$1"; shift
cd "$QML"
systemd-run --user --scope -q -p MemoryMax=12G nice -n 15 ionice -c3 cargo build --locked --bin monolith-qml-island 2>&1 | tail -2
for spec in "$@"; do
  sc="${spec%%:*}"; scheme=""; suffix=""
  if [[ "$spec" == *:* ]]; then scheme="${spec#*:}"; suffix="-latte"; fi
  out="$MONOLITH_SCRATCH/$TAG-$sc$suffix"
  rm -rf "$out"
  timeout 280 nice -n 15 python3 "$HERE/p11m-capture.py" --bin "$QML/target/debug/monolith-qml-island" --out "$out" --scenario "$sc" ${scheme:+--scheme "$scheme"} 2>&1 | tail -1
  grep -E "\.qml:[0-9]+:[0-9]+:|TypeError|ReferenceError|Binding loop" "$out/app.log" | sort -u | head -8 || true
done
