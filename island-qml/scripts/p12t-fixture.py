"""Inline-TUI stand-in for the P12-T reopen check (no real Hermes).

Like an Ink screen it redraws on SIGWINCH by moving up the number of physical rows it
believes it drew at the width it had then. Replaying that output at another width corrupts it.
"""
import math
import os
import signal
import tty

tty.setraw(0)
old_rows = 0
LINES = ['Monolith fixture inline terminal', 'MCP Servers ' + '=' * 73,
         'filesystem ' + 'f' * 160, 'memory', 'REDBLOCK \x1b[41m        \x1b[0m', 'P12T_INPUT_READY']


def render(*_):
    global old_rows
    cols = os.get_terminal_size().columns
    if old_rows:
        os.write(1, f'\r\x1b[{old_rows}A\x1b[J'.encode())
    os.write(1, '\r\n'.join(LINES).encode())
    old_rows = sum(max(1, math.ceil(len(l) / cols)) for l in LINES) - 1


signal.signal(signal.SIGWINCH, render)
render()
while True:
    signal.pause()
