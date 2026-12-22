"""The installed anchor helper (island-qml/scripts/anchor-client-qml.py), run the way Plasma runs it.

Everything lives in a private HOME: no live island, socket or XDG folder is touched.
"""
import json
import os
from pathlib import Path
import runpy
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest

CLIENT = Path(__file__).resolve().parents[2] / 'island-qml/scripts/anchor-client-qml.py'
OLD_CLIENT = CLIENT.parents[2] / 'island/anchor-client.py'
helper = runpy.run_path(str(CLIENT))


class PanelSocket:
    """Answers one command per connection, like the island's panel socket."""

    def __init__(self, path):
        self.commands = []
        self.server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.server.bind(str(path))
        self.server.listen()
        self.thread = threading.Thread(target=self.serve, daemon=True)
        self.thread.start()

    def serve(self):
        while True:
            try:
                client, _ = self.server.accept()
            except OSError:
                return
            with client:
                command = client.recv(256).decode().strip()
                self.commands.append(command)
                client.sendall(json.dumps({'online': True, 'did': command}).encode() + b'\n')

    def close(self):
        self.server.shutdown(socket.SHUT_RDWR)
        self.server.close()
        self.thread.join(2)


class InstalledHelperTests(unittest.TestCase):
    def setUp(self):
        # A short path: a socket address holds 108 bytes.
        self.home = Path(tempfile.mkdtemp(prefix='anchor-', dir='/tmp'))
        self.addCleanup(shutil.rmtree, self.home)
        self.repo = self.home / 'repo'
        self.runtime = self.repo / '.island-data-overlay'
        self.runtime.mkdir(parents=True)
        self.state = self.home / '.local/state/monolith'
        self.state.mkdir(parents=True)
        (self.repo / 'island-qml/scripts').mkdir(parents=True)
        (self.repo / 'island-qml/Cargo.toml').write_text('')
        # Installed as a link from the state folder into the checkout.
        copy = self.repo / 'island-qml/scripts/anchor-client-qml.py'
        shutil.copy(CLIENT, copy)
        self.link = self.state / 'anchor-client.py'
        self.link.symlink_to(copy)

    def run_helper(self, *args, **env):
        base = {'HOME': str(self.home), 'PATH': str(self.home / 'no-programs')}
        return subprocess.run([sys.executable, str(self.link), *args], env=base | env,
                              text=True, capture_output=True, timeout=20)

    def panel(self, folder=None):
        server = PanelSocket((folder or self.runtime) / 'panel.sock')
        self.addCleanup(server.close)
        return server

    def test_finds_the_checkout_through_its_link_and_forwards_commands(self):
        panel = self.panel()
        for args, sent in [(['status'], 'status'), (['pin'], 'pin'), (['pin', '42'], 'pin 42'), (['moved'], 'moved')]:
            reply = self.run_helper(*args)
            self.assertEqual(json.loads(reply.stdout), {'online': True, 'did': sent}, reply.stderr)
        self.assertEqual(panel.commands, ['status', 'pin', 'pin 42', 'moved'])

    def test_reports_offline_when_nothing_listens(self):
        reply = self.run_helper('status')
        self.assertEqual((reply.returncode, json.loads(reply.stdout)), (0, {'online': False}))

    def test_environment_can_name_the_checkout_and_the_runtime_folder(self):
        other = self.home / 'elsewhere'
        other.mkdir()
        panel = self.panel(other)
        self.run_helper('status', MONOLITH_RUNTIME_DIR=str(other))
        moved = self.home / 'moved'
        (moved / '.island-data-overlay').mkdir(parents=True)
        second = self.panel(moved / '.island-data-overlay')
        self.run_helper('pin', MONOLITH_REPO_ROOT=str(moved))
        self.assertEqual((panel.commands, second.commands), (['status'], ['pin']))

    def test_refuses_bad_arguments(self):
        for args in [[], ['quit'], ['status', '42'], ['pin', '0'], ['pin', '4294967296'], ['pin', '２'], ['pin', '2;quit']]:
            with self.subTest(args=args):
                reply = self.run_helper(*args)
                self.assertNotEqual(reply.returncode, 0)
                self.assertEqual(reply.stdout, '')

    def test_launch_starts_the_island_once_and_then_pins(self):
        started = self.home / 'started'
        run = self.repo / 'island-qml/scripts/run-qml.sh'
        run.write_text(f'#!/bin/sh\necho "$@" >> {started}\n')
        run.chmod(0o755)
        panel = self.panel()
        reply = self.run_helper('launch', '7')
        self.assertEqual(json.loads(reply.stdout)['did'], 'pin 7', reply.stderr)
        deadline = time.monotonic() + 5
        while not (started.exists() and started.read_text()) and time.monotonic() < deadline:
            time.sleep(0.02)
        self.assertEqual(started.read_text(), '--overlay --ui island\n')
        # A fresh status file from a live process: already running, so only pin.
        (self.state / 'status.json').write_text(json.dumps({'pid': os.getpid(), 'updated': time.time()}))
        self.run_helper('launch', '8')
        self.assertEqual(panel.commands, ['status', 'pin 7', 'status', 'pin 8'])
        time.sleep(0.2)
        self.assertEqual(started.read_text(), '--overlay --ui island\n')

    def test_agrees_with_the_other_helper_about_the_state_folder(self):
        other = runpy.run_path(str(OLD_CLIENT))['resolve_data_dirs']
        for value in ['', 'relative', str(self.home / 'state')]:
            env = {'HOME': str(self.home), 'XDG_STATE_HOME': value}
            self.assertEqual(helper['resolve_data_dirs'](env), other(env, str(self.repo))[1])


if __name__ == '__main__':
    unittest.main()
