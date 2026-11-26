#!/usr/bin/env bash
# Launcher for the Monolith Qt/QML island binary (mirrors island-tauri/run.sh logging/overlay rules).
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
QML_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd -- "$QML_DIR/.." && pwd)"
BINARY="${MONOLITH_QML_BIN:-$QML_DIR/target/release/monolith-qml-island}"

if [[ ! -x "$BINARY" ]]; then
  printf 'QML application is not built. Run: %s/island-qml/scripts/install.sh --i-am-nick\n' "$ROOT" >&2
  exit 1
fi

cd -- "$ROOT"

overlay=0
ui=0
test_instance=0
for arg in "$@"; do
  [[ "$arg" != --overlay ]] || overlay=1
  case "$arg" in
    --ui|--ui=*) ui=1 ;;
    --test-instance) test_instance=1 ;;
  esac
done

if [[ "$overlay" == 1 && "$ui" == 0 ]]; then
  set -- "$@" --ui island
fi

if [[ "$overlay" == 1 && ! -t 2 && "$test_instance" == 0 ]]; then
  state_base="${XDG_STATE_HOME:-$HOME/.local/state}"
  [[ "$state_base" == /* ]] || state_base="$HOME/.local/state"
  state_dir="${state_base%/}/monolith"
  (umask 077; mkdir -p -- "$state_dir")
  if [[ ! -L "$state_dir" && -O "$state_dir" ]]; then
    chmod 700 -- "$state_dir"
    log="$state_dir/monolith.log"
    [[ -f "$log" ]] && mv -f -- "$log" "$log.1"
    umask 077
    exec 2>>"$log"
  fi
fi

exec "$BINARY" "$@"
