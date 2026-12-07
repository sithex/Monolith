#!/usr/bin/env bash
# Run from this lane's worktree. Each gate runs alone and keeps its own log.
set -uo pipefail
: "${MONOLITH_SCRATCH:?set isolated MONOLITH_SCRATCH}"
export CARGO_BUILD_JOBS=5
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
cd "$root"
out="$MONOLITH_SCRATCH/p15f-gates"
mkdir -p "$out/bin"
# Some older gates hardcode 6/8 in their shell command. Cap those without
# changing gate logic or the repo's build scripts.
export P15F_REAL_CARGO
P15F_REAL_CARGO=$(command -v cargo)
printf '%s\n' '#!/usr/bin/env bash' 'export CARGO_BUILD_JOBS=5' 'exec "$P15F_REAL_CARGO" "$@"' > "$out/bin/cargo"
chmod 700 "$out/bin/cargo"
export PATH="$out/bin:$PATH"
rc=0
for phase in p10 p9a p8 p7 p6 p5 p4 p3 p2; do
    printf 'START %s\n' "$phase"
    systemd-run --user --scope -q -p MemoryMax=12G -p MemoryHigh=10G \
        -p CPUWeight=10 -p IOWeight=10 --unit="p15f-gate-$phase-$(date +%s)" \
        nice -n 15 ionice -c3 "island-qml/scripts/gate-$phase.sh" > "$out/$phase.log" 2>&1
    result=$?
    printf 'GATE %s RC=%s\n' "$phase" "$result"
    if ((result != 0)); then rc=1; fi
done
printf 'SWEEP_RC=%s\n' "$rc"
exit "$rc"
