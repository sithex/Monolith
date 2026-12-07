#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check P5's owned PTY processes, and reap failures without signalling a recycled PID."""
import os
from pathlib import Path
import re
import signal
import sys


run = Path(sys.argv[1])
cleanup = sys.argv[2:] == ["cleanup"]
marker = os.fsencode(f"P5_LINK_LOG={run / 'links.log'}")
log = run / "app.log"
text = log.read_text(errors="replace") if log.exists() else ""
leaders = {int(pid) for pid in re.findall(r"^qml: P5_PID (\d+)$", text, re.M)}
children = {(kind, int(parent), int(pid)) for kind, parent, pid in
            re.findall(r"P5_CHILD (group|session) (\d+) (\d+)", text)}

if not cleanup:
    assert len(leaders) == 2 and len(children) == 4, (leaders, children)
    assert {(kind, parent) for kind, parent, _ in children} == {
        (kind, pid) for kind in ("group", "session") for pid in leaders
    }

# On a failure, also find fixture children that did not have time to print a marker.
pids = {pid for _, _, pid in children} | leaders
if cleanup:
    pids.update(int(p.name) for p in Path("/proc").iterdir() if p.name.isdigit())
for pid in sorted(pids):
    try:
        fd = os.pidfd_open(pid)
    except ProcessLookupError:
        continue
    try:
        stat = Path(f"/proc/{pid}/stat").read_text().rsplit(") ", 1)[1].split()
        if stat[0] == "Z":
            if not cleanup and pid in leaders:
                raise AssertionError(f"PTY leader {pid} was not reaped")
            continue
        if not cleanup:
            raise AssertionError(f"PTY process {pid} still running: state={stat[0]}")
        env = Path(f"/proc/{pid}/environ").read_bytes().split(b"\0")
        if marker in env:
            signal.pidfd_send_signal(fd, signal.SIGKILL)
    except (ProcessLookupError, FileNotFoundError, PermissionError):
        pass
    finally:
        os.close(fd)
