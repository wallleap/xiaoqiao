"""Verify historical balances and import tracking using isolated SQLite fixtures."""
import sqlite3
import unittest

import verify_partial_transfer as previous


class BalanceSnapshotTests(unittest.TestCase):
    def setUp(self):
        self.fixture = previous.PartialTransferTests()
        self.fixture.setUp()
        self.addCleanup(self.fixture.doCleanups)
        self.db = self.fixture.db
        self.h = self.fixture.h

    def insert_history(self, id='snapshot', currency='CNY', import_row_id=None):
        self.h.put('imported_balance_snapshots', id=id, account_id='cash', currency_id=currency,
                   after_minor=-15020, raw_amount='--150.20', note='Historical fixture',
                   occurred_at_ms=1710000000000, occurred_local_date='2024-03-09',
                   occurred_offset_minutes=480,
                   **({'import_row_id': import_row_id} if import_row_id is not None else {}))

    def test_upgrade_and_import_leave_balances_and_budget_unchanged(self):
        tables = ['balance_adjustments', 'account_movements', 'transactions',
                  'v_account_balances', 'v_book_totals', 'v_budget_expense_flows']
        before = {name: self.fixture.rows(name) for name in tables}
        self.insert_history()
        self.assertEqual(before, {name: self.fixture.rows(name) for name in tables})
        self.assertEqual([(-15020, '--150.20', 'Historical fixture')], self.db.execute(
            'SELECT after_minor,raw_amount,note FROM imported_balance_snapshots WHERE account_id=?', ['cash']).fetchall())
        self.assertEqual([], self.db.execute('PRAGMA foreign_key_check').fetchall())
        self.assertEqual(('ok',), self.db.execute('PRAGMA quick_check').fetchone())

    def test_duplicate_and_wrong_currency_are_rejected(self):
        self.insert_history()
        with self.assertRaises(sqlite3.IntegrityError):
            self.insert_history()
        with self.assertRaises(sqlite3.IntegrityError):
            self.insert_history('wrong-currency', 'USD')
        self.assertEqual(1, len(self.fixture.rows('imported_balance_snapshots')))

    def test_batch_links_survive_upgrade_and_legacy_book_deletion(self):
        self.insert_history('legacy')
        self.h.batch()
        self.db.execute("UPDATE import_batches SET status='committing' WHERE id='batch'")
        self.insert_history('linked', import_row_id='batchrow')
        self.h.commit_batch()
        self.assertEqual([('legacy', None), ('linked', 'batchrow')], self.db.execute(
            'SELECT id,import_row_id FROM imported_balance_snapshots ORDER BY id').fetchall())
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'not selected/confirmed'):
            self.insert_history('late', import_row_id='batchrow')
        self.db.execute("UPDATE books SET archived_at_ms=9 WHERE id='b1'")
        self.db.execute('BEGIN')
        self.db.execute("INSERT INTO book_deletion_context VALUES(1,'b1',1,'isolated-backup',1)")
        self.db.execute("""INSERT INTO book_deletion_balances
                           SELECT account_id,currency_id,balance_minor,0,'deletion-'||account_id
                           FROM v_account_balances""")
        self.db.execute("DELETE FROM books WHERE id='b1'")
        self.db.execute('COMMIT')
        self.assertEqual([('legacy', None), ('linked', None)], self.db.execute(
            'SELECT id,import_row_id FROM imported_balance_snapshots ORDER BY id').fetchall())
        self.assertEqual([], self.db.execute('PRAGMA foreign_key_check').fetchall())
        self.assertEqual(('ok',), self.db.execute('PRAGMA quick_check').fetchone())

if __name__ == '__main__':
    unittest.main()
