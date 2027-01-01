"""Read frozen daily observations and optional cumulative statements. Never modify the trial."""
import argparse
from datetime import datetime, timedelta, timezone
import hashlib
import json
from pathlib import Path
import subprocess

from field import JST, followup, require, utc
from settlement import attach
from verify import decode, MAX_BYTES


def read(path):
    with path.open("rb") as source:
        raw = source.read(MAX_BYTES + 1)
    return raw, decode(raw)


def read_series(root, pin, through):
    require(type(through) is int and 0 <= through <= 30)
    now = datetime.now(timezone.utc)
    for n in range(through + 1):
        path = root / f"day-{n:02}.json"
        try:
            raw, day = read(path)
        except FileNotFoundError:
            if n == 0 or path.is_symlink():
                raise
            continue
        end = utc(day["observed"])
        if n == 0:
            require(hashlib.sha256(raw).hexdigest() == pin)
            baseline = day
            start = utc(day["start"])
            require(start.astimezone(JST).date() + timedelta(days=through) <= now.astimezone(JST).date())
            require(start == end and set(day["plan"]) == {"issues", "pulls"})
        require(day["plan"] == baseline["plan"] and day["start"] == baseline["start"])
        require(end.astimezone(JST).date() == start.astimezone(JST).date() + timedelta(days=n))
        require(start + timedelta(days=n) <= end <= now)
        for group, done in (("issues", "completed"), ("pulls", "merged")):
            keys = day["plan"][group]
            report = day["report"][group]
            states = report["records"]
            require(0 < len(keys) == len(set(keys)) <= 4096 and states.keys() <= set(keys))
            allowed = {"open", done} | ({"closed"} if group == "pulls" else {"not_planned", "duplicate"})
            counts = dict(denominator=len(keys), unknown=len(keys)-len(states), local=0,
                          reopened=0, open=0, other=0, **{done: 0})
            for row in states.values():
                state = row["state"]
                require(state in allowed and type(row["local"]) is bool and type(row["reopened"]) is bool)
                require(not row["local"] or state == done)
                counts[state if state in (done, "open") else "other"] += 1
                counts["local"] += row["local"]
                counts["reopened"] += row["reopened"]
            require(all(type(report[k]) is int and report[k] == v for k, v in counts.items()))
        yield n, raw, day


def costs(raw, group, statement, seen):
    require(statement["group"] == group)
    req = attach(raw, statement)
    # Each supplied ledger is cumulative. No earlier final bill may silently disappear,
    # even across missing days. Explicit correction readings may not move backwards.
    current = {b["ref"]: b for b in statement["invoices"]}
    prior, times = seen.get(group, ({}, {}))
    require(all(current.get(ref) == bill for ref, bill in prior.items()))
    for other, (bills, _) in seen.items():
        if other != group:
            require(current.keys().isdisjoint(bills))
    correction = statement["correctionMs"]
    require(all(value >= times.get(key, 0) for key, value in correction.items()))
    seen[group] = current, {**times, **correction}
    return req


def report(root, pin, through, cli, statements=None):
    rows, bills, currencies = [], {}, {}
    if statements is not None:
        require(statements.is_dir())
    for n, raw, day in read_series(root, pin, through):
        row = dict(day=n, observed=day["observed"], sha256=hashlib.sha256(raw).hexdigest())
        for group, done in (("issues", "completed"), ("pulls", "merged")):
            source = day["report"][group]
            path = statements / f"{group}-{n:02}.json" if statements else None
            req = followup(day, group)
            if path and path.exists():
                req = costs(raw, group, read(path)[1], bills)
                require(currencies.setdefault(group, req["currency"]) == req["currency"])
            payload = json.dumps(req, separators=(",", ":")).encode()
            require(len(payload) < MAX_BYTES)
            score = decode(subprocess.check_output([cli, "followup"], input=payload+b"\n", timeout=10))
            require(score["schema"] == req["schema"] and score["cohortRef"] == req["cohortRef"]
                    and score["windowRef"] == req["windowRef"]
                    and [s["workRef"] for s in score["slots"]] == req["workRefs"])
            require(score["completion"] == dict(denominator=source["denominator"], lower=source[done],
                                                upper=source[done]+source["unknown"]))
            # Each statement is cumulative for one cut. Never add totals across days.
            item = {k: v for k, v in source.items() if k != "records"}
            item["completion"] = score["completion"]
            for kind in ("billed", "correction"):
                value = score[kind]
                item[kind] = value if value["reported"] else None
            row[group] = item
        rows.append(row)
    return dict(windows=rows, missingDays=sorted(set(range(through+1)) - {r["day"] for r in rows}))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("pin")
    parser.add_argument("through", type=int)
    parser.add_argument("cli", type=Path)
    parser.add_argument("--statements", type=Path)
    args = parser.parse_args()
    print(json.dumps(report(**vars(args)), indent=2))
