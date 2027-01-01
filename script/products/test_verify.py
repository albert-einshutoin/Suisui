import os
import tempfile
import time
import unittest

from bench import workload
from verify import MAX_BYTES, decode, exchange, responses


class ResponseTests(unittest.TestCase):
    def test_blocked_request_obeys_the_exchange_deadline(self):
        reader, writer = os.pipe()
        with os.fdopen(reader, 'rb') as source, os.fdopen(writer, 'wb') as sink:
            # Leave the pipe undrained. No reader will make room for the full request.
            with self.assertRaisesRegex(TimeoutError, 'request'):
                exchange(sink, source, b'x' * MAX_BYTES + b'\n', timeout=0.05)

    def test_workload_keeps_expected_failures_and_refuses_empty_sets(self):
        cases = [{'name': 'ok', 'input': {}, 'output': {'result': 1}},
                 {'name': 'bad', 'input': {}, 'error': 'invalid'}]
        rows = workload('test/call/v1', cases)
        self.assertEqual([decode(raw)['requestId'] for raw, _ in rows], ['ok', 'bad'])
        self.assertEqual(rows[1][1]['error'], {'code': 'invalid', 'reason': 'invalid'})
        for invalid in ([], cases * 2, [dict(cases[0], error='invalid')]):
            with self.assertRaises(ValueError):
                workload('test/call/v1', invalid)

    def test_first_byte_does_not_end_deadline(self):
        reader, writer = os.pipe()
        with os.fdopen(reader, 'rb') as stream, os.fdopen(writer, 'wb', buffering=0) as source:
            source.write(b'{')
            with self.assertRaises(TimeoutError):
                next(responses(stream, time.monotonic() + 0.05, single=True))
            source.write(b'{}\n')
            self.assertEqual(decode(next(responses(stream, time.monotonic() + 5, single=True))), {})

    def test_rejects_ambiguous_and_oversized_responses(self):
        for reply in (b'{"output":{"pass":false,"pass":true}}', b' ' * MAX_BYTES + b'{}'):
            with self.assertRaises(ValueError):
                decode(reply)

    def test_batch_limits_each_line_before_reading_the_rest(self):
        with tempfile.TemporaryFile() as output:
            output.write(b'{}\n[]\n' + b'x' * (2 * MAX_BYTES))
            output.seek(0)
            lines = responses(output, time.monotonic() + 5)
            self.assertEqual([next(lines), next(lines)], [b'{}', b'[]'])
            with self.assertRaisesRegex(ValueError, 'oversized'):
                next(lines)
            self.assertEqual(output.tell(), 6 + MAX_BYTES + 1)
