"""V15 transfer and migration checks against an isolated SQLite database."""
import sqlite3
import unittest

from verify_account_details import statements
import verify_category_deletion as previous


class PartialTransferTests(unittest.TestCase):
    def setUp(self):
        fixture = previous.CategoryDeletionTests()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        fixture.migrate()
        self.db, self.h = fixture.db, fixture.h
        self.apply('PrepaidCleanupSchema.ets')

    def apply(self, schema):
        self.db.execute('BEGIN')
        try:
            for sql in statements(schema):
                self.db.execute(sql)
            self.db.execute('COMMIT')
        except Exception:
            self.db.execute('ROLLBACK')
            raise

    def insert_transfer(self, id, purpose, source, target, *, fee=0, mode='apply'):
        source_row = dict(import_batch_id='batch', import_row_id='batchrow') if mode == 'preserve' else {}
        self.h.tx(id, kind='transfer', category_id=None, include_in_budget=0, include_in_assets=1,
                  gross_minor=450, paid_minor=450, book_minor=450, balance_mode=mode, **source_row)
        self.h.put('fx_transfer_details', transaction_id=id, purpose=purpose, currency_id='CNY', to_currency_id='CNY',
                   from_account_id=source, to_account_id=target, principal_minor=450, out_minor=450+fee,
                   in_minor=450, fee_minor=fee, book_fee_minor=fee)

    def transfer(self, id, purpose, source, target, *, fee=0):
        self.insert_transfer(id, purpose, source, target, fee=fee)
        if source:
            self.h.move(id+'from', tx=id, account=source, delta=-450-fee, leg='transfer_out')
        if target:
            self.h.move(id+'to', tx=id, account=target, delta=450, leg='transfer_in')
        self.h.post(id)

    def rows(self, table):
        return list(self.db.execute('SELECT * FROM '+table+' ORDER BY 1'))

    def test_upgrade_keeps_published_transfers_and_balances(self):
        self.transfer('old', 'transfer', 'cash', 'bank')
        tables = ['fx_transfer_details', 'transactions', 'account_movements', 'v_account_balances']
        before = {name: self.rows(name) for name in tables}
        self.apply('PartialTransferSchema.ets')
        self.assertEqual(before, {name: self.rows(name) for name in tables})
        self.assertEqual([], self.db.execute('PRAGMA foreign_key_check').fetchall())
        self.assertEqual(('ok',), self.db.execute('PRAGMA quick_check').fetchone())
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'immutable'):
            self.db.execute("UPDATE fx_transfer_details SET purpose='lend' WHERE transaction_id='old'")

    def test_real_side_only_and_principal_excluded_from_totals(self):
        self.apply('PartialTransferSchema.ets')
        before = {name: self.h.balance(name) for name in ('bank', 'cash', 'credit')}
        self.transfer('in', 'borrow', None, 'bank')
        self.transfer('out', 'lend', 'cash', None, fee=20)
        self.transfer('payment', 'loan_repayment', None, 'credit')
        self.assertEqual(before['cash'] - 470, self.h.balance('cash'))
        self.assertEqual(before['bank'] + 450, self.h.balance('bank'))
        self.assertEqual(before['credit'] + 450, self.h.balance('credit'))
        self.assertEqual((0, 20), self.db.execute(
            "SELECT income_minor,expense_minor FROM v_book_totals WHERE book_id='b1' AND book_currency_id='CNY'").fetchone())
        self.assertEqual((20,), self.db.execute(
            "SELECT SUM(amount_minor) FROM v_budget_expense_flows WHERE book_id='b1'").fetchone())
        self.assertEqual((3,), self.db.execute('SELECT COUNT(*) FROM account_movements WHERE transaction_id IS NOT NULL').fetchone())

    def test_partial_transfer_can_be_edited_with_second_account(self):
        self.apply('PartialTransferSchema.ets')
        before = {name: self.h.balance(name) for name in ('bank', 'credit')}
        self.transfer('borrow', 'borrow', None, 'bank')
        self.db.execute("UPDATE transactions SET posting_state='draft',revision=revision+1 WHERE id='borrow'")
        self.db.execute("UPDATE fx_transfer_details SET from_account_id='credit' WHERE transaction_id='borrow'")
        self.h.move('borrowfrom', tx='borrow', account='credit', delta=-450, leg='transfer_out')
        self.h.post('borrow')
        self.assertEqual(before['credit'] - 450, self.h.balance('credit'))
        self.assertEqual(before['bank'] + 450, self.h.balance('bank'))

    def test_rejects_wrong_direction_non_liability_and_extra_leg(self):
        self.apply('PartialTransferSchema.ets')
        for id, purpose, source, target in [
            ('regular', 'transfer', None, 'cash'), ('borrowout', 'borrow', 'cash', None),
            ('lendin', 'lend', None, 'cash'), ('bothmissing', 'loan_repayment', None, None),
        ]:
            with self.subTest(id=id), self.assertRaises(sqlite3.IntegrityError):
                self.insert_transfer(id, purpose, source, target)
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'actual settlement'):
            self.transfer('nonliability', 'loan_repayment', None, 'cash')
        self.insert_transfer('extra', 'withdrawal', None, 'bank')
        self.h.move('extrafrom', tx='extra', account='cash', delta=-450, leg='transfer_out')
        self.h.move('extrato', tx='extra', account='bank', delta=450, leg='transfer_in')
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'actual settlement'):
            self.h.post('extra')

    def test_failed_migration_rolls_back_table_and_publish_guard(self):
        self.transfer('old', 'transfer', 'cash', 'bank')
        before = self.rows('fx_transfer_details')
        self.db.execute('BEGIN')
        try:
            for sql in statements('PartialTransferSchema.ets'):
                self.db.execute(sql)
            with self.assertRaises(sqlite3.IntegrityError):
                self.db.execute("INSERT INTO fx_transfer_details SELECT * FROM fx_transfer_details")
        finally:
            self.db.execute('ROLLBACK')
        self.assertEqual(before, self.rows('fx_transfer_details'))
        with self.assertRaises(sqlite3.IntegrityError):
            self.insert_transfer('new', 'borrow', None, 'bank')

    def test_preserve_keeps_account_balance(self):
        self.apply('PartialTransferSchema.ets')
        before = self.h.balance('bank')
        self.h.batch()
        self.insert_transfer('imported', 'external_receipt', None, 'bank', mode='preserve')
        self.h.move('importedto', tx='imported', account='bank', delta=450, leg='transfer_in')
        self.h.post('imported')
        self.h.commit_batch()
        self.assertEqual(before, self.h.balance('bank'))
        self.h.batch('expense-batch')
        self.h.imported('expense', batch='expense-batch', account='bank')
        self.h.commit_batch('expense-batch')
        self.assertEqual(before, self.h.balance('bank'))
        self.assertEqual((2800,), self.db.execute(
            "SELECT SUM(amount_minor) FROM v_budget_expense_flows WHERE book_id='b1'").fetchone())


if __name__ == '__main__':
    unittest.main()
