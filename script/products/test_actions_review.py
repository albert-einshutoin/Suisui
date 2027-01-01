from copy import deepcopy
from pathlib import Path
import tempfile
import unittest

from actions_review import validate, review, recovery, checkpoint_line, STEP
from peer_recovery import publish


class ActionsReviewTests(unittest.TestCase):
    def setUp(self):
        self.sha = "a" * 40
        self.repo = "albert-einshutoin/Suisui"
        self.run = dict(id=11, run_attempt=1, head_sha=self.sha, status="completed", conclusion="success",
                        repository=dict(full_name=self.repo), head_repository=dict(full_name=self.repo),
                        path=".github/workflows/ci.yml", event="push", head_branch="main",
                        created_at="2027-01-01T01:00:00Z")
        self.job = dict(id=23, name="Complete validation", head_sha=self.sha, run_id=11, run_attempt=1,
                        status="completed", conclusion="success", started_at="2027-01-01T01:00:01Z",
                        completed_at="2027-01-01T01:01:00Z")

    def checked(self, **change):
        args = dict(name="Suisui", sha=self.sha, run_id=11, run=self.run,
                    jobs=dict(total_count=1, jobs=[self.job]), current=self.sha)
        return validate(**dict(args, **change))

    def test_real_revision_and_one_finished_job_are_required(self):
        self.assertEqual(review(self.checked())["verification"]["required"][0]["revision"], self.sha)
        for key, value in (("event", "pull_request"), ("head_branch", "next"), ("path", "other"),
                           ("head_repository", dict(full_name="other")), ("head_sha", "b"*40),
                           ("conclusion", "failure"), ("id", 12)):
            with self.subTest(key=key), self.assertRaises(ValueError):
                self.checked(run=dict(self.run, **{key: value}))
        for row in (dict(head_sha="c"*40), dict(run_id=10), dict(run_attempt=2), dict(name="other"),
                    dict(completed_at=self.job["started_at"]), dict(conclusion="cancelled")):
            with self.subTest(row=row), self.assertRaises(ValueError):
                self.checked(jobs=dict(total_count=1, jobs=[dict(self.job, **row)]))
        for rows in ([], [self.job, self.job]):
            with self.assertRaises(ValueError):
                self.checked(jobs=dict(total_count=len(rows), jobs=rows))
        with self.assertRaises(ValueError):
            self.checked(jobs=dict(total_count=2, jobs=[self.job]))
        with self.assertRaises(ValueError):
            self.checked(current="b"*40)

    def test_receipt_is_bound_to_the_local_attempt_not_just_the_log(self):
        with tempfile.TemporaryDirectory() as tmp:
            checkpoint = publish(Path(tmp), self.sha, "11", "1")
        prior = dict(state="reconciling", operationRef="op-"+self.sha, remainingSteps=0)
        request = recovery(self.checked(), prior, checkpoint)
        self.assertEqual(request["ledger"]["receipts"][0]["attemptId"], prior["operationRef"])
        for change in (dict(run="12.1"), dict(receipt=""), dict(revision="c"*40),
                       dict(extra=1), dict(count=2)):
            with self.assertRaises(ValueError):
                recovery(self.checked(), prior, dict(checkpoint, **change))
        switched = deepcopy(prior)
        switched["operationRef"] = "other"
        with self.assertRaises(ValueError):
            recovery(self.checked(), switched, checkpoint)

    def test_checkpoint_requires_successful_step_and_unique_in_window_record(self):
        step = dict(name=STEP, status="completed", conclusion="success", started_at="2027-01-01T01:00:01Z",
                    completed_at="2027-01-01T01:00:04Z")
        line = b'2027-01-01T01:00:04.0000000Z SUISUI_RECOVERY {"count":1}'
        self.assertEqual(checkpoint_line([b'unrelated', line], [step]), dict(count=1))
        for lines, steps in (([line], []), ([line], [dict(step, conclusion="skipped")]),
                             ([line, line], [step]), ([], [step]), ([line], [step, step]),
                             ([line.replace(b"04.", b"05.")], [step])):
            with self.assertRaises(ValueError):
                checkpoint_line(lines, steps)
