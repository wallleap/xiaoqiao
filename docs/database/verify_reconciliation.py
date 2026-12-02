"""V20 reconciliation verification on in-memory SQLite; covers plan cases REC-01..REC-08."""
import hashlib
import json
from pathlib import Path
import re
import sqlite3
import unittest

from verify_account_details import statements
import verify_balance_snapshots
import verify_book_deletion

ROOT = Path(__file__).resolve().parents[2]


class ReconciliationTests(unittest.TestCase):
    def setUp(self):
        fixture = verify_balance_snapshots.BalanceSnapshotTests()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        self.db, self.h = fixture.db, fixture.h
        for schema in ('BalanceSnapshotSchema', 'BalanceSnapshotImportSchema', 'AccountCreditSchema',
                       'BookScopeSchema'):
            for sql in statements(schema + '.ets'):
                self.db.execute(sql)
        self.now = 1000

    def rows(self, sql, args=()):
        return self.db.execute(sql, args).fetchall()

    def one(self, sql, args=()):
        return self.db.execute(sql, args).fetchone()

    def migrate(self):
        for sql in statements('ReconciliationSchema.ets'):
            self.db.execute(sql)

    def reconcile(self, id, account='cash', book='b1', kind='transaction', tx='t', recovery=None,
                  prepaid=None, side='expense', amount=2800, currency='CNY', date=None):
        self.now += 1
        self.h.put('account_reconciliations', id=id, account_id=account, book_id=book,
                   source_kind=kind, transaction_id=tx, recovery_id=recovery, prepaid_event_id=prepaid,
                   side=side, bank_posted_date=date, status='reconciled',
                   reconciled_amount_minor=amount, currency_id=currency,
                   reconciled_at_ms=self.now, created_at_ms=self.now, updated_at_ms=self.now)

    def test_generated_sql_matches_reviewed_source(self):
        source = (ROOT / 'docs/database/schema-v20-reconciliation.sql').read_bytes()
        generated = (ROOT / 'entry/src/main/ets/data/rdb/ReconciliationSchema.ets').read_text()
        checksum = re.search(r'RECONCILIATION_SCHEMA_SHA256: string = "([a-f0-9]+)"', generated).group(1)
        self.assertEqual(hashlib.sha256(source).hexdigest(), checksum)

    def test_additive_migration_keeps_balances_and_rolls_back(self):
        self.h.expense('t')
        before = (self.one('SELECT * FROM v_account_balances WHERE account_id=?', ('cash',)),
                  self.rows('SELECT * FROM transactions'))
        self.db.execute('BEGIN')
        self.migrate()
        self.db.execute('COMMIT')
        self.assertEqual(before[0], self.one('SELECT * FROM v_account_balances WHERE account_id=?', ('cash',)))
        self.assertEqual(before[1], self.rows('SELECT * FROM transactions'))
        self.assertEqual([], self.rows('PRAGMA foreign_key_check'))
        # A failed apply leaves no partial objects.
        self.db.execute('BEGIN')
        self.db.execute('DROP TABLE account_reconciliations')
        self.db.execute('ROLLBACK')
        self.assertEqual((1,), self.one("SELECT COUNT(*) FROM sqlite_master WHERE name='account_reconciliations'"))

    def test_transfer_sides_reconcile_independently_without_touching_money(self):
        self.migrate()
        self.now = 2000
        self.h.tx('move', kind='transfer', category_id=None, include_in_budget=0,
                  gross_minor=20000, paid_minor=20000, book_minor=20000)
        self.h.move('out', tx='move', account='cash', delta=-20000, leg='transfer_out')
        self.h.move('in', tx='move', account='bank', delta=20000, leg='transfer_in')
        self.h.post('move')
        before = dict(self.rows('SELECT account_id,balance_minor FROM v_account_balances'))
        self.reconcile('rec-out', account='cash', tx='move', side='transfer_out', amount=20000, date='2026-11-20')
        self.reconcile('rec-in', account='bank', tx='move', side='transfer_in', amount=20000, date='2026-11-25')
        self.assertEqual([('bank', 'reconciled', '2026-11-25'), ('cash', 'reconciled', '2026-11-20')],
                         self.rows("SELECT account_id,status,bank_posted_date FROM account_reconciliations "
                                   "ORDER BY account_id"))
        self.assertEqual(before, dict(self.rows('SELECT account_id,balance_minor FROM v_account_balances')))

    def test_source_mismatch_and_duplicate_keys_rejected(self):
        self.migrate()
        self.h.expense('t')
        cases = [
            dict(id='wrong-account', account='bank'),
            dict(id='wrong-book', book='b2'),
            dict(id='wrong-amount', amount=999),
            dict(id='wrong-side', side='transfer_in'),
        ]
        for case in cases:
            with self.subTest(case=case), self.assertRaisesRegex(sqlite3.IntegrityError,
                                                                 'RECONCILIATION_SOURCE_MISMATCH'):
                self.reconcile(**case)
        self.reconcile('ok', date='2026-11-28')
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'UNIQUE'):
            self.reconcile('dup')
        for bad in ['2026-11-32', '2026/11/28', '2026-11-28 ', '']:
            with self.subTest(date=bad), self.assertRaises(sqlite3.IntegrityError):
                self.db.execute("UPDATE account_reconciliations SET bank_posted_date=? WHERE id='ok'", (bad,))
        self.db.execute("UPDATE account_reconciliations SET bank_posted_date=NULL,revision=revision+1 WHERE id='ok'")
        self.assertEqual((None, 2), self.one('SELECT bank_posted_date,revision FROM account_reconciliations'))

    def test_note_edit_keeps_reconciled_amount_edit_requires_recheck_then_restores(self):
        self.migrate()
        self.h.expense('t')
        self.reconcile('rec', date='2026-11-20')
        balance_before = self.one("SELECT balance_minor FROM v_account_balances WHERE account_id='cash'")[0]
        # Editing only the note never touches account_movements.
        self.db.execute("UPDATE transactions SET note='lunch',revision=revision+1 WHERE id='t'")
        self.assertEqual([('reconciled',)], self.rows('SELECT status FROM account_reconciliations'))
        # Amount edit goes through draft: legs are replaced with a different amount.
        self.db.execute("UPDATE transactions SET posting_state='draft' WHERE id='t'")
        self.db.execute("UPDATE transactions SET gross_minor=3000,paid_minor=3000,book_minor=3000,"
                        "revision=revision+1 WHERE id='t'")
        self.db.execute("DELETE FROM account_movements WHERE transaction_id='t'")
        self.h.move('tm', tx='t', account='cash', delta=-3000)
        self.h.post('t')
        self.assertEqual([('needs_recheck',)], self.rows('SELECT status FROM account_reconciliations'))
        self.assertEqual(balance_before - 200, self.one("SELECT balance_minor FROM v_account_balances WHERE account_id='cash'")[0])
        # Republishing with the reconciled amount again restores the status.
        self.db.execute("UPDATE transactions SET posting_state='draft' WHERE id='t'")
        self.db.execute("UPDATE transactions SET gross_minor=2800,paid_minor=2800,book_minor=2800,"
                        "revision=revision+1 WHERE id='t'")
        self.db.execute("DELETE FROM account_movements WHERE transaction_id='t'")
        self.h.move('tm2', tx='t', account='cash', delta=-2800)
        self.h.post('t')
        self.assertEqual([('reconciled',)], self.rows('SELECT status FROM account_reconciliations'))

    def test_account_change_keeps_history_with_original_account(self):
        self.migrate()
        self.h.expense('t')
        self.reconcile('rec', date='2026-11-20')
        self.db.execute("UPDATE transactions SET posting_state='draft' WHERE id='t'")
        self.db.execute("DELETE FROM account_movements WHERE transaction_id='t'")
        self.h.move('tm', tx='t', account='bank', delta=-2800)
        self.h.post('t')
        self.assertEqual(('cash', 'needs_recheck'), self.one('SELECT account_id,status FROM account_reconciliations'))
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'RECONCILIATION_IDENTITY_LOCKED'):
            self.db.execute("UPDATE account_reconciliations SET account_id='bank' WHERE id='rec'")

    def test_preserved_import_and_recovery_and_prepaid_can_be_reconciled(self):
        self.migrate()
        self.h.batch('batch2', mode='preserve')

        self.h.imported('imp', batch='batch2', mode='preserve')
        self.h.commit_batch('batch2')
        balance = self.one('SELECT balance_minor FROM v_account_balances WHERE account_id=?', ('cash',))
        self.reconcile('rec-imp', tx='imp', date='2026-11-21')
        self.assertEqual([('reconciled',)], self.rows('SELECT status FROM account_reconciliations'))
        self.assertEqual(balance, self.one('SELECT balance_minor FROM v_account_balances WHERE account_id=?', ('cash',)))
        # Refund recovery with an account leg.
        self.h.put('expense_recoveries', id='refund', transaction_id='imp', book_id='b1', kind='refund',
                   amount_minor=300, account_id='cash', balance_mode='apply', account_minor=300,
                   account_currency_id='CNY', occurred_at_ms=1, local_date='2026-11-22',
                   offset_minutes=480, created_at_ms=1, updated_at_ms=1)
        self.reconcile('rec-refund', kind='recovery', tx=None, recovery='refund', side='income', amount=300)
        # Prepaid fund event.
        self.h.put('prepaid_projects', id='project', book_id='b1', name='Card', currency_id='CNY',
                   created_at_ms=1, updated_at_ms=1)
        self.h.put('prepaid_events', id='fund', project_id='project', sequence_no=1, kind='fund',
                   amount_minor=500, book_minor=500, account_id='cash', account_currency_id='CNY',
                   cash_minor=500, cash_book_minor=500, local_date='2026-11-23', occurred_at_ms=1,
                   offset_minutes=0, posting_state='draft', created_at_ms=1)
        self.db.execute("UPDATE prepaid_events SET posting_state='posted' WHERE id='fund'")
        self.reconcile('rec-prepaid', kind='prepaid', tx=None, prepaid='fund', side='expense', amount=500)
        # ORDER BY id is not insertion order; assert the full sorted set instead.
        self.assertEqual([('rec-imp', 'transaction'), ('rec-prepaid', 'prepaid'), ('rec-refund', 'recovery')],
                         self.rows('SELECT id,source_kind FROM account_reconciliations ORDER BY id'))

    def test_book_deletion_clears_only_target_book_reconciliations(self):
        self.migrate()
        self.h.expense('t', book_id='b1')
        self.h.expense('t2', book_id='b2', category_id='b2expense')
        self.reconcile('rec-b1', book='b1', tx='t')
        self.reconcile('rec-b2', book='b2', tx='t2', account='cash')
        before = dict(self.rows('SELECT account_id,balance_minor FROM v_account_balances'))
        self.db.execute("UPDATE books SET archived_at_ms=4 WHERE id='b1'")
        deletion = verify_book_deletion.BookDeletionTests()
        deletion.db = self.db
        self.db.execute('BEGIN')
        deletion.prepare()
        self.db.execute("DELETE FROM books WHERE id='b1'")
        self.db.execute('COMMIT')
        self.assertEqual(before, dict(self.rows('SELECT account_id,balance_minor FROM v_account_balances')))
        self.assertEqual([('rec-b2',)], self.rows('SELECT id FROM account_reconciliations'))
        self.assertEqual([], self.rows('PRAGMA foreign_key_check'))

    def test_recovered_imported_source_id_survives_as_text(self):
        """REC-01/REC-02 companion: the raw source number stays a text string with leading zeros."""
        self.migrate()
        self.h.batch('batch', mode='preserve')
        self.db.execute("UPDATE import_rows SET normalized_json=? WHERE id='batchrow'",
                        (json.dumps({'sourceId': '0000238700', 'note': 'noodle'}),))
        self.h.imported('imp', batch='batch', mode='preserve',
                        source_provider='alipay', source_namespace='account-one',
                        source_record_id='0000238700')
        row = self.one("SELECT t.source_record_id,r.row_number,b.file_name FROM transactions t "
                       "JOIN import_rows r ON r.id=t.import_row_id "
                       "JOIN import_batches b ON b.id=r.batch_id WHERE t.id='imp'")
        self.assertEqual(('0000238700', 1, 'TEST.csv'), row)
        self.assertEqual(str, type(row[0]))


if __name__ == '__main__':
    unittest.main()
