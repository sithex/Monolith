#!/usr/bin/env bash
# Run requested gates sequentially; never reuse a previous gate result.
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
source "$here/../wait-helper.sh"
export MONOLITH_SCRATCH=${MONOLITH_SCRATCH:-$HOME/.hermes/cache/scratch/p14m}
export CARGO_BUILD_JOBS=5 TMPDIR=/tmp
out=$(mktemp -d "$MONOLITH_SCRATCH/p14m-gates-XXXXXX")
printf 'Gate logs: %s\n' "$out"
for gate in "$@"; do
    unit=hi-p14m-gate-$(date +%s)
    systemd-run --user --scope -q -p MemoryMax=12G -p MemoryHigh=10G -p CPUWeight=10 -p IOWeight=10 --unit="$unit" \
        nice -n 15 ionice -c3 bash "$here/../gate-$gate.sh" > "$out/$gate.log" 2>&1 &
    pid=$!
    if ! monolith_wait pid "$pid" 7200; then
        systemctl --user stop "$unit.scope" || kill "$pid" 2>/dev/null || :
    fi
    rc=0
    wait "$pid" || rc=$?
    printf 'gate-%s rc=%s\n' "$gate" "$rc"
    if ((rc != 0)); then exit "$rc"; fi
done
