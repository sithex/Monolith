#!/usr/bin/env bash
# Instant idempotent rollback from a cutover backup manifest (latest by default).
# Works even if QML is hung (SIGKILL fallback) or install was interrupted midway.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=cutover-common.sh
source "$SCRIPT_DIR/cutover-common.sh"
cutover_init_paths

DRY_RUN=0
I_AM_NICK=0
BACKUP_ARG=""

usage() {
  cat <<'EOF'
Usage: rollback.sh [--dry-run] [--yes] [--backup <dir|timestamp>]

Options:
  --dry-run             Print restore actions without modifying anything.
  --yes                 Required (along with an attached terminal) to run for real.
  --backup <dir|ts>     Restore from a specific backup directory or timestamp (default: latest).
  -h, --help            Show this help message.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --yes|--i-am-nick) I_AM_NICK=1; shift ;;
    --backup)
      [[ $# -ge 2 ]] || { printf '--backup requires a value\n' >&2; exit 2; }
      BACKUP_ARG="$2"; shift 2 ;;
    --backup=*) BACKUP_ARG="${1#--backup=}"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'Unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
done

validate_backup_root
require_human_or_dry_run "$DRY_RUN" "$I_AM_NICK"

resolve_backup_dir() {
  if [[ -n "$BACKUP_ARG" ]]; then
    if [[ -d "$BACKUP_ARG" ]]; then
      printf '%s\n' "$BACKUP_ARG"
      return 0
    elif [[ -d "$BACKUP_ROOT/$BACKUP_ARG" ]]; then
      printf '%s\n' "$BACKUP_ROOT/$BACKUP_ARG"
      return 0
    else
      printf 'FAIL: backup not found: %s\n' "$BACKUP_ARG" >&2
      return 1
    fi
  fi
  find_latest_backup || {
    printf 'FAIL: no verified cutover backup found under %s\n' "$BACKUP_ROOT" >&2
    return 1
  }
}

if [[ "$DRY_RUN" == "1" ]]; then
  if backup_dir="$(resolve_backup_dir 2>/dev/null)"; then
    printf '[dry-run] Would restore from manifest: %s/manifest.json\n' "$backup_dir"
    printf '[dry-run] 1. Verify backup integrity with SHA256SUMS\n'
    printf '[dry-run] 2. Stop QML island cleanly (SIGTERM, then SIGKILL if hung)\n'
    python3 - "$backup_dir/manifest.json" <<'PY'
import json, sys
m = json.load(open(sys.argv[1], "r", encoding="utf-8"))
for e in m.get("entries", []):
    print(f"[dry-run] 3. Restore {e['name']}: {e['target_path']} (existed={e['existed']}, kind={e['kind']})")
tb = m.get("tauri_binary", {})
if tb.get("target_path"):
    print(f"[dry-run] 4. Verify/restore Tauri binary: {tb['target_path']}")
PY
    printf '[dry-run] 5. Reload systemd --user daemon and ensure Tauri island is running & healthy\n'
    printf '[dry-run] Shared data dirs untouched: %s and %s\n' "$MONOLITH_CONFIG_DIR" "$MONOLITH_STATE_DIR"
  else
    printf '[dry-run] No backup exists yet under %s; rollback would stop QML and restore from manifest once created.\n' "$BACKUP_ROOT"
  fi
  exit 0
fi

BACKUP_DIR="$(resolve_backup_dir)"
MANIFEST="$BACKUP_DIR/manifest.json"
[[ -f "$MANIFEST" && -f "$BACKUP_DIR/SHA256SUMS" ]] || {
  printf 'FAIL: incomplete backup (missing manifest.json or SHA256SUMS): %s\n' "$BACKUP_DIR" >&2
  exit 1
}

printf '[rollback] Verifying backup checksums in %s...\n' "$BACKUP_DIR"
(cd "$BACKUP_DIR" && sha256sum -c SHA256SUMS >/dev/null)

append_journal "$BACKUP_DIR" "BEGIN rollback"

# 1. Stop any running QML (or stale non-Tauri) process cleanly or forcefully if hung
printf '[rollback] Stopping QML island (if running)...\n'
stop_island_processes "${MONOLITH_STOP_TIMEOUT:-5}" qml

# 2. Restore every entry recorded in manifest.json (idempotent)
printf '[rollback] Restoring backed-up files and symlinks...\n'
python3 - "$BACKUP_DIR" "$MANIFEST" <<'PY'
import hashlib, json, os, shutil, sys

backup_dir, manifest_path = sys.argv[1:3]
with open(manifest_path, "r", encoding="utf-8") as f:
    manifest = json.load(f)

def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()

def atomic_copy(src, dst, mode_str=None):
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    tmp = f"{dst}.rollback.{os.getpid()}"
    shutil.copy2(src, tmp)
    if mode_str:
        os.chmod(tmp, int(mode_str, 8))
    os.replace(tmp, dst)

def atomic_symlink(target, dst):
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    tmp = f"{dst}.rollback.{os.getpid()}"
    if os.path.lexists(tmp):
        os.unlink(tmp)
    os.symlink(target, tmp)
    os.replace(tmp, dst)

for entry in manifest.get("entries", []):
    target = entry["target_path"]
    existed = bool(entry.get("existed", False))
    kind = entry.get("kind", "absent")
    if not existed or kind == "absent":
        if os.path.lexists(target):
            os.unlink(target)
        continue
    if kind == "symlink":
        sym_target = entry.get("symlink_target")
        if not sym_target:
            raise RuntimeError(f"Missing symlink_target for {entry['name']}")
        if not (os.path.islink(target) and os.readlink(target) == sym_target):
            atomic_symlink(sym_target, target)
    elif kind == "file":
        rel = entry.get("backup_relpath")
        if not rel:
            raise RuntimeError(f"Missing backup_relpath for {entry['name']}")
        src = os.path.join(backup_dir, rel)
        want_sha = entry.get("sha256")
        if not (os.path.isfile(target) and not os.path.islink(target) and sha256(target) == want_sha):
            atomic_copy(src, target, entry.get("mode"))
        if want_sha and sha256(target) != want_sha:
            raise RuntimeError(f"SHA256 mismatch after restoring {target}")

tb = manifest.get("tauri_binary") or {}
t_path = tb.get("target_path")
t_rel = tb.get("backup_relpath")
t_sha = tb.get("sha256")
if t_path and t_rel and t_sha:
    src = os.path.join(backup_dir, t_rel)
    if os.path.isfile(src):
        needs_restore = (not os.path.isfile(t_path)) or (sha256(t_path) != t_sha)
        if needs_restore:
            atomic_copy(src, t_path, "0o755")
            if sha256(t_path) != t_sha:
                raise RuntimeError(f"SHA256 mismatch after restoring {t_path}")
PY

# 3. Reload systemd user daemon so autostart unit matches restored desktop file
if systemd_available; then
  systemctl --user daemon-reload 2>/dev/null || true
fi

# 4. Ensure Tauri island is running & healthy (idempotent on second rollback)
already_healthy=0
if kv="$(read_status_json_fields 2>/dev/null)"; then
  cur_pid="$(printf '%s\n' "$kv" | awk -F= '$1=="pid"{print $2}')"
  if [[ -n "$cur_pid" ]] && proc_matches_bin "$cur_pid" "$TAURI_BIN"; then
    if check_island_health tauri 3 >/dev/null 2>&1; then
      already_healthy=1
    fi
  fi
fi

if [[ "$already_healthy" == "1" ]]; then
  printf '[rollback] Tauri island already running and healthy; keeping existing instance.\n'
else
  # Clear any leftover non-Tauri or hung status/socket artifacts safely
  stop_island_processes "${MONOLITH_STOP_TIMEOUT:-5}" qml
  cleanup_orphaned_runtime_artifacts
  printf '[rollback] Starting Tauri island...\n'
  start_island_target tauri
fi

if check_island_health tauri "${MONOLITH_HEALTH_TIMEOUT:-15}"; then
  append_journal "$BACKUP_DIR" "STEP rollback_complete"
  printf '[rollback] Rollback complete from %s.\n' "$BACKUP_DIR"
  exit 0
fi

append_journal "$BACKUP_DIR" "FAILED rollback_health_check"
printf '[rollback] FAIL: Tauri island failed health check after rollback.\n' >&2
exit 1
