"""Narrow user-local hover/click bridge for the Monolith Qt/QML Plasma pill."""
import os
import socket
import sys
import time


def find_repo_root(start):
    override = os.environ.get("MONOLITH_REPO_ROOT", "").strip()
    if override:
        return os.path.realpath(override)
    cur = os.path.dirname(os.path.realpath(start))
    while True:
        if os.path.isfile(os.path.join(cur, "island-tauri", "run.sh")) or os.path.isfile(
            os.path.join(cur, "island-qml", "Cargo.toml")
        ):
            return cur
        parent = os.path.dirname(cur)
        if parent == cur:
            return os.path.dirname(os.path.dirname(os.path.dirname(os.path.realpath(start))))
        cur = parent


ROOT = find_repo_root(__file__)
DATA = os.environ.get("MONOLITH_RUNTIME_DIR", "").strip() or os.path.join(
    ROOT, ".island-data-overlay"
)


def resolve_data_dirs(env=None, root=ROOT):
    env = os.environ if env is None else env
    home = env.get("HOME", "/")
    if not os.path.isabs(home):
        home = "/"
    value = env.get("XDG_STATE_HOME", "")
    state_base = value if os.path.isabs(value) else os.path.join(home, ".local/state")
    state = os.path.join(state_base, "monolith")
    return state


def online():
    import json

    try:
        with open(os.path.join(resolve_data_dirs(), "status.json")) as f:
            state = json.load(f)
        os.kill(state["pid"], 0)
        return time.time() - state["updated"] < 8
    except (OSError, ValueError, KeyError):
        return False


def request(command):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
        client.settimeout(1)
        client.connect(os.path.join(DATA, "panel.sock"))
        client.sendall((command + "\n").encode())
        data = b""
        while b"\n" not in data:
            part = client.recv(4096)
            if not part or len(data) > 16384:
                raise OSError("Invalid panel reply")
            data += part
        return data.split(b"\n", 1)[0].decode()


def parse_args(args):
    if len(args) not in (1, 2) or args[0] not in {
        "status",
        "launch",
        "enter",
        "leave",
        "pin",
        "moved",
    }:
        raise ValueError("Expected status, launch, enter, leave, moved or pin [widget-id]")
    source = ""
    if len(args) == 2:
        if (
            args[0] not in {"pin", "launch"}
            or not args[1].isascii()
            or not args[1].isdigit()
            or not 0 < int(args[1]) <= 4294967295
        ):
            raise ValueError("Invalid notch widget id")
        source = " " + args[1]
    return args[0], source


if __name__ == "__main__":
    command = sys.argv[1:]
    try:
        operation, source = parse_args(command)
    except ValueError as error:
        raise SystemExit(str(error))
    try:
        if operation == "launch":
            if not online():
                import subprocess

                argv = [
                    os.path.join(ROOT, "island-qml", "scripts", "run-qml.sh"),
                    "--overlay",
                    "--ui",
                    "island",
                ]
                scoped = [
                    "systemd-run",
                    "--user",
                    "--scope",
                    "--collect",
                    "--quiet",
                    "--",
                ] + argv
                try:
                    subprocess.Popen(
                        scoped,
                        cwd=ROOT,
                        stdin=subprocess.DEVNULL,
                        stdout=subprocess.DEVNULL,
                        stderr=subprocess.DEVNULL,
                        start_new_session=True,
                    )
                except OSError:
                    subprocess.Popen(
                        argv,
                        cwd=ROOT,
                        stdin=subprocess.DEVNULL,
                        stdout=subprocess.DEVNULL,
                        stderr=subprocess.DEVNULL,
                        start_new_session=True,
                    )
            deadline = time.monotonic() + 8
            while time.monotonic() < deadline:
                try:
                    import json

                    if json.loads(request("status")).get("online"):
                        break
                except (OSError, ValueError):
                    pass
                time.sleep(0.1)
            operation = "pin"
        print(request(operation + source))
    except (OSError, ValueError):
        print('{"online": false}')
