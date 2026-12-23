#!/usr/bin/env bash
# Runs the QML JS model tests (node/V8 semantics) against P8AgentLiveModel.js / P8ClaudeCodeModel.js.
# The V4 engine is checked separately by tst_models.qml (run-qml-tests.sh).
set -euo pipefail
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
if [[ -z "${AGENT_LIVE_PROBE:-}" ]]; then
  AGENT_LIVE_PROBE="$(
    cargo test --manifest-path "$HERE/../../../core/Cargo.toml" --locked --lib --no-run --message-format=json |
      node -e 'const fs = require("fs"); for (const line of fs.readFileSync(0, "utf8").trim().split("\n")) {
        const message = JSON.parse(line);
        if (message.executable && message.profile.test && message.target.name === "monolith_core") {
          process.stdout.write(message.executable);
        }
      }'
  )"
  export AGENT_LIVE_PROBE
fi
node --test \
  "$HERE/phase7b-agent-live-model.test.mjs" \
  "$HERE/phase7b-claude-code-model.test.mjs" \
  "$HERE/../../qml/views/PaletteModel.test.mjs"
