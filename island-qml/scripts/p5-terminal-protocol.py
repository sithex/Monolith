#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Terminal protocol peer running inside the real fixture PTY, with no display access."""
import base64
import os
import re
import select
import signal
import sys
import termios
import time
import tty

ESC = b"\x1b"
CSI = ESC + b"["
ST = ESC + b"\\"


def write(data):
    os.write(1, data)


def osc(data, end=ST):
    write(ESC + b"]" + data + end)


def mark(text):
    write(b"\r\n" + text.encode() + b"\r\n")


def read_until(pattern):
    result = b""
    deadline = time.monotonic() + 8
    while select.select([0], [], [], max(0, deadline - time.monotonic()))[0]:
        result += os.read(0, 4096)
        if re.fullmatch(pattern, result):
            return result
        if len(result) > 8192 or time.monotonic() >= deadline:
            break
    raise AssertionError(f"PTY expected {pattern!r}, got {result!r}")


def colors():
    def query(code):
        osc(code + b";?", b"\a" if code == b"10" else ST)
        return read_until(rb"\x1b\]" + code + rb";rgb:(?:[0-9a-f]{4}/){2}[0-9a-f]{4}\x1b\\")

    original = query(b"10"), query(b"11")
    assert original[0][5:] != original[1][5:], original
    osc(b"10;#ff0000")
    osc(b"11;#00ff00", b"\a")
    assert (query(b"10"), query(b"11")) == original, "OSC set changed Theme colours"
    osc(b"110")
    osc(b"111", b"\a")
    assert (query(b"10"), query(b"11")) == original, "OSC reset changed Theme colours"
    mark("P5_COLORS_OK " + " ".join(value[9:-2].decode() for value in original))


def widths():
    for text, width in [("A💾B", 4), ("🧪界", 4), ("e\u0301💾", 3), ("🇺🇸", 2)]:
        write(CSI + b"2;1H" + text.encode() + CSI + b"6n")
        read_until(rb"\x1b\[2;" + str(width + 1).encode() + b"R")
    mark("P5_WIDTHS_OK")


def links():
    write(CSI + b"2J" + CSI + b"H")
    osc(b"8;;https://example.invalid/labelled")
    write(b"LABEL\r\n")
    osc(b"8;;")
    write(b"https://example.invalid/plain\r\n")
    osc(b"8;;file:///not-a-web-link")
    write(b"REJECT\r\n")
    osc(b"8;;")
    write(b"COPYME\r\n")
    mark("P5_LINKS_READY")
    # Readline isn't in charge of this terminal. Ctrl+C without an app selection
    # must send nothing; Ctrl+Shift+C must send exactly one ETX.
    read_until(b"\x03")
    write(CSI + b"?1002h" + CSI + b"?1006h")
    mark("P5_TUI_READY")
    read_until(rb"\x1b\[<0;[0-9]+;1M\x1b\[<0;[0-9]+;1m")
    write(CSI + b"?1002l" + CSI + b"?1006l")
    mark("P5_MOUSE_REPORT_OK")


def clipboard():
    payload = "P5 OSC 52 💾".encode()
    osc(b"52;c;" + base64.b64encode(payload))
    osc(b"52;c;?")
    write(CSI + b"?2004h")
    mark("P5_PASTE_READY")
    read_until(re.escape(CSI + b"200~" + payload + CSI + b"201~"))
    write(CSI + b"?2004l")
    mark("P5_CLIPBOARD_OK")


def resize():
    got_winch = False

    def winch(*_):
        nonlocal got_winch
        got_winch = True

    signal.signal(signal.SIGWINCH, winch)
    before = termios.tcgetwinsize(0)
    mark(f"P5_RESIZE_BEGIN {before[0]} {before[1]}")
    read_until(b"w")  # Gate sends this only after the new grid has been reported by QML.
    after = termios.tcgetwinsize(0)
    assert got_winch and after != before, (got_winch, before, after)
    mark(f"P5_RESIZE_OK {after[0]} {after[1]}")


def history():
    # Keep the old marker with a hyperlink so the gate can prove it clicked a
    # retained cell (not just that the scrollbar moved).
    write(CSI + b"2J" + CSI + b"3J" + CSI + b"H")
    osc(b"8;;https://example.invalid/history")
    write(b"OLDHISTORY")
    osc(b"8;;")
    write(b"\r\n" + b"".join(f"{i}\r\n".encode() for i in range(200)))
    mark("P5_HISTORY_READY")
    read_until(b"h")
    mark("P5_PROTOCOL_OK")


if __name__ == "__main__":
    saved = termios.tcgetattr(0)
    try:
        tty.setraw(0)
        for check in (colors, widths, links, clipboard, resize, history):
            check()
    finally:
        termios.tcsetattr(0, termios.TCSANOW, saved)
