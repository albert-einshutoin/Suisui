"""Read-only, fixed-cohort follow-up for Suisui's own engineering work."""
import argparse
from datetime import datetime, timedelta, timezone
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile

REPO = "albert-einshutoin/Suisui"
JST = timezone(timedelta(hours=9))
# The PR timeline's totalCount can count unrelated activity. Read the latest
# actual reopen instead. This supports incidence, not an exact event count.
QUERIES = {
    "issues": 'query($endCursor:String){repository(owner:"albert-einshutoin",name:"Suisui"){nameWithOwner ref(qualifiedName:"refs/heads/main"){target{oid}} issues(first:75,after:$endCursor,orderBy:{field:CREATED_AT,direction:ASC}){totalCount pageInfo{hasNextPage endCursor} nodes{number state stateReason createdAt closedAt timelineItems(last:1,itemTypes:[REOPENED_EVENT]){nodes{__typename ... on ReopenedEvent{createdAt}}} closedByPullRequestsReferences(first:10){totalCount nodes{number repository{nameWithOwner}}}}}}}',
    "pullRequests": 'query($endCursor:String){repository(owner:"albert-einshutoin",name:"Suisui"){nameWithOwner ref(qualifiedName:"refs/heads/main"){target{oid}} pullRequests(first:75,after:$endCursor,orderBy:{field:CREATED_AT,direction:ASC}){totalCount pageInfo{hasNextPage endCursor} nodes{number state baseRefName createdAt closedAt mergedAt mergeCommit{oid} timelineItems(last:1,itemTypes:[REOPENED_EVENT]){nodes{__typename ... on ReopenedEvent{createdAt}}}}}}}',
}


def require(condition):
    if not condition:
        raise ValueError("inconsistent field observation")


def utc(value):
    require(isinstance(value, str) and value.endswith("Z"))
    return datetime.fromisoformat(value[:-1] + "+00:00")


def pages(data, kind):
    result = {}
    total = head = None
    require(isinstance(data, list) and data and kind in QUERIES)
    for index, page in enumerate(data):
        require(not page.get("errors"))
        repo = page["data"]["repository"]
        require(repo["nameWithOwner"] == REPO)
        group = repo[kind]
        if index == 0:
            total, head = group["totalCount"], repo["ref"]["target"]["oid"]
            require(type(total) is int and 0 <= total <= 10000 and re.fullmatch("[a-f0-9]{40}", head))
        require(group["totalCount"] == total and repo["ref"]["target"]["oid"] == head)
        require(group["pageInfo"]["hasNextPage"] is (index < len(data)-1))
        for row in group["nodes"]:
            number, state = row["number"], row["state"]
            require(type(number) is int and number > 0 and number not in result)
            created = utc(row["createdAt"])
            closed = row["closedAt"]
            require((state == "OPEN") == (closed is None))
            if closed is not None:
                require(utc(closed) >= created)
            events = row["timelineItems"]["nodes"]
            require(isinstance(events, list) and len(events) <= 1)
            reopened = None
            if events:
                reopened = events[0]["createdAt"]
                require(events[0]["__typename"] == "ReopenedEvent" and utc(reopened) >= created)
            item = {"state": state, "reopened": reopened, "terminal": closed}
            if kind == "issues":
                require(state in ("OPEN", "CLOSED"))
                if state == "CLOSED":
                    item["state"] = row["stateReason"]
                    require(item["state"] in ("COMPLETED", "NOT_PLANNED", "DUPLICATE"))
                links = row["closedByPullRequestsReferences"]
                require(len(links["nodes"]) == links["totalCount"])
                item["links"] = [p["number"] for p in links["nodes"] if p["repository"]["nameWithOwner"] == REPO]
                require(all(type(n) is int and n > 0 for n in item["links"]))
            else:
                require(state in ("OPEN", "CLOSED", "MERGED"))
                require((state == "MERGED") == (row["mergedAt"] is not None))
                item["main"] = row["baseRefName"] == "main"
                if state == "MERGED":
                    require(utc(row["mergedAt"]) >= created)
                    item["terminal"] = row["mergedAt"]
                    item["oid"] = row["mergeCommit"]["oid"]
                    require(re.fullmatch("[a-f0-9]{40}", item["oid"]) and item["oid"] != "0"*40)
            result[number] = item
    require(len(result) == total)
    return head, result


def ref(kind, number):
    return hashlib.sha256(f"{REPO}/{kind}/{number}".encode()).hexdigest()[:24]


def cohort(issues, pulls):
    return {"issues": sorted(ref("issues", n) for n, row in issues.items() if row["state"] == "OPEN"),
            "pulls": sorted(ref("pulls", n) for n, row in pulls.items() if row["main"] and row["state"] == "OPEN")}


def observation(plan, start, issues, pulls, ancestors):
    def landed(pull):
        return pull["main"] and pull["state"] == "MERGED" and pull["oid"] in ancestors

    result = {}
    for kind, group, done in (("issues", issues, "completed"), ("pulls", pulls, "merged")):
        rows = {ref(kind, n): x for n, x in group.items()}
        counts = dict(unknown=0, open=0, other=0, reopened=0, local=0)
        counts[done] = 0
        states = {}
        keys = plan[kind]
        require(len(keys) == len(set(keys)))
        for key in keys:
            row = rows.get(key)
            # An early page in the baseline could have become obsolete before
            # the cut was sealed. Never credit a closure at or before that cut.
            if (row is None or not row.get("main", True)
                    or (row["state"] != "OPEN" and utc(row["terminal"]) <= utc(start))):
                counts["unknown"] += 1
                continue
            state = row["state"].lower()
            reopened = row["reopened"] is not None and utc(row["reopened"]) > utc(start)
            counts["reopened"] += int(reopened)
            counts[state if state in ("open", done) else "other"] += 1
            local = False
            if state == done:
                local = landed(row) if kind == "pulls" else any(
                    n in pulls and landed(pulls[n]) for n in row["links"])
                counts["local"] += int(local)
            states[key] = dict(state=state, reopened=reopened, local=local)
        result[kind] = dict(counts, denominator=len(keys), records=states)
    return result


def followup(record, kind):
    keys = record["plan"][kind]
    case = "field-" + kind + "-" + record["start"][:10]
    window = record["observed"][:10]
    outcomes = []
    for key, row in record["report"][kind]["records"].items():
        state = row["state"]
        binding = dict(workRef=key, windowRef=window, cohortRef=case)
        # A reopen is observable even when its exact multiplicity is unknown.
        outcome = dict(binding=binding, ref="o"+key,
                       state="completed" if state in ("completed", "merged") else
                       "unfinished" if state == "open" else "failed")
        if not row["reopened"]:
            outcome["resumes"] = 0
        outcomes.append(outcome)
    return dict(schema="evalfolio/followup/1", cohortRef=case, windowRef=window,
                currency="USD", workRefs=keys, outcomes=outcomes, measures=[])


def now():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def collect(initial):
    start = now()
    data = []
    for key, query in QUERIES.items():
        raw = subprocess.check_output(["gh", "api", "graphql", "--hostname", "github.com",
                                       "--paginate", "--slurp", "-f", "query="+query], timeout=120)
        data.append(pages(json.loads(raw), key))
    return build(data, start, now(), initial)


def build(data, begin, end, initial=None):
    (head, issues), (tip, pulls) = data
    require(head == tip and timedelta(0) <= utc(end)-utc(begin) <= timedelta(minutes=5))
    for group in (issues, pulls):
        for row in group.values():
            for event in (row["terminal"], row["reopened"]):
                require(event is None or utc(event) <= utc(end))
    if initial is None:
        plan, start = cohort(issues, pulls), end
        require(plan["issues"] and plan["pulls"])
    else:
        start, plan = initial["start"], initial["plan"]
        require(utc(start) < utc(begin))
    git = ["git", "-C", str(Path(__file__).resolve().parents[2])]
    origin = subprocess.check_output(git+["remote", "get-url", "origin"], text=True).strip()
    require(origin in {prefix+REPO+suffix for prefix in ("https://github.com/", "git@github.com:")
                       for suffix in ("", ".git")})
    # A stale remote-tracking ref must not be presented as confirmation of today's main.
    local = subprocess.check_output(git+["rev-parse", "--verify", "origin/main"], text=True).strip()
    commits = set()
    if local == head:
        commits = set(subprocess.check_output(git+["rev-list", local], text=True).splitlines())
    return dict(start=start, begin=begin, observed=end, main=head, localMainCurrent=local == head,
                plan=plan, report=observation(plan, start, issues, pulls, commits))


def save(root, record):
    start, end = utc(record["start"]), utc(record["observed"])
    day = (end.astimezone(JST).date() - start.astimezone(JST).date()).days
    require(0 <= day <= 30 and end >= start + timedelta(days=day))
    dest = root / f"day-{day:02}.json"
    raw = json.dumps(record, indent=2, sort_keys=True).encode()+b"\n"
    # Publish only complete records. A concurrent run cannot replace an observation.
    with tempfile.NamedTemporaryFile(dir=root) as f:
        f.write(raw)
        f.flush()
        dest.hardlink_to(f.name)
    print(dest.name, hashlib.sha256(raw).hexdigest())
    for kind, fields in record["report"].items():
        print(kind, {k: v for k, v in fields.items() if k != "records"})


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("initial_sha256")
    args = parser.parse_args()
    raw = (args.directory/"day-00.json").read_bytes()
    require(hashlib.sha256(raw).hexdigest() == args.initial_sha256)
    save(args.directory, collect(json.loads(raw)))
