"""Ink-style incremental PTY fixture; runs only inside the private test HOME.

Starts in the alternate screen, opts in to focus reports, brackets frames with
BSU/ESU, and redraws on focus-in or a real WINCH. Between these it changes only
one status digit. The opt-in `x` input repeats DECSET 1049 without clearing (as
xterm allows); the next clock cells alone must not replace the whole screen.
"""
import os
from pathlib import Path
import select
import signal
import time
import tty

TEXT = 'the quick brown fox jumps over the lazy dog | voice off | 3 sessions 0123456789 '
SYNC_BEGIN, SYNC_END = '\x1b[?2026h', '\x1b[?2026l'
ALT = '\x1b[?1049h'


def row_text(row, cols, rows):
    if row == rows - 1:
        return ('0 P13T_TICK ' + TEXT)[:cols]
    prefix = f'R{row:02d} '
    if row == 1:
        prefix = 'P13T_READY ' + prefix
    return (prefix + TEXT * 8)[:cols]


def fixture():
    tty.setraw(0)
    log = (Path.home() / 'p13t-pty.log').open('w', buffering=1)
    cols, rows = os.get_terminal_size()
    digit = 0
    resized = False

    def request_resize(*_):
        nonlocal resized
        resized = True

    def write(data):
        os.write(1, (SYNC_BEGIN + data + SYNC_END).encode())

    def draw(reason):
        nonlocal cols, rows
        cols, rows = os.get_terminal_size()
        log.write(f'{reason} {cols} {rows}\n')
        write('\x1b[H\x1b[2J' + ''.join(
            f'\x1b[{row + 1};1H{row_text(row, cols, rows)}' for row in range(rows)))

    signal.signal(signal.SIGWINCH, request_resize)
    write(ALT + '\x1b[?25l\x1b[?1004h')
    draw('initial')
    pending = b''
    deadline = time.monotonic() + .25
    tokens = (b'\x1b[I', b'\x1b[O', b'x', b'r')
    while True:
        readable, _, _ = select.select([0], [], [], max(0, deadline - time.monotonic()))
        if resized:
            resized = False
            draw('winch')
        if readable:
            data = os.read(0, 4096)
            if not data:
                return
            pending += data
            while pending:
                token = next((t for t in tokens if pending.startswith(t)), None)
                if token is not None:
                    pending = pending[len(token):]
                    if token == b'\x1b[I':
                        draw('focus-in')
                    elif token == b'\x1b[O':
                        log.write('focus-out\n')
                    elif token == b'x':
                        log.write('repeat-alt\n')
                        write(ALT)
                    else:
                        draw('reference')
                elif any(t.startswith(pending) for t in tokens):
                    break
                else:
                    pending = pending[1:]
        if time.monotonic() >= deadline:
            digit = (digit + 1) % 10
            write(f'\x1b[{rows};1H{digit}')
            deadline = time.monotonic() + .25


if __name__ == '__main__':
    fixture()
