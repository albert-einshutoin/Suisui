import json
from pathlib import Path
import socket
import time
import unittest
from unittest.mock import patch
from urllib.parse import urlsplit

from peer_recovery import call, serve


class PeerRecoveryTests(unittest.TestCase):
    def test_accepted_cannot_keep_pending_operation_or_restore_spent_step(self):
        pending = dict(state="reconciling", remainingSteps=0, operationRef="op1")
        reply = dict(schema="loop/step/v1", requestId="accepted-with-wake", scopeRef="scope",
                     workId="work", expectedRevision="v1")
        with patch("peer_recovery.subprocess.run") as runner:
            for change in (dict(operationRef="op1"), dict(remainingSteps=1)):
                state = dict(state="done", remainingSteps=0)
                state.update(change)
                reply["output"] = dict(state=state, request="none", reason="accepted")
                runner.return_value.stdout = json.dumps(reply).encode()
                with self.subTest(change=change), self.assertRaises(ValueError):
                    call(Path("."), "loop", "accepted-with-wake", after=pending)

    def test_incomplete_header_cannot_hold_listener_open(self):
        def connect(url):
            target = urlsplit(url)
            client = socket.create_connection((target.hostname, target.port), timeout=1)
            self.addCleanup(client.close)
            client.sendall(b"GET / HTTP/1.1\r\nHost: ")

        start = time.monotonic()
        with self.assertRaises(TimeoutError):
            serve("127.0.0.1", Path("."), Path("."), connect, seconds=0.2)
        self.assertLess(time.monotonic() - start, 2)

    def test_never_bind_public_or_all_interfaces(self):
        for address in ("0.0.0.0", "203.0.113.1"):
            with self.subTest(address=address), self.assertRaises(ValueError):
                serve(address, Path("."), Path("."), self.fail)
