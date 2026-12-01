#!/usr/bin/env bash
# Final gates, one at a time. Do not run against a temporary A/B source edit.
set -euo pipefail
scripts=$(cd -- "$(dirname -- "$0")/.." && pwd)
: "${MONOLITH_SCRATCH:?set the private lane scratch directory}"
out=$MONOLITH_SCRATCH/p15g-gates
mkdir -p "$out"
export CARGO_BUILD_JOBS=5 TMPDIR=/tmp
for gate in p10 p9a p8 p7 p6 p5 p4 p3 p2; do
    args=()
    if [[ $gate == p9a ]]; then args=(--out "$out/p15g-p9a"); fi
    rc=0
    systemd-run --user --scope -q -p MemoryMax=12G -p MemoryHigh=10G -p CPUWeight=10 -p IOWeight=10 \
        --unit="p15g-gate-$(date +%s)" "$scripts/gate-$gate.sh" "${args[@]}" > "$out/$gate.log" 2>&1 || rc=$?
    printf '%s rc=%d\n' "$gate" "$rc"
    # Keep the sequence intact even if one gate fails, but fail the sweep.
    if ((rc)); then failed=1; fi
done
exit "${failed:-0}"
