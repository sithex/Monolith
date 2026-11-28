#!/usr/bin/env bash
# usage: p13m-sizes.sh TAG QMLBIN scenario[:scheme] ...   (captures Tauri + QML into $MONOLITH_SCRATCH/TAG-<renderer>-<scenario>)
set -u
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
export MONOLITH_SCRATCH="${MONOLITH_SCRATCH:-$HOME/.hermes/cache/scratch/p13m}"
TAG="$1"; QBIN="$2"; shift 2
TBIN="${TAURI_BIN:-$ROOT/../wt-p12m/island-tauri/src-tauri/target/release/hermes-island}"
for spec in "$@"; do
  sc="${spec%%:*}"; scheme=""; suffix=""
  if [[ "$spec" == *:* ]]; then scheme="${spec#*:}"; suffix="-latte"; fi
  for r in ${RENDERERS:-tauri qml}; do
    bin="$QBIN"; [[ $r == tauri ]] && bin="$TBIN"
    out="$MONOLITH_SCRATCH/$TAG-$r-$sc$suffix"
    mkdir -p "$out"
    timeout 280 nice -n 15 python3 "$HERE/p13m-capture.py" --renderer $r --bin "$bin" --out "$out" --scenario "$sc" --width "${WIDTH:-760}" ${scheme:+--scheme "$scheme"} > "$out.log" 2>&1
    echo "$r $sc$suffix rc=$? $(python3 -c "import json;m=json.load(open('$out/meta.json'));print({k:v.get('bbox') for k,v in m.items() if isinstance(v,dict)})" 2>&1 | tail -1)"
  done
done
