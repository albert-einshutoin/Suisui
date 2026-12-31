import copy
import hashlib
import json
import unittest

from settlement import attach


class SettlementTests(unittest.TestCase):
    def setUp(self):
        self.a, self.b = "a"*24, "b"*24
        states = {self.a: dict(state='completed', reopened=False),
                  self.b: dict(state='open', reopened=True)}
        self.day = json.dumps(dict(plan=dict(issues=[self.a, self.b]),
                                   report=dict(issues=dict(records=states)),
                                   start='2026-12-31T05:35:09Z', observed='2027-01-02T05:41:00Z')).encode()
        self.ledger = dict(observation=hashlib.sha256(self.day).hexdigest(), currency='JPY',
                           group='issues', correctionMs={self.a: 0}, coverage={self.a: 'final', self.b: 'final'}, invoices=[
                               dict(ref='1'*24, status='final', netMicros=100,
                                    allocations={self.a: 70, self.b: 30})])

    def test_counts_unfinished_cost_and_distinguishes_missing_from_zero(self):
        req = attach(self.day, self.ledger)
        bills = [x for x in req['measures'] if x['kind']=='billed']
        self.assertEqual([x['lower'] for x in bills], [70, 30])
        self.assertEqual(bills[0]['unit'], 'JPYMicros')
        self.assertEqual(req['measures'][-1]['lower'], 0)
        self.assertEqual(len(req['measures']), 3)
        self.assertNotIn('resumes', req['outcomes'][1])
        self.assertNotIn('1'*24, json.dumps(req))

    def test_unassigned_charge_estimate_and_duplicates_fail(self):
        for change in (dict(status='estimated'), dict(netMicros=99), dict(netMicros=-1),
                       dict(allocations={self.a: 100, self.b: False}),
                       dict(allocations={'wrong':100}),dict(allocations={}),
                       dict(netMicros=100.0),dict(rawInvoice="sensitive")):
            ledger = copy.deepcopy(self.ledger)
            ledger['invoices'][0].update(change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                attach(self.day, ledger)
        self.ledger['invoices'] *= 2
        with self.assertRaises(ValueError):
            attach(self.day, self.ledger)

    def test_rejects_wrong_cut_missing_scope_currency_and_foreign_time(self):
        for change in (dict(observation='0'*64),dict(group='pulls'),dict(currency='usd'),
                       dict(correctionMs={'wrong': 1}),dict(correctionMs={self.a: -1})):
            with self.subTest(change=change), self.assertRaises(ValueError):
                attach(self.day, {**self.ledger, **change})

    def test_empty_does_not_assign_charges(self):
        self.ledger.update(invoices=[], correctionMs={}, coverage={})
        self.assertEqual(attach(self.day, self.ledger)['measures'], [])

    def test_partial_coverage_is_a_lower_bound_even_if_every_work_has_a_charge(self):
        self.ledger['coverage'][self.b] = 'nondecreasing'
        rows = attach(self.day, self.ledger)['measures']
        self.assertEqual(rows[0]['upper'], 70)
        self.assertNotIn('upper', rows[1])
        for coverage in ({self.a: 'unknown'}, {'unknown': 'final'}, {self.a: True}):
            with self.subTest(coverage=coverage), self.assertRaises(ValueError):
                attach(self.day, dict(self.ledger, coverage=coverage))
        with self.assertRaises(ValueError):
            attach(self.day, dict(self.ledger, invoices=[]))

    def test_possible_discount_is_missing_and_revisions_get_distinct_evidence(self):
        before = attach(self.day, dict(self.ledger, coverage={self.a: 'final'}))
        after = attach(self.day, self.ledger)
        self.assertEqual(len([r for r in before['measures'] if r['kind'] == 'billed']), 1)
        self.assertNotEqual(before['windowRef'], after['windowRef'])
        self.assertNotEqual(before['measures'][0]['ref'], after['measures'][0]['ref'])
        for req in [before, after]:
            for row in req['outcomes'] + req['measures']:
                self.assertEqual(row['binding']['windowRef'], req['windowRef'])
