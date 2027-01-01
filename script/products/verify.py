"""Black-box conformance test. Requires Python and jsonschema 4 with draft 2020-12."""
import json
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile
import time

MAX_BYTES = 1 << 20


def decode(line):
    def unique(pairs):
        obj = dict(pairs)
        if len(obj) != len(pairs):
            raise ValueError('duplicate response key')
        return obj

    if len(line) > MAX_BYTES:
        raise ValueError('oversized response')
    return json.loads(line.decode('utf-8'), object_pairs_hook=unique)


def responses(stdout, deadline, *, single=False):
    # A readable pipe may contain just the first byte. Keep one deadline for the whole line.
    line = bytearray()
    while True:
        left = deadline - time.monotonic()
        if left <= 0 or not select.select([stdout], [], [], left)[0]:
            raise TimeoutError('incomplete CLI response')
        part = os.read(stdout.fileno(), min(65536, MAX_BYTES + 1 - len(line)))
        if not part:
            if line or single:
                raise EOFError('truncated CLI response')
            return
        line.extend(part)
        if b'\n' not in part:
            if len(line) > MAX_BYTES:
                raise ValueError('oversized response')
            continue
        *complete, line = line.split(b'\n')
        if single and (len(complete) != 1 or line):
            raise ValueError('unexpected extra response')
        yield from complete


def exchange(stdin, stdout, request, timeout=5):
    # A stopped CLI can fill the request pipe before we start reading.
    deadline = time.monotonic() + timeout
    fd = stdin.fileno()
    os.set_blocking(fd, False)
    rest = memoryview(request)
    while rest:
        left = deadline - time.monotonic()
        if left <= 0 or not select.select([], [fd], [], left)[1]:
            raise TimeoutError('incomplete CLI request')
        try:
            rest = rest[os.write(fd, rest):]
        except BlockingIOError:
            continue
    return next(responses(stdout, deadline, single=True))


def encode(value):
    return json.dumps(value, ensure_ascii=False, separators=(',', ':')).encode()


def frames(tag, case):
    if ('error' in case) == ('output' in case):
        raise ValueError('expected exactly one output or error')
    ids = dict(schema=tag, requestId=case['name'], scopeRef='scope', workId='work')
    response = dict(ids, expectedRevision='v1')
    if 'error' in case:
        response['error'] = dict(code=case['error'], reason=case['error'])
    else:
        response['output'] = case['output']
    return dict(ids, revision='v1', input=case['input']), response


def verify(executable, base=Path(__file__).resolve().parent):
    from jsonschema import Draft202012Validator
    schema = json.loads((base / 'schema.json').read_text())
    Draft202012Validator.check_schema(schema)
    validator = Draft202012Validator(schema, format_checker=Draft202012Validator.FORMAT_CHECKER)
    tag = schema['$defs']['Request']['properties']['schema']['const']
    cases = json.loads((base / 'cases.json').read_text())
    probes = []
    if not cases or len({c['name'] for c in cases}) != len(cases):
        raise ValueError('missing or duplicate cases')
    for case in cases:
        request, response = frames(tag, case)
        validator.validate(request)
        validator.validate(response)
        probes.append((case['name'], encode(request), response))

    valid = probes[0][1]
    first = json.loads(valid)

    def failure(code):
        return dict(schema=tag, requestId=first['requestId'], scopeRef='scope', workId='work',
                    expectedRevision='v1', error=dict(code=code, reason=code))

    invalid, limit = {'transportError': 'invalid'}, {'transportError': 'limit'}
    probes.extend([
        ('unknown', encode(dict(first, extra=True)), failure('invalid')),
        ('nested null', encode(dict(first, input=dict(first['input'], extra=None))), failure('invalid')),
        ('duplicate', b'{"revision":"v1",' + valid[1:], failure('invalid')),
        ('schema', encode(dict(first, schema='other/v2')), failure('unsupported')),
        ('invalid scope', encode(dict(first, scopeRef=' ')), invalid),
        ('comma', valid[:-1] + b',}', invalid),
        ('utf8', b'\xff', invalid),
        ('depth', b'[' * 17 + b']' * 17, limit),
        ('bytes', b'a' * 1048577, limit),
        ('recovery', valid, probes[0][2]),
    ])
    # A live caller cannot close stdin to flush a response after every request.
    with subprocess.Popen([executable], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as child:
        try:
            if decode(exchange(child.stdin, child.stdout, valid + b'\n')) != probes[0][2]:
                raise ValueError(f'{tag}: no correct response while stdin is open')
            child.stdin.close()
            if child.wait(timeout=5):
                raise ValueError(f'{tag}: streaming CLI failed')
        finally:
            if child.poll() is None:
                child.kill()
    # Stage synthetic requests only. A blocked writer cannot prevent us from
    # enforcing the response limit, and the final request still ends at EOF.
    with tempfile.TemporaryFile() as requests:
        requests.write(b'\n'.join(raw for _, raw, _ in probes))
        requests.seek(0)
        with subprocess.Popen([executable], stdin=requests, stdout=subprocess.PIPE) as child:
            try:
                deadline = time.monotonic() + 30
                lines = responses(child.stdout, deadline)
                for (name, _, expected), line in zip(probes, lines, strict=True):
                    reply = decode(line)
                    validator.validate(reply)
                    if reply != expected:
                        raise ValueError(f'{tag} {name}: unexpected response')
                if child.wait(timeout=max(0, deadline - time.monotonic())):
                    raise ValueError(f'{tag}: batch CLI failed')
            finally:
                if child.poll() is None:
                    child.kill()
    print(f'{tag} passed {len(cases)} cases + {len(probes)-len(cases)+1} transport checks')


if __name__ == '__main__':
    verify(sys.argv[1])
