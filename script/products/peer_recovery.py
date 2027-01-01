"""One isolated delivery, lost reply and recovery. Synthetic data only, no product database."""
import ipaddress
import json
from pathlib import Path
import re
import secrets
import socket
import sqlite3
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, HTTPServer

from verify import decode, frames

CONTRACTS = Path(__file__).resolve().parents[2] / 'contracts'


def check(ok):
    if not ok:
        raise ValueError("unexpected recovery evidence")


def call(packages, product, case, *, after=None):
    base = CONTRACTS / product / "v1"
    tag = json.loads((base / 'schema.json').read_bytes())['$defs']['Request']['properties']['schema']['const']
    row = next(r for r in json.loads((base / 'cases.json').read_bytes()) if r['name'] == case)
    if after is not None:
        check(product == 'loop' and case == 'accepted-with-wake')
        row['input']['snapshot'] = after
        row['input']['event']['id'] = 'e2'
        # The preceding reconcile already spent the last step. Acceptance clears op1.
        row['output'] = dict(state=dict(state='done', remainingSteps=0), request='none', reason='accepted')
    req, expected = frames(tag, row)
    cli = packages / product / '.build/release' / product
    result = subprocess.run([cli], input=json.dumps(req).encode()+b'\n', capture_output=True,
                            timeout=5, check=True)
    reply = decode(result.stdout)
    check(reply == expected)
    return reply['output']


def commit_then_exit(db, operation, receipt):
    # Kill the isolated writer after a durable commit, before acknowledging it.
    job = """import os, sqlite3, sys
c = sqlite3.connect(sys.argv[1])
c.execute('PRAGMA journal_mode=WAL')
c.execute('PRAGMA synchronous=FULL')
c.execute('CREATE TABLE receipt(operation TEXT PRIMARY KEY, value TEXT)')
c.execute("INSERT INTO receipt VALUES (?,?)", sys.argv[2:])
c.commit()
os._exit(73)
"""
    result = subprocess.run([sys.executable, '-I', '-c', job, str(db), operation, receipt], timeout=5)
    check(result.returncode == 73)


def publish(folder, revision, run, attempt):
    """The hosted runner exports only synthetic recovery evidence, never a database."""
    check(re.fullmatch('[a-f0-9]{40}', revision) and
          all(re.fullmatch('[1-9][0-9]{0,19}', n) for n in (run, attempt)))
    db = folder / 'test.sqlite'
    check(not db.exists())
    operation = 'op-' + revision
    previous = dict(state='reconciling', operationRef=operation, remainingSteps=0)
    commit_then_exit(db, operation, secrets.token_hex(16))
    with sqlite3.connect(db.as_uri() + '?mode=ro', uri=True) as conn:
        rows = conn.execute('SELECT operation,value FROM receipt').fetchall()
    check(len(rows) == 1 and rows[0][0] == operation)
    return dict(revision=revision, run=run+'.'+attempt, restored=previous,
                receipt=rows[0][1], count=len(rows))


def recover(packages, folder, stage):
    db = folder / 'test.sqlite'
    if stage == 'submit':
        check(not db.exists() and call(packages, 'harness', 'approved') ==
              dict(decision='allow', reason='approved', operationRef='op1'))
        commit_then_exit(db, 'op1', 'committed')
        return 'lost'
    if stage == 'query':
        check(call(packages, 'harness', 'uncertain') ==
              dict(decision='reconcile', reason='result_unknown', operationRef='op1'))
        pending = call(packages, 'loop', 'pending-before-wake')
        check(pending['request'] == 'reconcile' and pending['state']['operationRef'] == 'op1')
    with sqlite3.connect(db.as_uri() + '?mode=rw', uri=True) as conn:
        check(conn.execute('SELECT * FROM receipt').fetchall() == [('op1', 'committed')])
    if stage == 'query':
        call(packages, 'loop', 'accepted-with-wake', after=pending['state'])
        return 'confirmed'
    check(stage == 'retry')
    check(call(packages, 'harness', 'already') ==
          dict(decision='deny', reason='already_accepted', operationRef='op1'))
    return 'blocked'


PAGE = """<!doctype html><meta charset=utf-8><meta name=viewport content="width=device-width">
<title>Suisui</title><p id=msg>Suisui の通信復旧を検証しています。</p>
<script>
const msg = document.querySelector('#msg');
async function send(step) {
  const response = await fetch(location.pathname + step,{method:'POST', cache:'no-store'});
  if (!response.ok) throw Error();
  return await response.text();
}
async function run() {
  if (sessionStorage.pending !== 'op1') {
    sessionStorage.pending = 'op1';
    try { await send('submit'); } catch {
      location.reload();
      return;
    }
    throw Error();
  }
  if (await send('query') !== 'confirmed' || await send('retry') !== 'blocked') throw Error();
  sessionStorage.removeItem('pending');
  if (await send('finish') !== 'ok') throw Error();
  history.replaceState(null,'','/');
  msg.textContent = 'Suisui の復旧を確認しました。このタブを閉じてください。';
}
run().catch(() => msg.textContent='検証を停止しました。');
</script>""".encode()


def serve(address, packages, folder, publish, seconds=75):
    ip = ipaddress.IPv4Address(address)
    check(ip.is_loopback or any(ip in ipaddress.ip_network(block)
          for block in ('10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16')))
    path = '/' + secrets.token_urlsafe(24) + '/'
    steps = iter(['open', 'submit', 'open', 'query', 'retry', 'finish'])
    expected = next(steps)
    peer = None
    start = None

    class Handler(BaseHTTPRequestHandler):
        timeout = 3

        def log_message(self, *args):
            pass  # Never log the URL or a device address.

        def handle(self):
            # A per-read timeout alone lets a slow header outlive the trial.
            timer = threading.Timer(max(0, deadline - time.monotonic()), self.expire)
            timer.start()
            try:
                super().handle()
            finally:
                timer.cancel()
                timer.join()

        def expire(self):
            try:
                self.connection.shutdown(socket.SHUT_RDWR)
            except OSError:
                return  # The peer already closed the socket.

        def handle_step(self):
            nonlocal expected, peer, start
            client = ipaddress.ip_address(self.client_address[0])
            if time.monotonic() >= deadline:
                return
            if (not client.is_private or client.is_loopback != ip.is_loopback
                    or (not ip.is_loopback and self.client_address[0] == address)
                    or self.headers.get('Host') != host or self.path not in (path, path+expected)
                    or (peer is not None and self.client_address[0] != peer)
                    or self.headers.get('Content-Length', '0') != '0' or 'Transfer-Encoding' in self.headers):
                self.send_error(404)
                return
            if expected == 'open':
                if self.command != 'GET' or self.path != path:
                    self.send_error(409)
                    return
                peer = self.client_address[0]
                data = PAGE
            elif (self.command != 'POST' or self.path != path+expected
                  or self.headers.get('Origin') != 'http://'+host):
                self.send_error(409)
                return
            elif expected == 'finish':
                data = b'ok'
            else:
                if expected == 'submit':
                    start = time.monotonic()
                data = recover(packages, folder, expected).encode()
            drop = expected == 'submit'
            self.send_response(200)
            self.send_header("Cache-Control", "no-store")
            self.send_header("Referrer-Policy", "same-origin")
            self.send_header("Content-Security-Policy", "default-src 'none'; script-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'")
            self.send_header("Content-Type", "text/html; charset=utf-8" if data == PAGE else "text/plain")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            # A truncated body makes the handset lose the reply after commit.
            self.wfile.write(data[:1] if drop else data)
            expected = next(steps, None)

        do_GET = do_POST = handle_step

    class Server(HTTPServer):
        def handle_error(self, request, client_address):
            # The standard diagnostic includes the peer address.
            raise RuntimeError('recovery exchange interrupted') from None

    with Server((address, 0), Handler) as server:
        host = f'{address}:{server.server_port}'
        deadline = time.monotonic() + seconds
        publish('http://' + host + path)
        while expected is not None and time.monotonic() < deadline:
            server.timeout = max(0, deadline - time.monotonic())
            server.handle_request()
        if expected is not None or time.monotonic() >= deadline:
            raise TimeoutError('expired peer step: ' + (expected or 'finish'))
    return dict(peerAddressDiffers=peer != address, deliveries=1, receiptCount=1, replay='blocked',
                reloads=1, elapsedMs=round(1000 * (time.monotonic() - start)))


if __name__ == '__main__':
    # CLI intended for a disposable, private network only. The terminal URL expires at exit.
    with tempfile.TemporaryDirectory() as tmp:
        if sys.argv[1] == "--checkpoint":
            print("SUISUI_RECOVERY", json.dumps(publish(Path(tmp), *sys.argv[2:]), separators=(",", ":")))
        else:
            result = serve(sys.argv[1], Path(sys.argv[2]), Path(tmp), lambda url: print(url, flush=True))
            print(json.dumps(result))
