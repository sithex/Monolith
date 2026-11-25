#!/usr/bin/env bash
# Read-only status report for Monolith Tauri vs QML cutover state, versions, and backups.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=cutover-common.sh
source "$SCRIPT_DIR/cutover-common.sh"
cutover_init_paths

DRY_RUN=0
I_AM_NICK=0

usage() {
  cat <<'EOF'
Usage: status.sh [--dry-run] [--i-am-nick]

Options:
  --dry-run     Print planned status checks without reading runtime state.
  --i-am-nick   Required (along with an attached terminal) to run for real.
  -h, --help    Show this help message.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --i-am-nick) I_AM_NICK=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'Unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
done

validate_backup_root
require_human_or_dry_run "$DRY_RUN" "$I_AM_NICK"

if [[ "$DRY_RUN" == "1" ]]; then
  cat <<EOF
[dry-run] Monolith cutover status checks (read-only, nothing touched):
[dry-run] - Inspect status.json: $MONOLITH_STATE_DIR/status.json
[dry-run] - Query panel socket: $MONOLITH_RUNTIME_DIR/panel.sock
[dry-run] - Inspect autostart desktop: $AUTOSTART_FILE
[dry-run] - Inspect panel helper link: $ANCHOR_LINK
[dry-run] - Inspect binaries & versions: $TAURI_BIN and $QML_BIN
[dry-run] - List cutover backups under: $BACKUP_ROOT
EOF
  exit 0
fi

active_runtime="stopped"
active_pid=""
status_mode=""
status_view=""
status_age=""
proc_exe=""
sock_online="false"

if kv="$(read_status_json_fields 2>/dev/null)"; then
  active_pid="$(printf '%s\n' "$kv" | awk -F= '$1=="pid"{print $2}')"
  status_mode="$(printf '%s\n' "$kv" | awk -F= '$1=="mode"{print $2}')"
  status_view="$(printf '%s\n' "$kv" | awk -F= '$1=="view"{print $2}')"
  status_age="$(printf '%s\n' "$kv" | awk -F= '$1=="age"{print $2}')"
  if [[ -n "$active_pid" ]] && kill -0 "$active_pid" 2>/dev/null; then
    active_runtime="$(classify_pid "$active_pid")"
    if [[ -r "/proc/$active_pid/exe" ]]; then
      proc_exe="$(readlink -f -- "/proc/$active_pid/exe" 2>/dev/null || true)"
    fi
  else
    active_pid=""
  fi
fi

if sock_reply="$(query_panel_sock 2>/dev/null)"; then
  sock_online="$(python3 -c 'import json,sys; print("true" if json.loads(sys.argv[1]).get("online") else "false")' "$sock_reply" 2>/dev/null || echo false)"
fi

autostart_target="missing"
if [[ -f "$AUTOSTART_FILE" ]]; then
  exec_val="$(grep -E '^Exec=' "$AUTOSTART_FILE" | head -n1 | cut -d= -f2- || true)"
  case "$exec_val" in
    *"monolith-qml-island"*|*"run-qml.sh"*) autostart_target="qml ($exec_val)" ;;
    *"hermes-island"*|*"island-tauri/run.sh"*) autostart_target="tauri ($exec_val)" ;;
    *) autostart_target="other ($exec_val)" ;;
  esac
fi

anchor_target="missing"
if [[ -L "$ANCHOR_LINK" ]]; then
  link_dest="$(readlink -- "$ANCHOR_LINK" 2>/dev/null || true)"
  case "$link_dest" in
    *"anchor-client-qml.py"*) anchor_target="qml ($link_dest)" ;;
    *"island/anchor-client.py"*) anchor_target="tauri ($link_dest)" ;;
    *) anchor_target="other ($link_dest)" ;;
  esac
elif [[ -e "$ANCHOR_LINK" ]]; then
  anchor_target="regular-file ($ANCHOR_LINK)"
fi

systemd_state="unavailable"
if systemd_available; then
  systemd_state="$(systemctl --user is-active "$SYSTEMD_UNIT" 2>/dev/null || true)"
  [[ -n "$systemd_state" ]] || systemd_state="inactive"
fi

cargo_pkg_ver() {
  local toml="$1"
  [[ -f "$toml" ]] || { printf 'unknown'; return 0; }
  awk -F'"' '/^version *=/{print $2; exit}' "$toml"
}

bin_info() {
  local path="$1"
  if [[ -f "$path" ]]; then
    local sha mtime
    sha="$(sha256_of_file "$path" | cut -c1-12)"
    mtime="$(date -u -r "$path" +%Y-%m-%dT%H:%M:%SZ)"
    printf 'built (sha256=%s mtime=%s)' "$sha" "$mtime"
  else
    printf 'not built'
  fi
}

repo_git="$(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null || printf 'unknown')"
repo_branch="$(git -C "$REPO_ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || printf 'unknown')"
tauri_ver="$(cargo_pkg_ver "$REPO_ROOT/island-tauri/src-tauri/Cargo.toml")"
qml_ver="$(cargo_pkg_ver "$QML_DIR/Cargo.toml")"

printf '=== Monolith Cutover Status ===\n'
printf 'active_app:      %s' "$active_runtime"
if [[ -n "$active_pid" ]]; then
  printf ' (pid=%s mode=%s view=%s status_age=%ss panel_sock=%s)' \
    "$active_pid" "$status_mode" "$status_view" "$status_age" "$sock_online"
fi
printf '\n'
[[ -z "$proc_exe" ]] || printf 'active_exe:      %s\n' "$proc_exe"
printf 'systemd_unit:    %s (%s)\n' "$SYSTEMD_UNIT" "$systemd_state"
printf 'autostart:       %s\n' "$autostart_target"
printf 'panel_helper:    %s\n' "$anchor_target"
printf 'repo:            %s (%s @ %s)\n' "$REPO_ROOT" "$repo_branch" "$repo_git"
printf 'tauri_version:   %s [%s] -> %s\n' "$tauri_ver" "$(bin_info "$TAURI_BIN")" "$TAURI_BIN"
printf 'qml_version:     %s [%s] -> %s\n' "$qml_ver" "$(bin_info "$QML_BIN")" "$QML_BIN"
printf 'shared_config:   %s\n' "$MONOLITH_CONFIG_DIR"
printf 'shared_state:    %s\n' "$MONOLITH_STATE_DIR"
printf 'backups (%s):\n' "$BACKUP_ROOT"

if [[ -d "$BACKUP_ROOT" ]]; then
  found_any=0
  while IFS= read -r bdir; do
    found_any=1
    bname="${bdir##*/}"
    mstate="missing-manifest"
    jstate="no-journal"
    if [[ -f "$bdir/manifest.json" && -f "$bdir/SHA256SUMS" ]]; then
      if (cd "$bdir" && sha256sum -c SHA256SUMS >/dev/null 2>&1); then
        mstate="verified"
      else
        mstate="checksum-MISMATCH"
      fi
    fi
    if [[ -f "$bdir/journal.log" ]]; then
      jstate="$(tail -n1 "$bdir/journal.log" | cut -d' ' -f2-)"
    fi
    printf '  - %s [%s | %s]\n' "$bname" "$mstate" "$jstate"
  done < <(find "$BACKUP_ROOT" -mindepth 1 -maxdepth 1 -type d | sort)
  [[ "$found_any" == "1" ]] || printf '  (none)\n'
else
  printf '  (directory does not exist yet)\n'
fi
