import unittest

from field import cohort, followup, observation, pages


class FieldTests(unittest.TestCase):
    def setUp(self):
        self.issues = {1: {"state": "OPEN", "reopened": None}}
        self.pulls = {2: {"state": "OPEN", "reopened": None, "main": True}}
        self.plan = cohort(self.issues, self.pulls)
        self.start = "2026-12-31T05:35:09Z"

    def test_keep_initial_denominators_and_separate_local_evidence(self):
        self.issues[1].update(state="COMPLETED", links=[2], reopened="2027-01-02T00:00:00Z",
                              terminal="2027-01-03T00:00:00Z")
        self.issues[3] = {"state": "COMPLETED", "links": []}
        self.pulls[2].update(state="MERGED", oid="a"*40, terminal="2027-01-01T00:00:00Z")
        report = observation(self.plan, self.start, self.issues, self.pulls, set())
        self.assertEqual(report["issues"]["completed"], 1)
        self.assertEqual(report["issues"]["reopened"], 1)
        self.assertEqual(report["pulls"]["merged"], 1)
        self.assertEqual(report["pulls"]["local"], 0)
        report = observation(self.plan, self.start, self.issues, self.pulls, {"a"*40})
        self.assertEqual(report["issues"]["local"], 1)
        self.assertEqual(report["pulls"]["local"], 1)
        data = followup(dict(plan=self.plan, report=report, start=self.start,
                             observed="2027-01-03T01:00:00Z"), "issues")
        self.assertNotIn("resumes", data["outcomes"][0])
        self.assertEqual(data["measures"], [])

    def test_closure_during_baseline_does_not_count_as_follow_up(self):
        self.issues[1].update(state="COMPLETED", links=[], terminal=self.start)
        self.pulls[2].update(state="MERGED", oid="b"*40, terminal="2026-12-31T05:35:04Z")
        report = observation(self.plan, self.start, self.issues, self.pulls, {"b"*40})
        self.assertEqual(report["issues"]["completed"], 0)
        self.assertEqual(report["pulls"]["merged"], 0)
        self.assertEqual(report["issues"]["unknown"], 1)
        self.assertEqual(report["pulls"]["unknown"], 1)

    def test_unavailable_and_retargeted_work_is_never_success(self):
        self.pulls[2].update(main=False, state="MERGED", oid="a"*40)
        report = observation(self.plan, self.start, {}, self.pulls, {"a"*40})
        self.assertEqual(report["issues"]["unknown"], 1)
        self.assertEqual(report["pulls"]["unknown"], 1)
        self.assertEqual(report["pulls"]["merged"], 0)

    def test_incomplete_page_or_wrong_repository_rejected(self):
        repo = {"nameWithOwner": "albert-einshutoin/Suisui", "ref": {"target": {"oid": "b"*40}},
                "issues": {"totalCount": 1, "nodes": [], "pageInfo": {"hasNextPage": False}}}
        with self.assertRaises(ValueError):
            pages([{"data": {"repository": repo}}], "issues")
        repo["issues"]["totalCount"] = 0
        repo["nameWithOwner"] = "unrelated/project"
        with self.assertRaises(ValueError):
            pages([{"data": {"repository": repo}}], "issues")
