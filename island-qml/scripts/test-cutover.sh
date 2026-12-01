#!/usr/bin/env bash
# End-to-end tests for install.sh, rollback.sh, and status.sh inside a fully isolated
# fake HOME/XDG tree (fake binaries, fake autostart, fake systemd --user, fake panel helper).
# Never touches real HOME, real Monolith, or /home/* user data.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
QML_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
WT_DIR="$(cd -- "$QML_DIR/.." && pwd)"

REAL_HOME="$HOME"
REAL_CONFIG="${XDG_CONFIG_HOME:-$REAL_HOME/.config}"
REAL_STATE="${XDG_STATE_HOME:-$REAL_HOME/.local/state}"
REAL_CUTOVER_BACKUPS="$REAL_HOME/Hermes/Backups/monolith-cutover"

# Snapshot real user files BEFORE anything runs (read-only checksums)
REAL_WATCH_LIST=(
  "$REAL_CONFIG/autostart/hermes-island.desktop"
  "$REAL_STATE/monolith/anchor-client.py"
  "$REAL_CONFIG/monolith/settings.json"
  "$REAL_CONFIG/monolith/layout.json"
  "$REAL_CONFIG/monolith/appearance.json"
  "$REAL_HOME/Hermes/Monolith/island-tauri/run.sh"
  "$REAL_HOME/Hermes/Monolith/island/anchor-client.py"
)

snapshot_real_home() {
  python3 - "$REAL_CUTOVER_BACKUPS" "${REAL_WATCH_LIST[@]}" <<'PY'
import hashlib, os, sys
backup_dir = sys.argv[1]
paths = sys.argv[2:]
print(f"BACKUP_DIR_EXISTS={os.path.exists(backup_dir)}")
if os.path.isdir(backup_dir):
    print("BACKUP_ENTRIES=" + ",".join(sorted(os.listdir(backup_dir))))
for p in paths:
    if os.path.islink(p):
        target = os.readlink(p)
        print(f"{p}|symlink|{target}")
    elif os.path.isfile(p):
        h = hashlib.sha256(open(p, "rb").read()).hexdigest()
        print(f"{p}|file|{h}")
    else:
        print(f"{p}|missing|")
PY
}

REAL_BEFORE="$(snapshot_real_home)"

SCRATCH="${MONOLITH_SCRATCH:-${XDG_CACHE_HOME:-$REAL_HOME/.cache}/monolith-qml-port}"
FAKE_ROOT="$(mktemp -d "${SCRATCH%/}/p10-fake-XXXXXX")"
mkdir -p "$FAKE_ROOT"
cleanup() {
  # Stop any fake daemons still running inside FAKE_ROOT
  if [[ -f "$FAKE_ROOT/sys/daemon.pid" ]]; then
    local dpid
    dpid="$(cat "$FAKE_ROOT/sys/daemon.pid" 2>/dev/null || true)"
    if [[ -n "$dpid" ]]; then
      kill -KILL "$dpid" 2>/dev/null || true
    fi
  fi
  rm -rf -- "$FAKE_ROOT"
}
trap cleanup EXIT

FAKE_HOME="$FAKE_ROOT/scratch_home"
FAKE_CONFIG="$FAKE_ROOT/xdg_config"
FAKE_STATE="$FAKE_ROOT/xdg_state"
FAKE_RUNTIME="$FAKE_ROOT/runtime"
FAKE_BIN="$FAKE_ROOT/bin"
FAKE_SYS="$FAKE_ROOT/sys"
FAKE_REPO="$FAKE_ROOT/repo"
FAKE_BACKUP="$FAKE_HOME/Hermes/Backups/monolith-cutover"

mkdir -p "$FAKE_HOME/Hermes/Backups" \
  "$FAKE_CONFIG/autostart" \
  "$FAKE_CONFIG/monolith" \
  "$FAKE_STATE/monolith" \
  "$FAKE_RUNTIME" \
  "$FAKE_BIN" \
  "$FAKE_SYS" \
  "$FAKE_REPO/island-tauri/src-tauri/target/release" \
  "$FAKE_REPO/island" \
  "$FAKE_REPO/island-qml/target/release" \
  "$FAKE_REPO/island-qml/scripts"
chmod 700 "$FAKE_RUNTIME"

# Seed shared user config & state files (must never be moved/deleted/corrupted)
cat > "$FAKE_CONFIG/monolith/settings.json" <<'JSON'
{"hoverDelay":210,"notchWidth":160,"customFutureKey":{"keep":true}}
JSON
cat > "$FAKE_CONFIG/monolith/layout.json" <<'JSON'
{"version":1,"buttons":[{"id":"b1","action":"terminal"}]}
JSON
cat > "$FAKE_CONFIG/monolith/appearance.json" <<'JSON'
"neutral"
JSON
cat > "$FAKE_STATE/monolith/shelf.json" <<'JSON'
{"items":["/tmp/demo.txt"]}
JSON

# Fake island daemon module imported by fake Tauri & fake QML executables
cat > "$FAKE_ROOT/fake_island.py" <<'PY'
import json, os, signal, socket, sys, time

def run(kind, state_dir, runtime_dir, sys_dir):
    os.makedirs(state_dir, exist_ok=True)
    os.makedirs(runtime_dir, exist_ok=True)

    unhealthy_flag = os.path.join(sys_dir, "qml_unhealthy")
    hang_flag = os.path.join(sys_dir, "qml_hang_sigterm")

    if kind == "qml" and os.path.exists(unhealthy_flag):
        mode = open(unhealthy_flag).read().strip()
        if mode == "crash":
            sys.exit(2)

    pid = os.getpid()
    with open(os.path.join(sys_dir, "daemon.pid"), "w") as f:
        f.write(str(pid))

    sock_path = os.path.join(runtime_dir, "panel.sock")
    if os.path.exists(sock_path):
        os.unlink(sock_path)

    srv = None
    if not (kind == "qml" and os.path.exists(unhealthy_flag)):
        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        srv.bind(sock_path)
        srv.listen(8)
        srv.settimeout(0.2)

    bounds = {"x": 100, "y": 0, "width": 1180, "height": 800}
    if kind == "qml" and os.path.exists(unhealthy_flag):
        bounds = None

    status_obj = {
        "online": True,
        "pid": pid,
        "updated": time.time(),
        "mode": "idle",
        "view": "terminal",
        "bounds": bounds,
        "windowId": None,
    }
    status_path = os.path.join(state_dir, "status.json")
    tmp_status = status_path + f".tmp.{pid}"
    with open(tmp_status, "w") as f:
        json.dump(status_obj, f)
    os.replace(tmp_status, status_path)

    running = True

    def handle_sigterm(signum, frame):
        nonlocal running
        if kind == "qml" and os.path.exists(hang_flag):
            return
        running = False

    signal.signal(signal.SIGTERM, handle_sigterm)
    signal.signal(signal.SIGINT, handle_sigterm)

    while running:
        if srv is not None:
            try:
                conn, _ = srv.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            with conn:
                data = conn.recv(256)
                if data.startswith(b"status"):
                    reply = dict(status_obj)
                    reply["updated"] = time.time()
                    conn.sendall((json.dumps(reply) + "\n").encode())
        else:
            time.sleep(0.2)

    if srv is not None:
        srv.close()
    if os.path.exists(sock_path):
        try:
            os.unlink(sock_path)
        except OSError:
            pass
    if os.path.exists(status_path):
        try:
            cur = json.load(open(status_path))
            if cur.get("pid") == pid:
                os.unlink(status_path)
        except Exception:
            pass
PY

cat > "$FAKE_REPO/island-tauri/src-tauri/target/release/hermes-island" <<EOF
#!/usr/bin/env python3
import sys
sys.path.insert(0, "$FAKE_ROOT")
import fake_island
fake_island.run("tauri", "$FAKE_STATE/monolith", "$FAKE_RUNTIME", "$FAKE_SYS")
EOF
chmod +x "$FAKE_REPO/island-tauri/src-tauri/target/release/hermes-island"

cat > "$FAKE_REPO/island-tauri/run.sh" <<EOF
#!/usr/bin/env bash
exec "$FAKE_REPO/island-tauri/src-tauri/target/release/hermes-island" "\$@"
EOF
chmod +x "$FAKE_REPO/island-tauri/run.sh"

cat > "$FAKE_REPO/island/anchor-client.py" <<'PY'
#!/usr/bin/env python3
print('{"online": true, "runtime": "tauri"}')
PY
chmod +x "$FAKE_REPO/island/anchor-client.py"

cat > "$FAKE_REPO/island-qml/target/release/monolith-qml-island" <<EOF
#!/usr/bin/env python3
import sys
sys.path.insert(0, "$FAKE_ROOT")
import fake_island
fake_island.run("qml", "$FAKE_STATE/monolith", "$FAKE_RUNTIME", "$FAKE_SYS")
EOF
chmod +x "$FAKE_REPO/island-qml/target/release/monolith-qml-island"

cp -p "$SCRIPT_DIR/run-qml.sh" "$FAKE_REPO/island-qml/scripts/run-qml.sh"
cp -p "$SCRIPT_DIR/anchor-client-qml.py" "$FAKE_REPO/island-qml/scripts/anchor-client-qml.py"
chmod +x "$FAKE_REPO/island-qml/scripts/run-qml.sh" "$FAKE_REPO/island-qml/scripts/anchor-client-qml.py"

# Fake systemctl + systemd-run shims
cat > "$FAKE_BIN/systemctl" <<EOF
#!/usr/bin/env python3
import os, re, shlex, signal, subprocess, sys, time

args = sys.argv[1:]
if "--user" not in args:
    sys.exit(1)

sys_dir = "$FAKE_SYS"
desktop = "$FAKE_CONFIG/autostart/hermes-island.desktop"
unit = r"app-hermes\\x2disland@autostart.service"
unit_plain = "app-hermes\\x2disland@autostart.service"
exec_file = os.path.join(sys_dir, "unit.exec")
pid_file = os.path.join(sys_dir, "daemon.pid")
kill_flag = os.path.join(sys_dir, "kill_on_reload")

def load_desktop_exec():
    if not os.path.isfile(desktop):
        return ""
    for line in open(desktop):
        if line.startswith("Exec="):
            return line[5:].strip()
    return ""

def alive_pid():
    if not os.path.isfile(pid_file):
        return None
    try:
        pid = int(open(pid_file).read().strip())
        os.kill(pid, 0)
        return pid
    except Exception:
        return None

if "show-environment" in args:
    sys.exit(0)

if "daemon-reload" in args:
    if os.path.exists(kill_flag):
        os.unlink(kill_flag)
        os.kill(os.getppid(), signal.SIGKILL)
    with open(exec_file, "w") as f:
        f.write(load_desktop_exec())
    sys.exit(0)

if "show" in args:
    if os.path.isfile(desktop):
        print("loaded")
        sys.exit(0)
    print("not-found")
    sys.exit(0)

if "is-active" in args:
    pid = alive_pid()
    if pid is not None:
        if "--quiet" not in args:
            print("active")
        sys.exit(0)
    if "--quiet" not in args:
        print("inactive")
    sys.exit(3)

if "stop" in args:
    pid = alive_pid()
    if pid is not None:
        try:
            os.kill(pid, signal.SIGTERM)
        except OSError:
            pass
        for _ in range(10):
            try:
                os.kill(pid, 0)
                time.sleep(0.1)
            except OSError:
                break
    sys.exit(0)

if "start" in args:
    cmd_str = open(exec_file).read().strip() if os.path.isfile(exec_file) else load_desktop_exec()
    if not cmd_str:
        sys.exit(1)
    argv = shlex.split(cmd_str)
    subprocess.Popen(
        argv,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    sys.exit(0)

sys.exit(0)
EOF
chmod +x "$FAKE_BIN/systemctl"

cat > "$FAKE_BIN/systemd-run" <<'EOF'
#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do
  case "$1" in
    --scope|--user|--collect|--quiet|-q) shift ;;
    --unit=*|--property=*|-p)
      if [[ "$1" == "-p" ]]; then shift 2; else shift; fi ;;
    --) shift; break ;;
    *) break ;;
  esac
done
if [[ $# -eq 0 ]]; then
  exit 0
fi
exec "$@"
EOF
chmod +x "$FAKE_BIN/systemd-run"

# Seed initial autostart & panel helper pointing to Tauri
cat > "$FAKE_CONFIG/autostart/hermes-island.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Monolith
Comment=Monolith dynamic island overlay
Exec="$FAKE_REPO/island-tauri/run.sh" --overlay
Path=$FAKE_REPO
Terminal=false
X-KDE-autostart-phase=2
EOF
ln -s "$FAKE_REPO/island/anchor-client.py" "$FAKE_STATE/monolith/anchor-client.py"

FAKE_ENV=(
  env -i
  PATH="$FAKE_BIN:/usr/bin:/bin"
  HOME="$FAKE_HOME"
  XDG_CONFIG_HOME="$FAKE_CONFIG"
  XDG_STATE_HOME="$FAKE_STATE"
  XDG_RUNTIME_DIR="$FAKE_RUNTIME"
  MONOLITH_REPO_ROOT="$FAKE_REPO"
  MONOLITH_RUNTIME_DIR="$FAKE_RUNTIME"
  MONOLITH_TAURI_BIN="$FAKE_REPO/island-tauri/src-tauri/target/release/hermes-island"
  MONOLITH_TAURI_RUN="$FAKE_REPO/island-tauri/run.sh"
  MONOLITH_TAURI_ANCHOR="$FAKE_REPO/island/anchor-client.py"
  MONOLITH_QML_BIN="$FAKE_REPO/island-qml/target/release/monolith-qml-island"
  MONOLITH_QML_RUN="$FAKE_REPO/island-qml/scripts/run-qml.sh"
  MONOLITH_QML_ANCHOR="$FAKE_REPO/island-qml/scripts/anchor-client-qml.py"
  MONOLITH_BACKUP_ROOT="$FAKE_BACKUP"
  MONOLITH_INSTALL_VERIFY_CMD="true"
  MONOLITH_STOP_TIMEOUT=1
  MONOLITH_HEALTH_TIMEOUT=5
  LANG=C.UTF-8
)

run_in_pty() {
  python3 - "$@" <<'PY'
import os, pty, select, sys
cmd = sys.argv[1:]
pid, fd = pty.fork()
if pid == 0:
    os.execvpe(cmd[0], cmd, os.environ)
out = bytearray()
while True:
    r, _, _ = select.select([fd], [], [], 0.5)
    if fd in r:
        try:
            chunk = os.read(fd, 4096)
        except OSError:
            break
        if not chunk:
            break
        out.extend(chunk)
    else:
        done, status = os.waitpid(pid, os.WNOHANG)
        if done:
            # Drain remaining output
            while True:
                try:
                    chunk = os.read(fd, 4096)
                    if not chunk:
                        break
                    out.extend(chunk)
                except OSError:
                    break
            os.close(fd)
            sys.stdout.buffer.write(out)
            sys.exit(os.waitstatus_to_exitcode(status) if not os.WIFSIGNALED(status) else 128 + os.WTERMSIG(status))
_, status = os.waitpid(pid, 0)
os.close(fd)
sys.stdout.buffer.write(out)
sys.exit(os.waitstatus_to_exitcode(status) if not os.WIFSIGNALED(status) else 128 + os.WTERMSIG(status))
PY
}

tree_checksum() {
  python3 - "$FAKE_ROOT" <<'PY'
import hashlib, os, sys
root = sys.argv[1]
lines = []
for dirpath, dirnames, filenames in os.walk(root):
    dirnames.sort()
    filenames.sort()
    for name in dirnames + filenames:
        full = os.path.join(dirpath, name)
        rel = os.path.relpath(full, root)
        if os.path.islink(full):
            lines.append(f"L {rel} -> {os.readlink(full)}")
        elif os.path.isfile(full):
            h = hashlib.sha256(open(full, "rb").read()).hexdigest()
            lines.append(f"F {rel} {h}")
        elif os.path.isdir(full):
            lines.append(f"D {rel}")
print("\n".join(sorted(lines)))
PY
}

# Start initial fake Tauri island via fake systemctl
"${FAKE_ENV[@]}" "$FAKE_BIN/systemctl" --user daemon-reload
"${FAKE_ENV[@]}" "$FAKE_BIN/systemctl" --user start 'app-hermes\x2disland@autostart.service'
for _ in $(seq 1 30); do
  [[ -S "$FAKE_RUNTIME/panel.sock" && -f "$FAKE_STATE/monolith/status.json" ]] && break
  sleep 0.1
done
[[ -S "$FAKE_RUNTIME/panel.sock" && -f "$FAKE_STATE/monolith/status.json" ]] || {
  echo "FAIL: fake Tauri did not start" >&2
  exit 1
}

echo "[test-cutover] T1: safety guards (--yes + tty + no lowercase backups)"
for sc in install.sh rollback.sh status.sh; do
  # Missing --yes even with PTY -> must fail
  if "${FAKE_ENV[@]}" python3 -c 'import pty,sys,os; sys.exit(0)' >/dev/null 2>&1; then
    if run_in_pty "${FAKE_ENV[@]}" "$SCRIPT_DIR/$sc" >/dev/null 2>&1; then
      echo "FAIL: $sc ran without --yes" >&2; exit 1
    fi
  fi
  # Missing TTY even with --yes -> must fail
  if "${FAKE_ENV[@]}" "$SCRIPT_DIR/$sc" --yes </dev/null >/dev/null 2>&1; then
    echo "FAIL: $sc ran without attached terminal" >&2; exit 1
  fi
done
# Lowercase backups path must be refused
if env HOME="$FAKE_HOME" MONOLITH_BACKUP_ROOT="$FAKE_HOME/Hermes/backups/monolith-cutover" \
  "$SCRIPT_DIR/install.sh" --dry-run >/dev/null 2>&1; then
  echo "FAIL: lowercase backups path was accepted" >&2; exit 1
fi

echo "[test-cutover] T2: --dry-run touches nothing (full fake tree checksum)"
BEFORE_DRY="$(tree_checksum)"
"${FAKE_ENV[@]}" "$SCRIPT_DIR/status.sh" --dry-run | grep -q '\[dry-run\]'
"${FAKE_ENV[@]}" "$SCRIPT_DIR/install.sh" --dry-run | grep -q '\[dry-run\]'
"${FAKE_ENV[@]}" "$SCRIPT_DIR/rollback.sh" --dry-run | grep -q '\[dry-run\]'
AFTER_DRY="$(tree_checksum)"
[[ "$BEFORE_DRY" == "$AFTER_DRY" ]] || {
  echo "FAIL: --dry-run mutated fake tree!" >&2
  diff -u <(printf '%s\n' "$BEFORE_DRY") <(printf '%s\n' "$AFTER_DRY") || true
  exit 1
}

echo "[test-cutover] T3: status.sh before cutover (--yes and legacy --i-am-nick alias)"
st_out="$(run_in_pty "${FAKE_ENV[@]}" "$SCRIPT_DIR/status.sh" --yes)"
printf '%s\n' "$st_out" | grep -q 'active_app: *tauri'
st_alias="$(run_in_pty "${FAKE_ENV[@]}" "$SCRIPT_DIR/status.sh" --i-am-nick)"
printf '%s\n' "$st_alias" | grep -q 'active_app: *tauri'

echo "[test-cutover] T4: happy-path install.sh -> status.sh -> shared configs preserved"
CFG_BEFORE="$(sha256sum "$FAKE_CONFIG/monolith/settings.json" "$FAKE_CONFIG/monolith/layout.json" "$FAKE_CONFIG/monolith/appearance.json" "$FAKE_STATE/monolith/shelf.json")"
inst_out="$(run_in_pty "${FAKE_ENV[@]}" "$SCRIPT_DIR/install.sh" --yes --skip-build)"
printf '%s\n' "$inst_out" | grep -q 'Cutover to QML complete'

st_qml="$(run_in_pty "${FAKE_ENV[@]}" "$SCRIPT_DIR/status.sh" --yes)"
printf '%s\n' "$st_qml" | grep -q 'active_app: *qml'
printf '%s\n' "$st_qml" | grep -q 'autostart: *qml'
printf '%s\n' "$st_qml" | grep -q 'panel_helper: *qml'
printf '%s\n' "$st_qml" | grep -q '\[verified | STEP cutover_complete\]'

# Verify backup directory, manifest, and SHA256SUMS
LATEST_BKP="$(find "$FAKE_BACKUP" -mindepth 1 -maxdepth 1 -type d | sort | tail -n1)"
[[ -f "$LATEST_BKP/manifest.json" && -f "$LATEST_BKP/files/hermes-island" ]]
(cd "$LATEST_BKP" && sha256sum -c SHA256SUMS >/dev/null)
CFG_AFTER="$(sha256sum "$FAKE_CONFIG/monolith/settings.json" "$FAKE_CONFIG/monolith/layout.json" "$FAKE_CONFIG/monolith/appearance.json" "$FAKE_STATE/monolith/shelf.json")"
[[ "$CFG_BEFORE" == "$CFG_AFTER" ]] || { echo "FAIL: shared config/state modified during cutover" >&2; exit 1; }

echo "[test-cutover] T5: hung QML (ignores SIGTERM) -> rollback.sh forces SIGKILL & restores Tauri"
touch "$FAKE_SYS/qml_hang_sigterm"
rb1_out="$(run_in_pty "${FAKE_ENV[@]}" "$SCRIPT_DIR/rollback.sh" --yes)"
rm -f "$FAKE_SYS/qml_hang_sigterm"
printf '%s\n' "$rb1_out" | grep -q 'Rollback complete'
st_rb1="$(run_in_pty "${FAKE_ENV[@]}" "$SCRIPT_DIR/status.sh" --yes)"
printf '%s\n' "$st_rb1" | grep -q 'active_app: *tauri'
printf '%s\n' "$st_rb1" | grep -q 'autostart: *tauri'
printf '%s\n' "$st_rb1" | grep -q 'panel_helper: *tauri'

echo "[test-cutover] T6: rollback twice (idempotent)"
rb2_out="$(run_in_pty "${FAKE_ENV[@]}" "$SCRIPT_DIR/rollback.sh" --yes)"
printf '%s\n' "$rb2_out" | grep -q 'Rollback complete'
st_rb2="$(run_in_pty "${FAKE_ENV[@]}" "$SCRIPT_DIR/status.sh" --yes)"
printf '%s\n' "$st_rb2" | grep -q 'active_app: *tauri'

echo "[test-cutover] T7: failed QML health check (unmapped window) -> auto-rollback"
printf 'nomap\n' > "$FAKE_SYS/qml_unhealthy"
if run_in_pty "${FAKE_ENV[@]}" "$SCRIPT_DIR/install.sh" --yes --skip-build >"$FAKE_ROOT/t7.log" 2>&1; then
  echo "FAIL: unhealthy QML install unexpectedly succeeded" >&2
  cat "$FAKE_ROOT/t7.log" >&2
  exit 1
fi
rm -f "$FAKE_SYS/qml_unhealthy"
grep -q 'Auto-rollback succeeded' "$FAKE_ROOT/t7.log"
st_t7="$(run_in_pty "${FAKE_ENV[@]}" "$SCRIPT_DIR/status.sh" --yes)"
printf '%s\n' "$st_t7" | grep -q 'active_app: *tauri'
printf '%s\n' "$st_t7" | grep -q 'autostart: *tauri'
printf '%s\n' "$st_t7" | grep -q 'panel_helper: *tauri'

echo "[test-cutover] T8: interrupted install midway (SIGKILL during daemon-reload) -> rollback recovers"
touch "$FAKE_SYS/kill_on_reload"
rc=0
run_in_pty "${FAKE_ENV[@]}" "$SCRIPT_DIR/install.sh" --yes --skip-build >"$FAKE_ROOT/t8.log" 2>&1 || rc=$?
rm -f "$FAKE_SYS/kill_on_reload"
[[ $rc -ne 0 ]] || { echo "FAIL: interrupted install exited 0" >&2; exit 1; }
# Confirm half-swapped state before rollback: autostart points to QML, anchor still points to Tauri, active stopped
grep -q 'run-qml.sh' "$FAKE_CONFIG/autostart/hermes-island.desktop"
[[ "$(readlink "$FAKE_STATE/monolith/anchor-client.py")" == "$FAKE_REPO/island/anchor-client.py" ]]

rb_mid_out="$(run_in_pty "${FAKE_ENV[@]}" "$SCRIPT_DIR/rollback.sh" --yes)"
printf '%s\n' "$rb_mid_out" | grep -q 'Rollback complete'
st_t8="$(run_in_pty "${FAKE_ENV[@]}" "$SCRIPT_DIR/status.sh" --yes)"
printf '%s\n' "$st_t8" | grep -q 'active_app: *tauri'
printf '%s\n' "$st_t8" | grep -q 'autostart: *tauri'
printf '%s\n' "$st_t8" | grep -q 'panel_helper: *tauri'

echo "[test-cutover] T9: real home files completely untouched"
REAL_AFTER="$(snapshot_real_home)"
[[ "$REAL_BEFORE" == "$REAL_AFTER" ]] || {
  echo "FAIL: real home files changed!" >&2
  diff -u <(printf '%s\n' "$REAL_BEFORE") <(printf '%s\n' "$REAL_AFTER") || true
  exit 1
}

echo "CUTOVER TESTS PASS"
