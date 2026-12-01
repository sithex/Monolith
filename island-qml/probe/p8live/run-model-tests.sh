#!/usr/bin/env bash
# Runs the QML JS model tests (node/V8 semantics) against P8AgentLiveModel.js / P8ClaudeCodeModel.js.
# The V4 engine is checked separately by tst_models.qml (run-qml-tests.sh).
set -euo pipefail
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
node --test \
  "$HERE/phase7b-agent-live-model.test.mjs" \
  "$HERE/phase7b-claude-code-model.test.mjs"
