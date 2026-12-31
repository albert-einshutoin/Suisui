"""Time a JSON Lines executable on the first case or an entire v1 corpus on macOS."""
import argparse
import json
from pathlib import Path
import resource
import subprocess
import time

from verify import decode, encode, exchange, frames


def workload(tag, cases):
    if not 1 <= len(cases) <= 10000 or len({c['name'] for c in cases}) != len(cases):
        raise ValueError('expected 1–10000 distinct cases')
    return [(encode(request) + b'\n', reply) for request, reply in (frames(tag, c) for c in cases)]


def bench(cli, base, all_cases):
    schema = json.loads((base / 'schema.json').read_text())
    cases = json.loads((base / 'cases.json').read_text())
    tag = schema['$defs']['Request']['properties']['schema']['const']
    rows = workload(tag, cases if all_cases else cases[:1])
    times = []
    with subprocess.Popen([cli], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as child:
        try:
            for index in range(10001):
                request, expected = rows[index % len(rows)]
                start = time.perf_counter_ns()
                reply = exchange(child.stdin, child.stdout, request)
                times.append(time.perf_counter_ns() - start)
                if decode(reply) != expected:
                    raise ValueError(f'{tag}: unexpected response')
            child.stdin.close()
            if child.wait(timeout=5):
                raise ValueError(f'{tag}: CLI exit failure')
        finally:
            if child.poll() is None:
                child.kill()
    first = times.pop(0)
    times.sort()
    rss = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss
    label = 'cli-all' if all_cases else 'cli'
    print(f'{label}-{tag.split("/")[0]}', first, times[4999], times[9499], times[9899],
          10**13 // sum(times), rss, sep=',')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('cli')
    parser.add_argument('base', type=Path, nargs='?', default=Path(__file__).resolve().parent)
    parser.add_argument('--all-cases', action='store_true', help='Cycle through all examples, including errors')
    args = parser.parse_args()
    bench(args.cli, args.base, args.all_cases)
