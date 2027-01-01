"""Join a trusted, finalized allocation statement to one frozen field observation."""
import argparse
import hashlib
import json
from pathlib import Path
import re

from field import followup, utc
from verify import MAX_BYTES, decode


def check(ok):
    if not ok:
        raise ValueError("invalid settlement or observation binding")


def amount(value):
    check(type(value) is int and 0 <= value <= 10**12)
    return value


def attach(raw, statement):
    check(isinstance(statement, dict) and set(statement) ==
          {"observation", "group", "currency", "invoices", "coverage", "correctionMs"})
    check(hashlib.sha256(raw).hexdigest() == statement["observation"])
    day = decode(raw)
    group = statement["group"]
    check(group in ("issues", "pulls") and group in day["plan"] and group in day["report"])
    check(utc(day["start"]) <= utc(day["observed"]))
    states = ("open", "completed", "not_planned", "duplicate") if group == "issues" else ("open", "merged", "closed")
    for row in day["report"][group]["records"].values():
        check(row["state"] in states and type(row["reopened"]) is bool)
    req = followup(day, group)
    currency = statement["currency"]
    check(isinstance(currency, str) and re.fullmatch("[A-Z]{3}", currency))
    req["currency"] = currency
    eligible = set(req["workRefs"])
    check(0 < len(eligible) == len(req["workRefs"]) <= 4096)
    check(all(re.fullmatch("[a-f0-9]{24}", key) for key in eligible))
    check(set(day["report"][group]["records"]) <= eligible)
    totals, seen = {}, set()
    invoices = statement["invoices"]
    check(isinstance(invoices, list))
    for bill in invoices:
        check(isinstance(bill, dict) and set(bill) == {"ref", "status", "netMicros", "allocations"})
        ref = bill["ref"]
        check(isinstance(ref, str) and re.fullmatch("[a-f0-9]{24}", ref) and ref not in seen)
        seen.add(ref)
        rows = bill["allocations"]
        check(bill["status"] == "final" and isinstance(rows, dict) and rows and rows.keys() <= eligible)
        check(sum(amount(v) for v in rows.values()) == amount(bill["netMicros"]))
        for key, value in rows.items():
            totals[key] = amount(totals.get(key, 0) + value)

    # Final bills can still receive later discounts. A partial sum is a lower
    # bound only with independent evidence that no adjustment can reduce it.
    coverage = statement["coverage"]
    check(isinstance(coverage, dict) and coverage.keys() <= totals.keys())
    check(all(state in ("final", "nondecreasing") for state in coverage.values()))
    correction = statement["correctionMs"]
    check(isinstance(correction, dict) and correction.keys() <= eligible)
    version = hashlib.sha256(json.dumps(statement, sort_keys=True).encode()).hexdigest()[:24]
    if invoices or correction:
        req["windowRef"] += "-" + version
        for outcome in req["outcomes"]:
            outcome["binding"]["windowRef"] = req["windowRef"]
            outcome["ref"] += "-" + version

    # Missing is not zero. Keep costs of failed and unfinished work in the numerator.
    for kind, unit, measures in (("billed", currency + "Micros", totals),
                                 ("correction", "ms", correction)):
        for key in req["workRefs"]:
            if key not in measures or (kind == "billed" and key not in coverage):
                continue
            value = amount(measures[key])
            binding = dict(workRef=key, cohortRef=req["cohortRef"], windowRef=req["windowRef"])
            row = dict(ref=f"{kind}-{key}-{version}", binding=binding, kind=kind, unit=unit, lower=value)
            if kind == "correction" or coverage[key] == "final":
                row["upper"] = value
            req["measures"].append(row)
    return req


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("observation", type=Path)
    parser.add_argument("statement", type=Path)
    args = parser.parse_args()
    with args.observation.open("rb") as day, args.statement.open("rb") as ledger:
        request = attach(day.read(MAX_BYTES + 1), decode(ledger.read(MAX_BYTES + 1)))
    line = json.dumps(request, separators=(",", ":"), allow_nan=False)
    check(len(line) < MAX_BYTES)
    print(line)
