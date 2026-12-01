#!/usr/bin/env bash
# Fresh isolated same-fixture Tauri/QML captures. Requires both products built.
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
root=$(cd -- "$here/../../.." && pwd)
out=${1:?usage: recapture.sh OUT [QML_BIN]}
qml=${2:-$root/island-qml/target/release/monolith-qml-island}
tauri=$root/island-tauri/src-tauri/target/release/hermes-island
export MONOLITH_SCRATCH=${MONOLITH_SCRATCH:-$HOME/.hermes/cache/scratch/p14m}
result=0
for skin in skin catppuccin-latte; do
    for renderer in tauri qml; do
        bin=$qml
        if [[ $renderer == tauri ]]; then bin=$tauri; fi
        for view in music settings; do
            dest=$out/$skin/$renderer/$view
            mkdir -p "$dest"
            P14M_SETTINGS_RECTS=1 python3 "$here/capture.py" --renderer "$renderer" --bin "$bin" \
                --out "$dest" --scheme "$skin" --view "$view" --scenario paused-synced > "$dest/driver.log" 2>&1
        done
    done
    jq -e '.settings.settingsRects | select(length == 8)' "$out/$skin/qml/settings/meta.json" > "$out/$skin/settings-qml.json"
    ref=$out/$skin/tauri/settings/settings-dom.json
    jq -e --slurpfile web "$ref" '[.notch.outputs,.companion.outputs,.advanced.outputs] | all(. == $web[0].notch.monitors)' \
        "$out/$skin/settings-qml.json" > "$out/$skin/monitor-fixture.log"
    python3 "$here/check-rects.py" "$ref" "$out/$skin/settings-qml.json" --general > "$out/$skin/general.log"
    status=0
    python3 "$here/check-rects.py" "$ref" "$out/$skin/settings-qml.json" > "$out/$skin/all.log" || status=$?
    if ((status != 0)); then result=$status; fi
    printf 'Settings all-page geometry %s: rc=%s (see all.log)\n' "$skin" "$status"
done
python3 "$here/contact.py" "$out"
exit "$result"
