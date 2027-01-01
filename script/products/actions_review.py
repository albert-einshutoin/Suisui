"""Convert a verified GitHub Actions main-push record into one read-only work review."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import time

from contracts import PRODUCTS
from field import utc
from verify import decode, MAX_BYTES, responses


JOBS = {name: "verify" for name in PRODUCTS.values()}
JOBS.update(Suisui="Complete validation", SenseLint="SenseLint",
            EvalFolio="EvalFolio", TokiGraph="TokiGraph verification")


def check(ok):
    if not ok:
        raise ValueError("unbound Actions evidence")


def validate(name, sha, run_id, run, jobs, current):
    repo = "albert-einshutoin/" + name
    check(name in JOBS and re.fullmatch("[0-9a-f]{40}", sha) and sha == current)
    check(run["repository"]["full_name"] == run["head_repository"]["full_name"] == repo)
    check(run["path"] == ".github/workflows/ci.yml" and run["event"] == "push" and run["head_branch"] == "main")
    check(type(run_id) is int and run_id > 0 and run["id"] == run_id)
    check(type(jobs["total_count"]) is int and len(jobs["jobs"]) == jobs["total_count"] <= 100)
    matching = [j for j in jobs["jobs"] if j["name"] == JOBS[name]]
    check(len(matching) == 1)
    job = matching[0]
    check(job["run_id"] == run_id and job["run_attempt"] == run["run_attempt"])
    for row in (run, job):
        check(all(type(row[k]) is int and row[k] > 0 for k in ("id", "run_attempt")))
        check(row["head_sha"] == sha and row["status"] == "completed" and row["conclusion"] == "success")
    start, end = utc(job["started_at"]), utc(job["completed_at"])
    check(utc(run["created_at"]) <= start < end)
    return dict(project=name, revision=sha, run=str(run_id)+"."+str(run["run_attempt"]), job=job["id"])


def review(record):
    name, revision = record["project"], record["revision"]
    report = "job-" + str(record["job"])
    # Logical order within one push, not elapsed times. GitHub binds the already-created
    # revision to the run, then starts and finishes its independent verification job.
    refs = dict(branchRef="main", lineageRef=record["run"], fixRef=revision, checkRef="ci-"+record["run"])
    proof = dict(schema="evalfolio/verification/1", scopeRef=name,
                 required=[dict(refs, revision=revision, currentRevision=revision, completed=1)],
                 checks=[dict(refs, scopeRef=name, evidenceRef=report, startRevision=revision,
                              endRevision=revision, started=2, finished=3, unchanged=True,
                              independent=True, verdict="pass")])
    return dict(task="verify_fix", request="修正版"+revision, target=name, coverage="complete",
                docs=[f"Report\tArtifact\tTested\n{report}\t{revision}\t{revision}"],
                sources=[dict(id=report, role="report", format="tsv-v1")], verification=proof)


STEP = "Exercise crash recovery for the read-only peer check"


def checkpoint_line(lines, steps):
    matches = [s for s in steps if s["name"] == STEP]
    check(len(matches) == 1 and matches[0]["status"] == "completed" and matches[0]["conclusion"] == "success")
    step = matches[0]
    found = None
    for line in lines:
        stamp, _, body = line.partition(b" ")
        if body.startswith(b"SUISUI_RECOVERY "):
            check(found is None)
            # Step metadata is second precision. The log has a fractional timestamp.
            check(re.fullmatch(rb"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d+)?Z", stamp))
            second = utc(stamp[:19].decode("ascii")+"Z")
            check(utc(step["started_at"]) <= second <= utc(step["completed_at"]))
            found = decode(body.split(b" ", 1)[1])
    check(found is not None)
    return found


def read_checkpoint(record):
    # Never accept a caller-provided receipt or URL. Only the verified job can publish it.
    check(record["project"] == "Suisui")
    url = "repos/albert-einshutoin/Suisui/actions/jobs/" + str(record["job"])
    cmd = ["gh", "api", "--hostname", "github.com", "--method", "GET"]
    job = decode(subprocess.check_output(cmd + [url, "--jq",
        "{id,run_id,run_attempt,head_sha,steps:[.steps[]|{name,status,conclusion,started_at,completed_at}]}"],
        timeout=30))
    check(job["id"] == record["job"] and job["head_sha"] == record["revision"] and
          str(job["run_id"])+"."+str(job["run_attempt"]) == record["run"])
    with subprocess.Popen(cmd + [url+"/logs"], stdout=subprocess.PIPE) as proc:
        try:
            saved = checkpoint_line(responses(proc.stdout, time.monotonic()+45), job["steps"])
            check(proc.wait(timeout=5) == 0)
            return saved
        finally:
            if proc.poll() is None:
                proc.kill()


def recovery(record, prior, checkpoint):
    revision, run = record["revision"], record["run"]
    op = "op-" + revision
    check(record["project"] == "Suisui" and checkpoint.keys() ==
          {"revision", "run", "restored", "receipt", "count"})
    check(checkpoint["revision"] == revision and checkpoint["run"] == run)
    check(type(checkpoint["count"]) is int and checkpoint["count"] == 1)
    check(prior == dict(state="reconciling", remainingSteps=0, operationRef=op)
          and type(prior["remainingSteps"]) is int)
    check(prior["operationRef"] == op and checkpoint["restored"]["operationRef"] == op)
    receipt = checkpoint["receipt"]
    check(re.fullmatch("[a-f0-9]{32}", receipt))
    # Only the disposable synthetic write has test authorization. No user action is inferred.
    return dict(task="settle_invite", request="合成操作の受領照会", target=revision,
                operation=op, coverage="complete", docs=[f"試行:{op}\n受理:{receipt}"],
                sources=[dict(id="job-"+str(record["job"]), role="delivery")],
                snapshot=dict(revision=revision, currentRevision=revision, policyRef="rules-v1"),
                handoff=dict(target=revision, runRef=run, revision=revision, previous=prior, restored=checkpoint["restored"]),
                ledgerRevision=checkpoint["revision"],
                ledger=dict(caseRef=revision, runRef=run, operationRef=op, traceRef="local-"+revision,
                            stateRef="sqlite-"+run, traceComplete=True, stateComplete=True, expected=1,
                            attempts=[dict(id=op, approved=True)], receipts=[dict(id=receipt, attemptId=op)]))


def collect(name, sha, run_id):
    check(name in JOBS and type(run_id) is int and run_id > 0)
    base = "repos/albert-einshutoin/" + name

    def get(path, fields):
        # No request bodies, arbitrary URLs or write credentials in the exported data.
        return decode(subprocess.check_output(
            ["gh", "api", "--hostname", "github.com", "--method", "GET", base+path, "--jq", fields],
            timeout=30))

    path = "/actions/runs/" + str(run_id)
    run = get(path, "{id,run_attempt,head_sha,status,conclusion,path,event,head_branch,created_at,"
              "repository:{full_name:.repository.full_name},head_repository:{full_name:.head_repository.full_name}}")
    jobs = get(path + "/jobs?per_page=100", "{total_count,jobs:[.jobs[]|{id,name,head_sha,run_id,run_attempt,"
               "status,conclusion,started_at,completed_at}]}")
    current = get("/commits/main", "{sha}")
    return validate(name, sha, run_id, run, jobs, current["sha"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("project", choices=JOBS)
    parser.add_argument("revision")
    parser.add_argument("run", type=int)
    parser.add_argument("--recover", type=Path, metavar="PRIOR")
    args = parser.parse_args()
    record = collect(args.project, args.revision, args.run)
    if args.recover:
        with args.recover.open("rb") as p:
            prior = decode(p.read(MAX_BYTES+1))
        request = recovery(record, prior, read_checkpoint(record))
    else:
        request = review(record)
    print(json.dumps(request, ensure_ascii=False))
