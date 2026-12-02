"""V26 recurring rule deletion verification on in-memory SQLite.

Deleting a recurring rule clears its occurrence history (including processed
rows) so the generated entries become reusable as the first period of a new
rule ("delete then rebuild"). A short-lived context table authorises clearing
processed occurrences; without it the V24 delete guard is unchanged.
"""
import hashlib
from pathlib import Path
import re
import sqlite3
import unittest

from verify_account_details import statements
import verify_installments

ROOT = Path(__file__).resolve().parents[2]


class RecurringRuleDeletionTests(unittest.TestCase):
    def setUp(self):
        fixture = verify_installments.InstallmentTests()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        self.db, self.h = fixture.db, fixture.h
        # InstallmentTests.setUp already brings the schema to V25.
        for sql in statements('RecurringRuleDeletionSchema.ets'):
            self.db.execute(sql)

    def rows(self, sql, args=()):
        return self.db.execute(sql, args).fetchall()

    def one(self, sql, args=()):
        return self.db.execute(sql, args).fetchone()

    def fails(self, pattern, sql, args=()):
        with self.assertRaisesRegex(sqlite3.IntegrityError, pattern):
            self.db.execute(sql, args)

    def rule(self, id='r1', **overrides):
        v = dict(id=id, book_id='b1', name='房租', kind='expense', category_id='b1expense',
                 currency_id='CNY', paid_minor=250000, book_currency_id='CNY', book_minor=250000,
                 account_id='cash', freq='monthly', anchor_local_date='2026-12-31',
                 timezone_id='Asia/Shanghai', created_at_ms=1, updated_at_ms=1)
        v.update(overrides)
        self.h.put('recurring_rules', **v)

    def occ(self, id='o1', rule_id='r1', date='2026-12-31', **overrides):
        v = dict(id=id, rule_id=rule_id, book_id='b1', scheduled_local_date=date,
                 status='pending', created_at_ms=1, updated_at_ms=1)
        v.update(overrides)
        self.h.put('recurring_occurrences', **v)

    def seal(self):
        self.db.execute('INSERT INTO recurring_check(id) VALUES(1)')

    # -- generation seal -------------------------------------------------------------

    def test_generated_sql_matches_reviewed_source(self):
        source = (ROOT / 'docs/database/schema-v26-recurring-rule-deletion.sql').read_bytes()
        generated = (ROOT / 'entry/src/main/ets/data/rdb/RecurringRuleDeletionSchema.ets').read_text()
        checksum = re.search(r'RECURRING_RULE_DELETION_SCHEMA_SHA256: string = "([a-f0-9]+)"', generated).group(1)
        self.assertEqual(hashlib.sha256(source).hexdigest(), checksum)

    # -- delete guard behaviour ------------------------------------------------------

    def test_no_context_still_blocks_after_v26(self):
        """V26 regression: without a deletion context the processed-occurrence guard is unchanged."""
        self.rule('r1')
        self.h.expense('gen1')
        self.occ('o1', status='posted', transaction_id='gen1', processed_at_ms=5)
        self.occ('o2', date='2027-01-31', status='skipped')
        self.fails('processed recurring occurrence', "DELETE FROM recurring_occurrences WHERE id='o1'")
        self.fails('processed recurring occurrence', "DELETE FROM recurring_occurrences WHERE id='o2'")
        # pending rows stay deletable with no context
        self.occ('o3', date='2027-02-28')
        self.db.execute("DELETE FROM recurring_occurrences WHERE id='o3'")

    def test_context_allows_clearing_processed_occurrences(self):
        self.rule('r1')
        self.h.expense('gen1')
        self.occ('o1', status='posted', transaction_id='gen1', processed_at_ms=5)
        self.occ('o2', date='2027-01-31', status='skipped')
        self.occ('o3', date='2027-02-28', status='failed', error_code='FX_MISSING')
        # no context: blocked
        self.fails('processed recurring occurrence', "DELETE FROM recurring_occurrences WHERE rule_id='r1'")
        # with context: every status clears
        self.db.execute("INSERT INTO recurring_rule_deletion_context (book_id, rule_id) VALUES ('b1','r1')")
        self.db.execute("DELETE FROM recurring_occurrences WHERE book_id='b1' AND rule_id='r1'")
        self.assertEqual(0, self.one("SELECT COUNT(*) FROM recurring_occurrences WHERE rule_id='r1'")[0])
        # context removed (the finally cleanup) → guard re-armed
        self.db.execute("DELETE FROM recurring_rule_deletion_context WHERE book_id='b1' AND rule_id='r1'")
        self.occ('o4', date='2027-03-31', status='skipped')
        self.fails('processed recurring occurrence', "DELETE FROM recurring_occurrences WHERE id='o4'")
        self.assertEqual(0, self.one("SELECT COUNT(*) FROM recurring_rule_deletion_context")[0])

    def test_context_does_not_authorize_other_rules(self):
        self.rule('r1')
        self.rule('r2', freq='weekly', anchor_local_date='2026-11-02')
        self.h.expense('gen1')
        self.occ('o1', status='posted', transaction_id='gen1', processed_at_ms=5)
        self.occ('o2', rule_id='r2', date='2026-11-02', status='skipped')
        self.db.execute("INSERT INTO recurring_rule_deletion_context (book_id, rule_id) VALUES ('b1','r1')")
        # r1 occurrences clear; r2's processed occurrence stays protected
        self.db.execute("DELETE FROM recurring_occurrences WHERE book_id='b1' AND rule_id='r1'")
        self.fails('processed recurring occurrence', "DELETE FROM recurring_occurrences WHERE id='o2'")
        self.db.execute("DELETE FROM recurring_rule_deletion_context WHERE book_id='b1' AND rule_id='r1'")

    # -- delete then rebuild ---------------------------------------------------------

    def test_deletion_frees_transaction_id_for_rebuild(self):
        """删后重建：清掉旧规则期次后，同一笔账目可作为新规则的首期已入账期次。"""
        self.h.expense('src1')
        self.rule('r1', source_transaction_id='src1', end_kind='count', end_count=1)
        self.occ('o1', status='posted', transaction_id='src1', processed_at_ms=5)
        self.seal()
        # while the old occurrence lives, reusing src1 for a new rule's first period is blocked
        self.rule('r2', source_transaction_id='src1', end_kind='count', end_count=1)
        self.fails('UNIQUE constraint failed: recurring_occurrences.transaction_id',
                   "INSERT INTO recurring_occurrences (id,rule_id,book_id,scheduled_local_date,status,"
                   "transaction_id,processed_at_ms,created_at_ms,updated_at_ms) VALUES "
                   "('o2','r2','b1','2026-12-31','posted','src1',6,6,6)")
        # the deleteRecurringRule flow: clear occurrences (context authorised) then soft-delete r1
        self.db.execute("INSERT INTO recurring_rule_deletion_context (book_id, rule_id) VALUES ('b1','r1')")
        self.db.execute("DELETE FROM recurring_occurrences WHERE book_id='b1' AND rule_id='r1'")
        self.db.execute("DELETE FROM recurring_rule_deletion_context WHERE book_id='b1' AND rule_id='r1'")
        self.db.execute("UPDATE recurring_rules SET deleted_at_ms=9, updated_at_ms=9 WHERE id='r1'")
        # src1 is now reusable as r2's first posted period
        self.db.execute("INSERT INTO recurring_occurrences (id,rule_id,book_id,scheduled_local_date,status,"
                        "transaction_id,processed_at_ms,created_at_ms,updated_at_ms) VALUES "
                        "('o2','r2','b1','2026-12-31','posted','src1',6,6,6)")
        self.assertEqual(('r2', 'src1'),
                         self.one("SELECT rule_id,transaction_id FROM recurring_occurrences WHERE id='o2'"))
        self.assertEqual(0, self.one("SELECT COUNT(*) FROM recurring_occurrences WHERE rule_id='r1'")[0])


if __name__ == '__main__':
    unittest.main()
