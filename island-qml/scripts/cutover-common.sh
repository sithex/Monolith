#!/usr/bin/env bash
# Shared path resolution, safety guards, process checks, and health probes
# for Monolith QML cutover scripts (never sources or mutates live data dirs).

cutover_init_paths() {
  local script_dir
  script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
  QML_DIR="$(cd -- "$script_dir/.." && pwd)"
  REPO_ROOT="${MONOLITH_REPO_ROOT:-$(cd -- "$QML_DIR/.." && pwd)}"

  local home_dir="${HOME:-/}"
  [[ "$home_dir" == /* ]] || home_dir="/"

  CONFIG_HOME="${XDG_CONFIG_HOME:-$home_dir/.config}"
  STATE_HOME="${XDG_STATE_HOME:-$home_dir/.local/state}"
  MONOLITH_CONFIG_DIR="$CONFIG_HOME/monolith"
  MONOLITH_STATE_DIR="$STATE_HOME/monolith"
  MONOLITH_RUNTIME_DIR="${MONOLITH_RUNTIME_DIR:-$REPO_ROOT/.island-data-overlay}"

  AUTOSTART_FILE="$CONFIG_HOME/autostart/hermes-island.desktop"
  ANCHOR_LINK="$MONOLITH_STATE_DIR/anchor-client.py"
  SYSTEMD_UNIT='app-hermes\x2disland@autostart.service'

  TAURI_BIN="${MONOLITH_TAURI_BIN:-$REPO_ROOT/island-tauri/src-tauri/target/release/hermes-island}"
  TAURI_RUN="${MONOLITH_TAURI_RUN:-$REPO_ROOT/island-tauri/run.sh}"
  TAURI_ANCHOR="${MONOLITH_TAURI_ANCHOR:-$REPO_ROOT/island/anchor-client.py}"

  QML_BIN="${MONOLITH_QML_BIN:-$QML_DIR/target/release/monolith-qml-island}"
  QML_RUN="${MONOLITH_QML_RUN:-$script_dir/run-qml.sh}"
  QML_ANCHOR="${MONOLITH_QML_ANCHOR:-$script_dir/anchor-client-qml.py}"

  BACKUP_ROOT="${MONOLITH_BACKUP_ROOT:-$home_dir/Hermes/Backups/monolith-cutover}"
}

validate_backup_root() {
  case "/$BACKUP_ROOT/" in
    */backups/*)
      printf 'FAIL: backup path must use capital Backups, got: %s\n' "$BACKUP_ROOT" >&2
      exit 2
      ;;
  esac
}

require_human_or_dry_run() {
  local dry_run="$1"
  local i_am_nick="$2"
  if [[ "$dry_run" == "1" ]]; then
    return 0
  fi
  if [[ "$i_am_nick" != "1" ]]; then
    printf 'Refusing to run without --i-am-nick (use --dry-run to preview).\n' >&2
    exit 2
  fi
  if [[ ! ( -t 0 && -t 1 ) ]]; then
    printf 'Refusing to run without an attached interactive terminal (use --dry-run to preview).\n' >&2
    exit 2
  fi
}

append_journal() {
  local backup_dir="$1"
  local entry="$2"
  [[ -d "$backup_dir" ]] || return 0
  printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$entry" >> "$backup_dir/journal.log"
}

sha256_of_file() {
  local path="$1"
  sha256sum -- "$path" | awk '{print $1}'
}

read_status_json_fields() {
  local status_file="$MONOLITH_STATE_DIR/status.json"
  [[ -r "$status_file" ]] || return 1
  python3 - "$status_file" <<'PY'
import json, sys, time
try:
    with open(sys.argv[1], "r", encoding="utf-8") as f:
        data = json.load(f)
except Exception:
    sys.exit(1)
pid = data.get("pid")
updated = data.get("updated")
online = bool(data.get("online", False))
mode = str(data.get("mode", ""))
view = str(data.get("view", ""))
bounds = data.get("bounds")
win_id = data.get("windowId")
mapped = False
if isinstance(bounds, dict):
    w = bounds.get("width", 0) or 0
    h = bounds.get("height", 0) or 0
    mapped = (w > 0 and h > 0)
if win_id is not None and str(win_id) != "":
    mapped = True
age = 999999.0
if isinstance(updated, (int, float)):
    age = max(0.0, time.time() - float(updated))
print(f"pid={pid if isinstance(pid, int) else ''}")
print(f"online={'1' if online else '0'}")
print(f"age={age:.2f}")
print(f"mode={mode}")
print(f"view={view}")
print(f"mapped={'1' if mapped else '0'}")
PY
}

proc_matches_bin() {
  local pid="$1"
  local expected_bin="$2"
  [[ -n "$pid" && "$pid" =~ ^[0-9]+$ ]] || return 1
  kill -0 "$pid" 2>/dev/null || return 1

  local expected_real
  expected_real="$(realpath -m -- "$expected_bin" 2>/dev/null || printf '%s' "$expected_bin")"

  local exe_path=""
  if [[ -r "/proc/$pid/exe" ]]; then
    exe_path="$(readlink -f -- "/proc/$pid/exe" 2>/dev/null || true)"
    exe_path="${exe_path% (deleted)}"
  fi
  if [[ -n "$exe_path" && "$exe_path" == "$expected_real" ]]; then
    return 0
  fi

  if [[ -r "/proc/$pid/cmdline" ]]; then
    local cmd_match
    cmd_match="$(python3 - "/proc/$pid/cmdline" "$expected_bin" "$expected_real" <<'PY'
import os, sys
try:
    raw = open(sys.argv[1], "rb").read()
except OSError:
    sys.exit(1)
args = [a.decode("utf-8", "replace") for a in raw.split(b"\x00") if a]
targets = {sys.argv[2], sys.argv[3]}
for a in args[:2]:
    if a in targets or os.path.realpath(a) in targets:
        print("1")
        sys.exit(0)
sys.exit(1)
PY
)" || true
    if [[ "$cmd_match" == "1" ]]; then
      return 0
    fi
  fi
  return 1
}

classify_pid() {
  local pid="$1"
  if proc_matches_bin "$pid" "$QML_BIN"; then
    printf 'qml\n'
  elif proc_matches_bin "$pid" "$TAURI_BIN"; then
    printf 'tauri\n'
  elif [[ -r "/proc/$pid/exe" ]]; then
    local exe
    exe="$(readlink -f -- "/proc/$pid/exe" 2>/dev/null || true)"
    case "$(basename -- "${exe% (deleted)}")" in
      monolith-qml-island) printf 'qml\n' ;;
      hermes-island) printf 'tauri\n' ;;
      *) printf 'unknown\n' ;;
    esac
  else
    printf 'unknown\n'
  fi
}

query_panel_sock() {
  local sock_path="$MONOLITH_RUNTIME_DIR/panel.sock"
  [[ -S "$sock_path" ]] || return 1
  python3 - "$sock_path" <<'PY'
import json, socket, sys
sock_path = sys.argv[1]
try:
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
        s.settimeout(1.0)
        s.connect(sock_path)
        s.sendall(b"status\n")
        buf = b""
        while b"\n" not in buf:
            chunk = s.recv(4096)
            if not chunk or len(buf) > 32768:
                break
            buf += chunk
    line = buf.split(b"\n", 1)[0].decode("utf-8", "strict")
    obj = json.loads(line)
    print(json.dumps(obj, separators=(",", ":")))
except Exception:
    sys.exit(1)
PY
}

systemd_available() {
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl --user show-environment >/dev/null 2>&1
}

systemd_unit_exists() {
  systemd_available || return 1
  local load_state
  load_state="$(systemctl --user show -p LoadState --value "$SYSTEMD_UNIT" 2>/dev/null || true)"
  [[ -n "$load_state" && "$load_state" != "not-found" ]]
}

find_matching_pids() {
  local expected_bin="$1"
  local expected_real pid
  expected_real="$(realpath -m -- "$expected_bin" 2>/dev/null || printf '%s' "$expected_bin")"
  for proc_dir in /proc/[0-9]*; do
    pid="${proc_dir##*/}"
    [[ "$pid" != "$$" && "$pid" != "${PPID:-0}" ]] || continue
    [[ -d "$proc_dir" ]] || continue
    if proc_matches_bin "$pid" "$expected_real"; then
      printf '%s\n' "$pid"
    fi
  done
}

kill_pid_clean_or_force() {
  local pid="$1"
  local timeout_secs="${2:-6}"
  [[ -n "$pid" && "$pid" =~ ^[0-9]+$ ]] || return 0
  kill -0 "$pid" 2>/dev/null || return 0

  kill -TERM "$pid" 2>/dev/null || true
  local ticks=$((timeout_secs * 5))
  local i=0
  while [[ $i -lt $ticks ]]; do
    kill -0 "$pid" 2>/dev/null || return 0
    sleep 0.2
    i=$((i + 1))
  done

  printf 'Process %s did not exit after %ss SIGTERM; sending SIGKILL.\n' "$pid" "$timeout_secs" >&2
  kill -KILL "$pid" 2>/dev/null || true
  i=0
  while [[ $i -lt 25 ]]; do
    kill -0 "$pid" 2>/dev/null || return 0
    sleep 0.2
    i=$((i + 1))
  done
  kill -0 "$pid" 2>/dev/null && return 1 || return 0
}

stop_island_processes() {
  local timeout_secs="${1:-6}"
  local stop_kind="${2:-all}"

  if systemd_available && systemctl --user is-active --quiet "$SYSTEMD_UNIT" 2>/dev/null; then
    systemctl --user stop "$SYSTEMD_UNIT" 2>/dev/null || true
  fi

  local pids=()
  local status_kv status_pid=""
  if status_kv="$(read_status_json_fields 2>/dev/null)"; then
    status_pid="$(printf '%s\n' "$status_kv" | awk -F= '$1=="pid"{print $2}')"
    if [[ -n "$status_pid" ]] && kill -0 "$status_pid" 2>/dev/null; then
      local kind
      kind="$(classify_pid "$status_pid")"
      if [[ "$stop_kind" == "all" || "$kind" == "$stop_kind" || "$kind" == "unknown" ]]; then
        pids+=("$status_pid")
      fi
    fi
  fi

  local p
  if [[ "$stop_kind" == "all" || "$stop_kind" == "tauri" ]]; then
    while IFS= read -r p; do
      [[ -n "$p" ]] && pids+=("$p")
    done < <(find_matching_pids "$TAURI_BIN")
  fi
  if [[ "$stop_kind" == "all" || "$stop_kind" == "qml" ]]; then
    while IFS= read -r p; do
      [[ -n "$p" ]] && pids+=("$p")
    done < <(find_matching_pids "$QML_BIN")
  fi

  local seen=""
  for p in "${pids[@]:-}"; do
    [[ -n "$p" ]] || continue
    case " $seen " in
      *" $p "*) continue ;;
    esac
    seen="$seen $p"
    kill_pid_clean_or_force "$p" "$timeout_secs"
  done
}

cleanup_orphaned_runtime_artifacts() {
  # Only remove an orphaned single-half artifact when NO lock is held and NO owner PID is alive.
  local status_file="$MONOLITH_STATE_DIR/status.json"
  local sock_file="$MONOLITH_RUNTIME_DIR/panel.sock"
  local lock1="$MONOLITH_RUNTIME_DIR/island.lock"
  local lock2="$MONOLITH_RUNTIME_DIR/instance.lock"

  python3 - "$status_file" "$sock_file" "$lock1" "$lock2" <<'PY'
import fcntl, json, os, socket, sys

status_file, sock_file, lock1, lock2 = sys.argv[1:5]
locks = []
try:
    for lp in (lock1, lock2):
        if os.path.exists(lp):
            f = open(lp, "r+")
            fcntl.flock(f.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
            locks.append(f)
except OSError:
    sys.exit(0)

try:
    pid_alive = False
    if os.path.exists(status_file):
        try:
            data = json.load(open(status_file, "r", encoding="utf-8"))
            pid = data.get("pid")
            if isinstance(pid, int) and pid > 0 and os.path.exists(f"/proc/{pid}"):
                pid_alive = True
        except Exception:
            pass
    if pid_alive:
        sys.exit(0)

    sock_live = False
    if os.path.exists(sock_file):
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                s.settimeout(0.2)
                s.connect(sock_file)
                sock_live = True
        except OSError:
            sock_live = False
    if sock_live:
        sys.exit(0)

    # Neither lock is held, no live PID, socket is not live. If only one half exists
    # (from a SIGKILL mid-startup), clear it so singleton::reclaim_stale won't fail closed.
    has_status = os.path.lexists(status_file)
    has_sock = os.path.lexists(sock_file)
    if has_status ^ has_sock:
        if has_status:
            os.unlink(status_file)
        if has_sock:
            os.unlink(sock_file)
finally:
    for f in locks:
        f.close()
PY
}

check_island_health() {
  local expected_kind="$1"
  local timeout_secs="${2:-15}"
  local expected_bin="$QML_BIN"
  [[ "$expected_kind" == "tauri" ]] && expected_bin="$TAURI_BIN"

  local deadline=$((SECONDS + timeout_secs))
  local last_reason="waiting for startup"

  while [[ $SECONDS -le $deadline ]]; do
    local kv pid="" online="0" age="999999" mapped="0"
    if kv="$(read_status_json_fields 2>/dev/null)"; then
      pid="$(printf '%s\n' "$kv" | awk -F= '$1=="pid"{print $2}')"
      online="$(printf '%s\n' "$kv" | awk -F= '$1=="online"{print $2}')"
      age="$(printf '%s\n' "$kv" | awk -F= '$1=="age"{print $2}')"
      mapped="$(printf '%s\n' "$kv" | awk -F= '$1=="mapped"{print $2}')"

      local age_ok
      age_ok="$(python3 -c "import sys; print(1 if float(sys.argv[1]) < 12.0 else 0)" "$age" 2>/dev/null || echo 0)"

      if [[ -z "$pid" ]]; then
        last_reason="status.json missing pid"
      elif [[ "$online" != "1" ]]; then
        last_reason="status.json online != true"
      elif [[ "$age_ok" != "1" ]]; then
        last_reason="status.json stale (age=${age}s)"
      elif ! proc_matches_bin "$pid" "$expected_bin"; then
        last_reason="pid $pid is not alive or does not match $expected_bin"
      elif [[ "$mapped" != "1" ]]; then
        last_reason="window not mapped yet (bounds empty/zero and windowId null)"
      else
        local sock_json
        if sock_json="$(query_panel_sock 2>/dev/null)"; then
          local sock_ok
          sock_ok="$(python3 - "$sock_json" "$pid" <<'PY'
import json, sys
try:
    d = json.loads(sys.argv[1])
    want_pid = int(sys.argv[2])
    bounds = d.get("bounds")
    win_id = d.get("windowId")
    mapped = (isinstance(bounds, dict) and (bounds.get("width", 0) or 0) > 0 and (bounds.get("height", 0) or 0) > 0) or (win_id is not None and str(win_id) != "")
    if d.get("online") is True and d.get("pid") == want_pid and mapped:
        print("1")
    else:
        print("0")
except Exception:
    print("0")
PY
)"
          if [[ "$sock_ok" == "1" ]]; then
            printf 'Health check PASS (%s, pid=%s, status.json+panel.sock+process+mapped)\n' "$expected_kind" "$pid"
            return 0
          else
            last_reason="panel.sock reply mismatch (pid=$pid)"
          fi
        else
          last_reason="panel.sock did not respond"
        fi
      fi
    else
      last_reason="status.json not readable yet"
    fi
    sleep 0.25
  done

  printf 'Health check FAIL (%s): %s\n' "$expected_kind" "$last_reason" >&2
  return 1
}

write_autostart_desktop() {
  local exec_line="$1"
  local dir
  dir="$(dirname -- "$AUTOSTART_FILE")"
  mkdir -p "$dir"
  local tmp
  tmp="$(mktemp "$dir/.hermes-island.desktop.XXXXXX")"
  cat > "$tmp" <<EOF
[Desktop Entry]
Type=Application
Name=Monolith
Comment=Monolith dynamic island overlay
Exec=$exec_line
Path=$REPO_ROOT
Terminal=false
X-KDE-autostart-phase=2
EOF
  chmod 0644 "$tmp"
  mv -f -- "$tmp" "$AUTOSTART_FILE"
}

atomic_symlink() {
  local target="$1"
  local link_path="$2"
  local dir
  dir="$(dirname -- "$link_path")"
  mkdir -p "$dir"
  local tmp
  tmp="$(mktemp -u "$dir/.anchor-link.XXXXXX")"
  ln -s -- "$target" "$tmp"
  mv -Tf -- "$tmp" "$link_path"
}

start_island_target() {
  local kind="$1"
  local launcher args=()
  if [[ "$kind" == "qml" ]]; then
    launcher="$QML_RUN"
    args=(--overlay --ui island)
  else
    launcher="$TAURI_RUN"
    args=(--overlay)
  fi

  if systemd_unit_exists; then
    systemctl --user daemon-reload 2>/dev/null || true
    if systemctl --user start "$SYSTEMD_UNIT" 2>/dev/null; then
      return 0
    fi
  fi

  if command -v systemd-run >/dev/null 2>&1 && systemd-run --user --scope -q true 2>/dev/null; then
    nohup systemd-run --user --scope --collect --quiet -- "$launcher" "${args[@]}" </dev/null >/dev/null 2>&1 &
  else
    nohup "$launcher" "${args[@]}" </dev/null >/dev/null 2>&1 &
  fi
}

find_latest_backup() {
  [[ -d "$BACKUP_ROOT" ]] || return 1
  local dir latest=""
  while IFS= read -r dir; do
    [[ -f "$dir/manifest.json" && -f "$dir/SHA256SUMS" ]] && latest="$dir"
  done < <(find "$BACKUP_ROOT" -mindepth 1 -maxdepth 1 -type d | sort)
  [[ -n "$latest" ]] || return 1
  printf '%s\n' "$latest"
}
