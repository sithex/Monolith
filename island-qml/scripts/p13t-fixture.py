"""Full-screen TUI stand-in for the P13-T reopen check (no real Hermes).

Draws every row once (and again on SIGWINCH), then only rewrites a small clock cell on the
bottom row a few times per second, the way the Hermes status bar ticks. A renderer that loses
its painted surface while hidden and repaints only damaged cells shows a near-blank screen.
"""
import os
import select
import signal
import sys
import time
import tty

tty.setraw(0)
TEXT = 'the quick brown fox jumps over the lazy dog | voice off | 3 sessions 0123456789 '
size = None
ticks = 0


def draw(*_):
    global size
    size = os.get_terminal_size()
    cols, rows = size.columns, size.lines
    out = ['\x1b[?25l\x1b[H\x1b[2J']
    for row in range(rows - 1):
        line = ('R%02d ' % row + TEXT * 8)[:cols]
        if row == 1:
            line = ('P13T_READY ' + line)[:cols]
        out.append('\x1b[%d;1H%s' % (row + 1, line))
    out.append('\x1b[%d;1H%s' % (rows, ('status ' + TEXT)[:cols]))
    os.write(1, ''.join(out).encode())
    tick()


def tick():
    # Only the clock cells change: incremental damage, like the TUI status timer.
    os.write(1, ('\x1b[%d;1H\x1b[7m%5ds\x1b[0m' % (size.lines, ticks)).encode())


signal.signal(signal.SIGWINCH, draw)
draw()
while True:
    readable, _, _ = select.select([0], [], [], 0.25)
    if readable:
        try:
            if not os.read(0, 4096):
                sys.exit(0)
        except InterruptedError:
            pass
    ticks += 1
    tick()
