#!/usr/bin/env bash
# Runs the existing Tauri model tests unchanged against the QML JS ports (node/V8 semantics).
# The V4 engine is checked separately by tst_models.qml (run-qml-tests.sh).
set -euo pipefail
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
TAURI="$HERE/../../../island-tauri"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/p8live-XXXXXX")"
for t in phase7b-agent-live-model phase7b-claude-code-model; do
  sed -E "s#from '\./(phase7b|claude-code)-loader\.mjs'#from '$HERE/qml-js-loader.mjs'#" "$TAURI/tests/$t.test.mjs" > "$TMP/$t.test.mjs"
done
cd "$TAURI" && node --test "$TMP"/*.test.mjs
