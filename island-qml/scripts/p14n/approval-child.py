#!/usr/bin/env python3
"""Tiny terminal_program for the private approval probe (never executes a prompt)."""
import json
import os
from pathlib import Path
import selectors
import socket
import sys
import time
import tty
from urllib.parse import urlparse

from websockets.sync.client import connect

scratch = Path(sys.argv[1]).resolve(strict=True)
assert scratch.name.startswith('p14n-probe-') and Path.home() == scratch / 'home'
assert os.environ['HERMES_ISLAND_TEST'] == '1'
endpoint = os.environ['HERMES_TUI_SIDECAR_URL']
url = urlparse(endpoint)
assert url.scheme == 'ws' and url.hostname == '127.0.0.1' and url.path == '/sidecar' and url.port


def event(ws, topic, payload):
    ws.send(json.dumps({'jsonrpc': '2.0', 'method': 'event', 'params': {
        'type': topic, 'session_id': 'p14n-fixture', 'payload': payload}}))


def report(pipe, **data):
    pipe.write(json.dumps(dict(at=time.time_ns() // 1_000_000, **data)).encode() + b'\n')


with socket.socket(socket.AF_UNIX) as control:
    control.connect(str(scratch / 'p14n-a'))
    with control.makefile('rwb', buffering=0) as pipe, connect(endpoint, proxy=None, open_timeout=4) as ws:
        tty.setraw(0)
        report(pipe, event='ready')
        current = None
        with selectors.DefaultSelector() as sel:
            sel.register(0, selectors.EVENT_READ, 'pty')
            sel.register(control, selectors.EVENT_READ, 'driver')
            while True:
                for key, _ in sel.select():
                    if key.data == 'pty':
                        raw = os.read(0, 128)
                        if not raw:
                            sys.exit(0)
                        report(pipe, event='key', value=raw.hex(), prompt=current)
                    else:
                        row = pipe.readline()
                        if not row:
                            sys.exit(0)
                        prompt = json.loads(row)
                        if current:
                            # A new prompt has a new waiting-title edge; only the old bound
                            # prompt is cleared by the idle title.
                            os.write(1, '\x1b]0;✓ p14n fixture\x07'.encode())
                        current = prompt
                        event(ws, 'approval.request', {'prompt_id': current, 'execution_generation': 1,
                            'command': f'echo scratch {current}', 'description': 'Private approval fixture',
                            'choices': ['once', 'deny']})
                        os.write(1, '\x1b]0;⚠ p14n fixture\x07'.encode())
                        report(pipe, event='request', prompt=current)
