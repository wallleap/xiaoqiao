"""V22 expense line verification on in-memory SQLite; covers plan cases SPL-01..SPL-07 (data layer)."""
from pathlib import Path
import sqlite3
import unittest


ROOT = Path(__file__).resolve().parents[2]


class ExpenseLineTests(unittest.TestCase):
    def setUp(self):
        import verify_reimbursement
        fixture = verify_reimbursement.ReimbursementTests()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        self.db, self.h = fixture.db, fixture.h

    def rows(self, sql, args=()):
        return self.db.execute(sql, args).fetchall()

    def one(self, sql, args=()):
        return self.db.execute(sql, args).fetchone()

    def line(self, id, tx='t', category='b1expense', amount=0, book=None, **overrides):
        v = dict(id=id, transaction_id=tx, book_id='b1', category_id=category,
                 amount_minor=amount, book_minor=amount if book is None else book,
                 sort_order=0, note='', created_at_ms=1, updated_at_ms=1)
        v.update(overrides)
        self.h.put('expense_category_lines', **v)

    def recovery(self, id, tx='t', amount=0, kind='refund', **overrides):
        v = dict(id=id, transaction_id=tx, book_id='b1', kind=kind, amount_minor=amount,
                 account_id='cash', balance_mode='apply', occurred_at_ms=2,
                 local_date='2026-10-02', offset_minutes=480, created_at_ms=2, updated_at_ms=2)
        v.update(overrides)
        self.h.put('expense_recoveries', **v)

    def allocation(self, id, recovery_id, line_id, amount=0, book=None, **overrides):
        v = dict(id=id, recovery_id=recovery_id, line_id=line_id, book_id='b1',
                 amount_minor=amount, book_minor=amount if book is None else book, created_at_ms=2)
        v.update(overrides)
        self.h.put('expense_recovery_allocations', **v)

    def seal(self):
        self.db.execute('INSERT INTO expense_line_check(id) VALUES(1)')

    def split(self, tx='t'):
        """¥200 expense split into food ¥120 + daily ¥80."""
        self.h.category('b1daily')
        self.h.expense(tx, paid_minor=20000, gross_minor=20000, book_minor=20000)
        self.line(tx + 'l1', tx=tx, category='b1expense', amount=12000)
        self.line(tx + 'l2', tx=tx, category='b1daily', amount=8000, sort_order=1)

    def test_spl01_split_keeps_single_payment_and_counts_budget_once(self):
        base = self.one("SELECT balance_minor FROM v_account_balances WHERE account_id='cash'")[0]
        self.split()
        # One payment leg only: account -¥200 once.
        self.assertEqual(1, self.one("SELECT COUNT(*) FROM account_movements WHERE transaction_id='t'")[0])
        self.assertEqual(base - 20000, self.one("SELECT balance_minor FROM v_account_balances WHERE account_id='cash'")[0])
        # Category reads expand into lines.
        self.assertEqual([(12000,), (8000,)], self.rows(
            'SELECT amount_minor FROM v_expense_flow_lines WHERE transaction_id=? ORDER BY sort_order', ('t',)))
        self.assertEqual([('b1expense', 12000), ('b1daily', 8000)], self.rows(
            'SELECT category_id,amount_minor FROM v_expense_lines ORDER BY sort_order'))
        # Budget and book totals keep the whole entry exactly once.
        self.assertEqual([(20000,)], self.rows(
            'SELECT amount_minor FROM v_budget_expense_flows WHERE id=? AND amount_minor>0', ('t',)))

    def test_spl03_exact_sum_required_at_publish(self):
        self.h.category('b1daily')
        self.h.tx('t', paid_minor=20000, gross_minor=20000, book_minor=20000)
        self.h.move('m', tx='t', delta=-20000)
        # Building line by line is allowed while under the paid amount...
        self.line('l1', category='b1expense', amount=12000)
        # ...but overfill is rejected immediately (¥200.01 case).
        with self.assertRaises(sqlite3.IntegrityError) as over:
            self.line('l2', category='b1daily', amount=9000)
        self.assertIn('EXPENSE_LINE_EXCEEDS_PAID', str(over.exception))
        # A shortage (¥199.99 case) blocks publishing with the exact gap.
        self.line('l2', category='b1daily', amount=7999)
        with self.assertRaises(sqlite3.IntegrityError) as short:
            self.h.post('t')
        self.assertIn('EXPENSE_LINE_SUM_MISMATCH', str(short.exception))
        # Completing the split in the same draft lets it publish.
        self.db.execute("UPDATE expense_category_lines SET amount_minor=8000,book_minor=8000 WHERE id='l2'")
        self.h.post('t')
        self.assertEqual(20000, self.one(
            'SELECT COALESCE(SUM(amount_minor),0) FROM v_expense_flow_lines WHERE transaction_id=?', ('t',))[0])

    def test_publish_rejects_parent_category_outside_lines(self):
        self.h.category('b1daily')
        self.h.category('b1other')
        self.h.tx('t', paid_minor=20000, gross_minor=20000, book_minor=20000, category_id='b1other')
        self.h.move('m', tx='t', delta=-20000)
        self.line('l1', category='b1expense', amount=12000)
        self.line('l2', category='b1daily', amount=8000, sort_order=1)
        with self.assertRaises(sqlite3.IntegrityError) as wrong:
            self.h.post('t')
        self.assertIn('EXPENSE_LINE_CATEGORY_MISMATCH', str(wrong.exception))
        # The first line doubles as the compatible summary category.
        self.db.execute("UPDATE transactions SET category_id='b1expense' WHERE id='t'")
        self.h.post('t')

    def test_spl04_foreign_currency_shares_stay_exact(self):
        self.h.put('accounts', id='yenacct', name='yenacct', kind='asset', currency_id='JPY',
                   created_at_ms=1, updated_at_ms=1)
        self.h.tx('t', currency_id='JPY', book_currency_id='CNY',
                  gross_minor=5000, paid_minor=5000, book_minor=25000)
        self.h.move('m', tx='t', account='yenacct', currency='JPY', delta=-5000)
        self.h.fx('f', tx='t', src='JPY', dst='CNY', from_minor=5000, to_minor=25000, rate='5')
        for name in ('b1daily', 'b1other', 'b1four'):
            self.h.category(name)
        # Remainder allocation distributes the last minor unit in a fixed order;
        # the final line carries a zero book share legally.
        self.line('l1', category='b1expense', amount=1666, book=8333)
        self.line('l2', category='b1daily', amount=1667, book=8333, sort_order=1)
        self.line('l3', category='b1other', amount=1666, book=8334, sort_order=2)
        with self.assertRaises(sqlite3.IntegrityError):
            self.line('l4', category='b1four', amount=1, book=-1)
        self.line('l4', category='b1four', amount=1, book=0, sort_order=3)
        self.h.category('b1fifth')
        with self.assertRaises(sqlite3.IntegrityError) as over:
            self.line('l5', category='b1fifth', amount=1, book=0, sort_order=4)
        self.assertIn('EXPENSE_LINE_EXCEEDS_PAID', str(over.exception))
        self.h.post('t')
        self.assertEqual((5000, 25000), self.one(
            'SELECT COALESCE(SUM(amount_minor),0),COALESCE(SUM(book_minor),0) FROM v_expense_flow_lines'))
        # Re-reading never recomputes the stored shares.
        self.assertEqual([(1666, 8333), (1667, 8333), (1666, 8334), (1, 0)], self.rows(
            'SELECT amount_minor,book_minor FROM v_expense_flow_lines ORDER BY sort_order'))

    def test_spl02_refund_reduces_only_its_line(self):
        base = self.one("SELECT balance_minor FROM v_account_balances WHERE account_id='cash'")[0]
        self.split()
        self.recovery('r1', amount=3000)
        self.allocation('a1', 'r1', 'tl2', amount=3000)
        self.seal()
        # The refund lands on the daily line only; food keeps its share.
        self.assertEqual([('tl2', 3000)], self.rows(
            'SELECT line_id,amount_minor FROM v_recovery_line_flows'))
        self.assertEqual(base - 17000, self.one("SELECT balance_minor FROM v_account_balances WHERE account_id='cash'")[0])
        # Net per category: daily 80-30=50, food 120 untouched.
        net = dict(self.rows(
            'SELECT f.category_id,f.amount_minor-COALESCE((SELECT SUM(r.amount_minor) '
            'FROM v_recovery_line_flows r WHERE r.line_id=f.line_id),0) '
            'FROM v_expense_flow_lines f WHERE f.transaction_id=?', ('t',)))
        self.assertEqual({'b1expense': 12000, 'b1daily': 5000}, net)
        # Budget keeps counting the whole entry once, minus the recovery.
        self.assertEqual([(-3000,), (20000,)], self.rows(
            'SELECT amount_minor FROM v_budget_expense_flows WHERE id IN (?,?) ORDER BY amount_minor', ('t', 'r1')))
        # Refunding beyond the line's remaining amount is rejected.
        self.recovery('r2', amount=6000, occurred_at_ms=3, local_date='2026-10-04')
        with self.assertRaises(sqlite3.IntegrityError) as beyond:
            self.allocation('a2', 'r2', 'tl2', amount=6000)
        self.assertIn('ALLOCATION_EXCEEDS_LINE', str(beyond.exception))

    def test_allocation_seal_and_recovery_bounds(self):
        self.split()
        self.recovery('r1', amount=3000)
        # Recoveries on split expenses must be fully allocated before sealing.
        with self.assertRaises(sqlite3.IntegrityError) as incomplete:
            self.seal()
        self.assertIn('RECOVERY_ALLOCATION_INCOMPLETE', str(incomplete.exception))
        self.allocation('a1', 'r1', 'tl1', amount=2000)
        with self.assertRaises(sqlite3.IntegrityError):
            self.seal()
        # Allocations may not exceed their recovery either.
        with self.assertRaises(sqlite3.IntegrityError) as over:
            self.allocation('a2', 'r1', 'tl2', amount=2000)
        self.assertIn('ALLOCATION_EXCEEDS_RECOVERY', str(over.exception))
        # Allocations are immutable rows.
        with self.assertRaises(sqlite3.IntegrityError) as immutable:
            self.db.execute("UPDATE expense_recovery_allocations SET amount_minor=1000 WHERE id='a1'")
        self.assertIn('ALLOCATION_IMMUTABLE', str(immutable.exception))
        # Completing the allocation seals cleanly.
        self.allocation('a2', 'r1', 'tl2', amount=1000)
        self.seal()
        self.assertEqual(3000, self.one(
            'SELECT COALESCE(SUM(amount_minor),0) FROM v_recovery_line_flows')[0])
        # An allocation may not target a line of another expense.
        self.h.expense('u', paid_minor=20000, gross_minor=20000, book_minor=20000)
        self.line('ul1', tx='u', amount=20000)
        self.recovery('r2', amount=1000, occurred_at_ms=3, local_date='2026-10-04')
        with self.assertRaises(sqlite3.IntegrityError) as foreign:
            self.allocation('a3', 'r2', 'ul1', amount=1000)
        self.assertIn('ALLOCATION_PARENT_MISMATCH', str(foreign.exception))

    def test_recoveries_freeze_structure_but_not_notes(self):
        self.h.category('b1other')
        self.split()
        self.recovery('r1', amount=3000)
        self.allocation('a1', 'r1', 'tl2', amount=3000)
        self.seal()
        with self.assertRaises(sqlite3.IntegrityError) as insert:
            self.line('l3', category='b1other', amount=1)
        self.assertIn('EXPENSE_LINE_RECOVERY_CONFLICT', str(insert.exception))
        with self.assertRaises(sqlite3.IntegrityError) as amount_edit:
            self.db.execute("UPDATE expense_category_lines SET amount_minor=13000 WHERE id='tl1'")
        self.assertIn('EXPENSE_LINE_RECOVERY_CONFLICT', str(amount_edit.exception))
        # Notes and ordering stay editable.
        self.db.execute("UPDATE expense_category_lines SET note='picnic',sort_order=5 WHERE id='tl1'")
        # Refunded lines cannot be deleted directly; unreffed lines are frozen by
        # the live recovery as well.
        with self.assertRaises(sqlite3.IntegrityError) as refunded:
            self.db.execute("DELETE FROM expense_category_lines WHERE id='tl2'")
        self.assertIn('EXPENSE_LINE_HAS_ALLOCATIONS', str(refunded.exception))
        with self.assertRaises(sqlite3.IntegrityError) as frozen:
            self.db.execute("DELETE FROM expense_category_lines WHERE id='tl1'")
        self.assertIn('EXPENSE_LINE_RECOVERY_CONFLICT', str(frozen.exception))
        # Soft-deleting the recovery requires removing its allocations first.
        with self.assertRaises(sqlite3.IntegrityError) as pending:
            self.db.execute("UPDATE expense_recoveries SET deleted_at_ms=9 WHERE id='r1'")
        self.assertIn('RECOVERY_ALLOCATION_PENDING', str(pending.exception))
        # Re-amounting has the same ordering rule.
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("UPDATE expense_recoveries SET amount_minor=2000 WHERE id='r1'")
        self.db.execute("DELETE FROM expense_recovery_allocations WHERE recovery_id='r1'")
        self.db.execute("UPDATE expense_recoveries SET amount_minor=2000 WHERE id='r1'")
        self.allocation('a1', 'r1', 'tl2', amount=2000)
        self.seal()
        # After removing the recovery the split becomes editable again.
        self.db.execute("DELETE FROM expense_recovery_allocations WHERE recovery_id='r1'")
        self.db.execute("UPDATE expense_recoveries SET deleted_at_ms=9 WHERE id='r1'")
        self.db.execute("DELETE FROM expense_category_lines WHERE transaction_id='t'")
        self.line('tl1', amount=12000)
        self.line('tl2', category='b1daily', amount=8000, sort_order=1)
        self.seal()

    def test_spl06_category_scope_and_history(self):
        self.split()
        self.h.expense('v', paid_minor=2000, gross_minor=2000, book_minor=2000)
        # Cross-book and income categories are rejected by the composite key.
        with self.assertRaises(sqlite3.IntegrityError):
            self.line('bad', tx='v', category='b2expense', amount=1000)
        with self.assertRaises(sqlite3.IntegrityError):
            self.line('bad', tx='v', category='b1income', amount=1000)
        # Archived categories stay selectable; deleted ones do not.
        self.h.category('b1arch')
        self.db.execute("UPDATE categories SET archived_at_ms=1 WHERE id='b1arch'")
        self.line('vl1', tx='v', category='b1arch', amount=1000)
        self.db.execute("DELETE FROM expense_category_lines WHERE id='vl1'")
        self.h.category('b1del')
        self.db.execute("UPDATE categories SET deleted_at_ms=1 WHERE id='b1del'")
        with self.assertRaises(sqlite3.IntegrityError) as deleted:
            self.line('vl2', tx='v', category='b1del', amount=1000)
        self.assertIn('EXPENSE_LINE_CATEGORY_DELETED', str(deleted.exception))
        # Existing lines keep reading after their category is deleted (history).
        self.db.execute("UPDATE categories SET deleted_at_ms=1 WHERE id='b1daily'")
        self.assertEqual(2, self.one('SELECT COUNT(*) FROM v_expense_flow_lines WHERE transaction_id=?', ('t',))[0])
        self.seal()

    def test_spl06_line_reference_blocks_category_deletion(self):
        self.split()
        balance = self.one("SELECT * FROM v_account_balances WHERE account_id='cash'")
        # Physical deletion is refused while an expense line references the category.
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'CATEGORY_DELETE_INTEGRITY'):
            self.db.execute("DELETE FROM categories WHERE id='b1daily'")
        self.assertEqual(1, self.one("SELECT COUNT(*) FROM categories WHERE id='b1daily'")[0])
        self.assertEqual(1, self.one("SELECT COUNT(*) FROM expense_category_lines WHERE category_id='b1daily'")[0])
        self.assertEqual(0, self.one("SELECT COUNT(*) FROM category_history WHERE id='b1daily'")[0])
        self.assertEqual(balance, self.one("SELECT * FROM v_account_balances WHERE account_id='cash'"))
        self.assertEqual([], self.rows('PRAGMA foreign_key_check'))
        # Removing the line reference lets the deletion proceed (SPL-06 history semantics).
        self.db.execute("DELETE FROM expense_category_lines WHERE transaction_id='t'")
        self.db.execute("DELETE FROM categories WHERE id='b1daily'")
        self.assertEqual(0, self.one("SELECT COUNT(*) FROM categories WHERE id='b1daily'")[0])
        self.assertEqual([], self.rows('PRAGMA foreign_key_check'))
        self.seal()

    def test_spl07_partial_writes_roll_back_completely(self):
        self.split()
        before = (self.one("SELECT * FROM v_account_balances WHERE account_id='cash'"),
                  self.rows('SELECT * FROM expense_category_lines ORDER BY id'),
                  self.one('SELECT paid_minor,book_minor FROM transactions WHERE id=?', ('t',)))
        self.db.execute('BEGIN')
        try:
            self.db.execute("UPDATE transactions SET posting_state='draft' WHERE id='t'")
            self.db.execute("DELETE FROM expense_category_lines WHERE transaction_id='t'")
            self.db.execute("UPDATE transactions SET gross_minor=25000,paid_minor=25000,book_minor=25000 WHERE id='t'")
            self.line('nl1', amount=15000, book=15000)
            self.line('nl2', category='b1daily', amount=10000, book=10000, sort_order=1)
            self.db.execute("UPDATE account_movements SET delta_minor=-25000 WHERE transaction_id='t'")
            self.h.post('t')
            raise RuntimeError('simulated failure after publish')
        except RuntimeError:
            self.db.execute('ROLLBACK')
        after = (self.one("SELECT * FROM v_account_balances WHERE account_id='cash'"),
                 self.rows('SELECT * FROM expense_category_lines ORDER BY id'),
                 self.one('SELECT paid_minor,book_minor FROM transactions WHERE id=?', ('t',)))
        self.assertEqual(before, after)
        # A recovery whose allocation is left incomplete rolls back with its rows.
        self.db.execute('BEGIN')
        try:
            self.recovery('rr', amount=3000, occurred_at_ms=5, local_date='2026-10-05')
            self.allocation('aa', 'rr', 'tl1', amount=1000)
            self.seal()
            self.db.execute('COMMIT')
            self.fail('seal should have aborted the incomplete allocation')
        except sqlite3.IntegrityError:
            self.db.execute('ROLLBACK')
        self.assertEqual(0, self.one("SELECT COUNT(*) FROM expense_recoveries WHERE id='rr'")[0])
        self.assertEqual(0, self.one('SELECT COUNT(*) FROM expense_recovery_allocations')[0])

    def test_reedit_replaces_whole_line_set(self):
        self.split()
        # Editing without recoveries: remove all lines, then rebuild.
        self.db.execute("DELETE FROM expense_category_lines WHERE transaction_id='t'")
        self.h.category('b1other')
        self.line('tl1', category='b1other', amount=10000)
        self.line('tl2', category='b1expense', amount=10000, sort_order=1)
        self.seal()
        self.assertEqual([('b1other', 10000), ('b1expense', 10000)], self.rows(
            'SELECT category_id,amount_minor FROM v_expense_flow_lines WHERE transaction_id=? ORDER BY sort_order', ('t',)))
        # Line ids stay unique per transaction; duplicating a category is rejected.
        with self.assertRaises(sqlite3.IntegrityError):
            self.line('tl3', category='b1other', amount=0 if False else 1, book=1)
        # Identity fields never move.
        with self.assertRaises(sqlite3.IntegrityError) as locked:
            self.db.execute("UPDATE expense_category_lines SET transaction_id='u' WHERE id='tl1'")
        self.assertIn('EXPENSE_LINE_IDENTITY_LOCKED', str(locked.exception))


    def test_ledger_lists_show_split_count_and_search_line_categories(self):
        import re
        from verify_account_statement import ts_string_value
        self.split()
        self.seal()
        self.h.expense('plain')
        workspace = (ROOT / 'entry/src/main/ets/data/rdb/LedgerWorkspace.ets').read_text()
        columns = ts_string_value(re.search(r'const LEDGER_FEATURE_COLUMNS =\s*(.*?);', workspace, re.S)[1], {})
        snapshot = ts_string_value(re.search(r'db\.querySql\(("SELECT t\.id,t\.note,CASE .*?), \[targetBookId',
                                             workspace, re.S)[1], {'LEDGER_FEATURE_COLUMNS': columns})
        rows = self.db.execute(snapshot, ('b1', '2000-01-01', '2100-01-01'))
        self.assertEqual(['split_line_count', 'split_category_names'], [c[0] for c in rows.description[46:]])
        found = {row[0]: (row[46], sorted(row[47].split(chr(31))) if row[47] else []) for row in rows}
        self.assertEqual((2, ['b1daily', 'b1expense']), found['t'])
        self.assertEqual((0, []), found['plain'])

        search = (ROOT / 'entry/src/main/ets/data/rdb/RdbLedgerSearch.ets').read_text()
        transactions = re.search(r'const TRANSACTIONS = `([^`]+)`;', search)[1]
        entries = self.db.execute('SELECT * FROM (' + transactions + ')', ('b1',))
        self.assertEqual('split_line_count', entries.description[30][0])
        listed = {row[0]: row for row in entries}
        self.assertEqual((2, 0), (listed['t'][30], listed['plain'][30]))
        # Searching a non-primary line category finds the split entry only.
        matched = self.rows('SELECT id FROM (' + transactions + ') WHERE instr(lower(search_text),lower(?))>0', ('b1', 'b1daily'))
        self.assertEqual([('t',)], matched)

if __name__ == '__main__':
    unittest.main()
