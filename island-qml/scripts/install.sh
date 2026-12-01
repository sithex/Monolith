#!/usr/bin/env bash
# Installer for Monolith Qt/QML: builds & verifies island-qml, backs up replaced
# autostart/anchor files, stops any running instance, installs autostart + anchor
# symlink for this checkout, starts QML, health-checks, and auto-rolls back on failure.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=cutover-common.sh
source "$SCRIPT_DIR/cutover-common.sh"
cutover_init_paths

DRY_RUN=0
I_AM_NICK=0
SKIP_BUILD=0
SKIP_VERIFY=0

usage() {
  cat <<'EOF'
Usage: install.sh [--dry-run] [--yes] [--skip-build] [--skip-verify]

Options:
  --dry-run      Print every action without modifying any files or processes.
  --yes          Required (along with an attached terminal) to run for real.
  --skip-build   Skip cargo --release build (uses existing QML binary).
  --skip-verify  Skip pre-install self-test verification.
  -h, --help     Show this help message.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --yes|--i-am-nick) I_AM_NICK=1; shift ;;
    --skip-build) SKIP_BUILD=1; shift ;;
    --skip-verify) SKIP_VERIFY=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'Unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
done

validate_backup_root
require_human_or_dry_run "$DRY_RUN" "$I_AM_NICK"

TS="$(date -u +%Y%m%dT%H%M%SZ)"
BACKUP_DIR="$BACKUP_ROOT/$TS"
if [[ -e "$BACKUP_DIR" ]]; then
  BACKUP_DIR="$BACKUP_ROOT/${TS}-$$"
fi

if [[ "$DRY_RUN" == "1" ]]; then
  cat <<EOF
[dry-run] Monolith QML install plan (no files or processes will be touched):
[dry-run] 1. Release build: CARGO_BUILD_JOBS=${CARGO_BUILD_JOBS:-6} cargo build --manifest-path $QML_DIR/Cargo.toml --release --locked --bin monolith-qml-island (skip_build=$SKIP_BUILD)
[dry-run] 2. Self-test verification: cargo test --locked + run-private.sh p3-bridge offscreen (skip_verify=$SKIP_VERIFY)
[dry-run] 3. Create backup + manifest.json + SHA256SUMS at: $BACKUP_DIR
[dry-run]    - Back up autostart entry: $AUTOSTART_FILE
[dry-run]    - Back up panel helper: $ANCHOR_LINK
[dry-run]    - Snapshot shared config (never moved/deleted): $MONOLITH_CONFIG_DIR/{settings,layout,appearance}.json
[dry-run] 4. Stop running island cleanly ($SYSTEMD_UNIT / $MONOLITH_STATE_DIR/status.json)
[dry-run] 5. Write autostart Exec -> "$QML_RUN" --overlay --ui island
[dry-run] 6. Update panel helper symlink $ANCHOR_LINK -> $QML_ANCHOR
[dry-run] 7. Reload systemd --user daemon and start QML island
[dry-run] 8. Health-check (status.json + panel.sock + process alive + window mapped); auto-rollback on failure
[dry-run] Shared data dirs untouched: $MONOLITH_CONFIG_DIR and $MONOLITH_STATE_DIR
EOF
  exit 0
fi

# 1. Release build
if [[ "$SKIP_BUILD" != "1" ]]; then
  printf '[install] Building monolith-qml-island (release, CARGO_BUILD_JOBS=%s)...\n' "${CARGO_BUILD_JOBS:-6}"
  local_scope=()
  if command -v systemd-run >/dev/null 2>&1 && systemd-run --user --scope -q true 2>/dev/null; then
    local_scope=(systemd-run --user --scope -q -p MemoryMax=14G -p MemoryHigh=12G)
  fi
  (
    cd "$QML_DIR"
    CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-6}" \
      "${local_scope[@]}" nice -n 15 ionice -c3 \
      cargo build --release --locked --bin monolith-qml-island
  )
fi

if [[ ! -x "$QML_BIN" ]]; then
  printf 'FAIL: QML binary not found or not executable: %s\n' "$QML_BIN" >&2
  exit 1
fi

# 2. Verify QML build before touching anything live
if [[ "$SKIP_VERIFY" != "1" ]]; then
  if [[ -n "${MONOLITH_INSTALL_VERIFY_CMD:-}" ]]; then
    printf '[install] Running custom verification command...\n'
    bash -c "$MONOLITH_INSTALL_VERIFY_CMD"
  else
    printf '[install] Verifying QML release build (cargo test + offscreen bridge self-test)...\n'
    (
      cd "$QML_DIR"
      CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-6}" nice -n 15 ionice -c3 cargo test --locked
    )
    verify_out="$(mktemp -d "${TMPDIR:-/tmp}/monolith-install-verify.XXXXXX")"
    trap 'rm -rf -- "$verify_out"' EXIT
    MONOLITH_BIN="$QML_BIN" MONOLITH_SCRATCH="$verify_out" \
      "$SCRIPT_DIR/run-private.sh" p3-bridge offscreen "$verify_out/evidence"
    grep -q '^QML_TEST_DONE ok=true' "$verify_out/evidence/app.log"
    rm -rf -- "$verify_out"
    trap - EXIT
  fi
fi

# 3. Back up every file we will replace (plus config snapshots)
printf '[install] Creating verified backup in %s...\n' "$BACKUP_DIR"
mkdir -p "$BACKUP_DIR/files" "$BACKUP_DIR/config-snapshot"

live_pid=""
live_exe=""
if kv="$(read_status_json_fields 2>/dev/null)"; then
  live_pid="$(printf '%s\n' "$kv" | awk -F= '$1=="pid"{print $2}')"
  if [[ -n "$live_pid" ]] && kill -0 "$live_pid" 2>/dev/null; then
    if [[ -r "/proc/$live_pid/exe" ]]; then
      live_exe="$(readlink -f -- "/proc/$live_pid/exe" 2>/dev/null || true)"
      live_exe="${live_exe% (deleted)}"
    fi
  else
    live_pid=""
  fi
fi

if [[ -e "$AUTOSTART_FILE" || -L "$AUTOSTART_FILE" ]]; then
  cp -a -- "$AUTOSTART_FILE" "$BACKUP_DIR/files/hermes-island.desktop"
fi

if [[ -e "$ANCHOR_LINK" || -L "$ANCHOR_LINK" ]]; then
  if [[ -L "$ANCHOR_LINK" ]]; then
    resolved_anchor="$(readlink -f -- "$ANCHOR_LINK" 2>/dev/null || true)"
    if [[ -n "$resolved_anchor" && -f "$resolved_anchor" ]]; then
      cp -p -- "$resolved_anchor" "$BACKUP_DIR/files/anchor-client.py.target"
    fi
  elif [[ -f "$ANCHOR_LINK" ]]; then
    cp -p -- "$ANCHOR_LINK" "$BACKUP_DIR/files/anchor-client.py"
  fi
fi

for cfg_name in settings.json layout.json appearance.json; do
  if [[ -f "$MONOLITH_CONFIG_DIR/$cfg_name" ]]; then
    cp -p -- "$MONOLITH_CONFIG_DIR/$cfg_name" "$BACKUP_DIR/config-snapshot/$cfg_name"
  fi
done

systemd_was_active="false"
if systemd_available && systemctl --user is-active --quiet "$SYSTEMD_UNIT" 2>/dev/null; then
  systemd_was_active="true"
fi

python3 - "$BACKUP_DIR" "$TS" "$REPO_ROOT" "$QML_BIN" \
  "$AUTOSTART_FILE" "$ANCHOR_LINK" "$SYSTEMD_UNIT" "$systemd_was_active" \
  "$live_pid" "$live_exe" <<'PY'
import hashlib, json, os, stat, sys

(
    backup_dir, ts, repo_root, qml_bin,
    autostart_file, anchor_link, systemd_unit, systemd_was_active,
    live_pid, live_exe
) = sys.argv[1:11]

def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()

def describe_entry(name, target_path, backup_rel, target_backup_rel=None):
    entry = {
        "name": name,
        "target_path": target_path,
        "existed": False,
        "kind": "absent",
        "mode": None,
        "symlink_target": None,
        "backup_relpath": None,
        "sha256": None,
    }
    if os.path.lexists(target_path):
        st = os.lstat(target_path)
        entry["existed"] = True
        if stat.S_ISLNK(st.st_mode):
            entry["kind"] = "symlink"
            entry["symlink_target"] = os.readlink(target_path)
            if target_backup_rel:
                tb = os.path.join(backup_dir, target_backup_rel)
                if os.path.isfile(tb):
                    entry["backup_relpath"] = target_backup_rel
                    entry["sha256"] = sha256(tb)
        elif stat.S_ISREG(st.st_mode):
            entry["kind"] = "file"
            entry["mode"] = oct(stat.S_IMODE(st.st_mode))
            bf = os.path.join(backup_dir, backup_rel)
            if os.path.isfile(bf):
                entry["backup_relpath"] = backup_rel
                entry["sha256"] = sha256(bf)
    return entry

manifest = {
    "version": 2,
    "created_utc": ts,
    "repo_root": repo_root,
    "systemd_unit": systemd_unit,
    "systemd_was_active": systemd_was_active == "true",
    "previous_pid": int(live_pid) if live_pid.isdigit() else None,
    "previous_exe": live_exe or None,
    "qml_binary": {
        "target_path": qml_bin,
        "sha256": sha256(qml_bin) if os.path.isfile(qml_bin) else None,
    },
    "entries": [
        describe_entry("autostart_desktop", autostart_file, "files/hermes-island.desktop"),
        describe_entry(
            "anchor_client",
            anchor_link,
            "files/anchor-client.py",
            "files/anchor-client.py.target",
        ),
    ],
    "config_snapshots": [
        {
            "file": name,
            "backup_relpath": f"config-snapshot/{name}",
            "sha256": sha256(os.path.join(backup_dir, "config-snapshot", name)),
            "snapshot_only": True,
        }
        for name in ("settings.json", "layout.json", "appearance.json")
        if os.path.isfile(os.path.join(backup_dir, "config-snapshot", name))
    ],
}

with open(os.path.join(backup_dir, "manifest.json"), "w", encoding="utf-8") as f:
    json.dump(manifest, f, indent=2, sort_keys=True)
    f.write("\n")
PY

(
  cd "$BACKUP_DIR"
  find . -type f ! -name SHA256SUMS ! -name journal.log -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS
  sha256sum -c SHA256SUMS >/dev/null
)
printf '%s\n' "$TS" > "$BACKUP_ROOT/.latest"
append_journal "$BACKUP_DIR" "STEP backup_verified"

# 4. Stop running island cleanly
append_journal "$BACKUP_DIR" "BEGIN stop_existing"
printf '[install] Stopping running island (if any)...\n'
stop_island_processes "${MONOLITH_STOP_TIMEOUT:-8}"
append_journal "$BACKUP_DIR" "STEP existing_stopped"

# 5. Write autostart & panel helper
append_journal "$BACKUP_DIR" "BEGIN write_autostart"
printf '[install] Updating autostart entry: %s\n' "$AUTOSTART_FILE"
write_autostart_desktop "\"$QML_RUN\" --overlay --ui island"
append_journal "$BACKUP_DIR" "STEP autostart_updated"

if systemd_available; then
  append_journal "$BACKUP_DIR" "BEGIN systemd_reload"
  systemctl --user daemon-reload 2>/dev/null || true
  append_journal "$BACKUP_DIR" "STEP systemd_reloaded"
fi

append_journal "$BACKUP_DIR" "BEGIN swap_panel_helper"
printf '[install] Updating panel helper symlink: %s -> %s\n' "$ANCHOR_LINK" "$QML_ANCHOR"
atomic_symlink "$QML_ANCHOR" "$ANCHOR_LINK"
append_journal "$BACKUP_DIR" "STEP panel_helper_swapped"

# 6. Start QML island
append_journal "$BACKUP_DIR" "BEGIN start_qml"
printf '[install] Starting Monolith QML island...\n'
cleanup_orphaned_runtime_artifacts
start_island_qml
append_journal "$BACKUP_DIR" "STEP qml_started"

# 7. Health check + auto-rollback on failure
append_journal "$BACKUP_DIR" "BEGIN health_check"
if check_island_health "${MONOLITH_HEALTH_TIMEOUT:-15}" "$QML_BIN"; then
  append_journal "$BACKUP_DIR" "STEP health_passed"
  append_journal "$BACKUP_DIR" "STEP install_complete"
  printf '[install] Install complete! Backup: %s\n' "$BACKUP_DIR"
  printf '[install] Rollback anytime with: %s/rollback.sh --yes\n' "$SCRIPT_DIR"
  exit 0
fi

append_journal "$BACKUP_DIR" "FAILED health_check"
printf '[install] ERROR: QML health check failed; running automatic rollback...\n' >&2
if "$SCRIPT_DIR/rollback.sh" --yes --backup "$BACKUP_DIR"; then
  append_journal "$BACKUP_DIR" "STEP auto_rollback_complete"
  printf '[install] Auto-rollback succeeded; previous setup restored.\n' >&2
else
  append_journal "$BACKUP_DIR" "FAILED auto_rollback"
  printf '[install] CRITICAL: Auto-rollback failed! Inspect %s\n' "$BACKUP_DIR" >&2
fi
exit 1
