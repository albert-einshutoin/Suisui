import hashlib
import json
from pathlib import Path
import tempfile
import unittest

from field_report import read_series, costs


class FieldReportTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.day = dict(start="2020-12-31T05:00:00Z", observed="2020-12-31T05:00:00Z",
                        plan={"issues": ["a"*24], "pulls": ["b"*24]}, report={})
        for group, key in (("issues", "completed"), ("pulls", "merged")):
            row = dict(state="open", local=False, reopened=False)
            self.day["report"][group] = dict(records={self.day["plan"][group][0]: row}, denominator=1,
                open=1, other=0, unknown=0, local=0, reopened=0, **{key: 0})
        self.pin = self.write(0)

    def write(self, n):
        raw = json.dumps(self.day).encode()
        (self.root / f"day-{n:02}.json").write_bytes(raw)
        return hashlib.sha256(raw).hexdigest()

    def test_missing_is_not_another_observation_or_an_implicit_completion(self):
        self.day["observed"] = "2021-01-02T06:00:00Z"
        self.day["report"]["issues"].update(open=0, unknown=1, records={})
        self.write(2)
        rows = list(read_series(self.root, self.pin, 2))
        self.assertEqual([x[0] for x in rows], [0, 2])
        self.assertEqual(rows[1][2]["report"]["issues"]["unknown"], 1)
        self.assertEqual(len(list(read_series(self.root, self.pin, 0))), 1)
        with self.assertRaises(ValueError):
            list(read_series(self.root, "0"*64, 2))

    def test_cohort_clock_and_redundant_counts_are_verified(self):
        self.write(1)
        with self.assertRaises(ValueError):
            list(read_series(self.root, self.pin, 1))
        self.day["observed"] = "2021-01-01T06:00:00Z"
        self.day["report"]["issues"]["completed"] = 1
        self.write(1)
        with self.assertRaises(ValueError):
            list(read_series(self.root, self.pin, 1))
        self.day["report"]["issues"]["completed"] = 0
        self.day["plan"]["issues"].clear()
        self.write(1)
        with self.assertRaises(ValueError):
            list(read_series(self.root, self.pin, 1))

    def test_shared_invoice_or_mutated_allocation_cannot_be_counted_twice(self):
        seen = {}
        raw = (self.root/"day-00.json").read_bytes()
        for group in ("issues", "pulls"):
            key = self.day["plan"][group][0]
            bill = dict(ref="c"*24, status="final", netMicros=1, allocations={key: 1})
            statement = dict(observation=self.pin, currency="JPY", group=group,
                             invoices=[bill], coverage={key:"final"}, correctionMs={})
            if group == "issues":
                for _ in range(2):
                    self.assertEqual(costs(raw, group, statement, seen)["measures"][0]["lower"], 1)
                statement["invoices"] = [dict(bill, netMicros=2, allocations={key:2})]
            with self.assertRaises(ValueError):
                costs(raw, group, statement, seen)

    def test_next_statement_cannot_drop_prior_bills_or_decrease_recorded_time(self):
        raw = (self.root / "day-00.json").read_bytes()
        key = self.day["plan"]["issues"][0]
        first = dict(ref="a"*24, status="final", netMicros=100, allocations={key: 100})
        second = dict(ref="b"*24, status="final", netMicros=10, allocations={key: 10})
        statement = dict(observation=self.pin, currency="JPY", group="issues",
                         invoices=[first], coverage={key: "final"}, correctionMs={key: 5})
        seen = {}
        costs(raw, "issues", statement, seen)
        with self.assertRaises(ValueError):
            costs(raw, "issues", dict(statement, invoices=[second]), seen)
        next_cut = dict(statement, invoices=[first, second], correctionMs={})
        self.assertEqual(costs(raw, "issues", next_cut, seen)["measures"][0]["lower"], 110)
        with self.assertRaises(ValueError):
            costs(raw, "issues", dict(next_cut, correctionMs={key: 4}), seen)
