"""V23 expense share verification on in-memory SQLite; covers plan cases SHR-01..SHR-07 (data layer)."""
import hashlib
from pathlib import Path
import re
import sqlite3
import unittest

from verify_account_details import statements
from verify_expense_lines import ExpenseLineTests

ROOT = Path(__file__).resolve().parents[2]


class ExpenseShareTests(unittest.TestCase):
    def setUp(self):
        fixture = ExpenseLineTests()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        self.db, self.h = fixture.db, fixture.h
        # ExpenseLineTests.setUp already brings the schema to V22.
        self.pre_balances = self.rows('SELECT * FROM v_account_balances ORDER BY account_id')
        self.pre_totals = self.rows('SELECT * FROM v_book_totals ORDER BY book_id,book_currency_id')
        self.migrate()

    def rows(self, sql, args=()):
        return self.db.execute(sql, args).fetchall()

    def one(self, sql, args=()):
        return self.db.execute(sql, args).fetchone()

    def migrate(self):
        for sql in statements('ExpenseShareSchema.ets'):
            self.db.execute(sql)

    def balances(self):
        return dict(self.rows('SELECT account_id,balance_minor FROM v_account_balances'))

    def member(self, id, tx='t', name=None, is_self=0, share=0, book=None, book_id='b1', **overrides):
        v = dict(id=id, transaction_id=tx, book_id=book_id, name=name or id, is_self=is_self,
                 share_minor=share, book_share_minor=share if book is None else book,
                 sort_order=0, note='', created_at_ms=1, updated_at_ms=1)
        v.update(overrides)
        self.h.put('expense_share_members', **v)

    def allocation(self, id, member, line=None, amount=0, book=None, book_id='b1'):
        self.h.put('expense_share_allocations', id=id, member_id=member, line_id=line, book_id=book_id,
                   amount_minor=amount, book_minor=amount if book is None else book, created_at_ms=1)

    def settlement(self, id, member, direction='received', amount=0, tx='t', account='cash',
                   currency='CNY', book=None, occurred_at_ms=2, local_date='2026-10-02', **overrides):
        v = dict(id=id, member_id=member, transaction_id=tx, book_id='b1', direction=direction,
                 account_id=account, currency_id=currency, amount_minor=amount,
                 book_minor=amount if book is None else book, occurred_at_ms=occurred_at_ms,
                 local_date=local_date, note='', created_at_ms=occurred_at_ms, updated_at_ms=occurred_at_ms)
        v.update(overrides)
        self.h.put('expense_share_settlements', **v)

    def refund_allocation(self, id, recovery, member, amount=0, book=None):
        self.h.put('expense_share_refund_allocations', id=id, recovery_id=recovery, member_id=member,
                   book_id='b1', amount_minor=amount, book_minor=amount if book is None else book,
                   created_at_ms=2)

    def recovery(self, id, tx='t', amount=0, **overrides):
        v = dict(id=id, transaction_id=tx, book_id='b1', kind='refund', amount_minor=amount,
                 account_id='cash', balance_mode='apply', occurred_at_ms=2,
                 local_date='2026-10-02', offset_minutes=480, created_at_ms=2, updated_at_ms=2)
        v.update(overrides)
        self.h.put('expense_recoveries', **v)

    def line(self, id, tx='t', category='b1expense', amount=0, book=None, **overrides):
        v = dict(id=id, transaction_id=tx, book_id='b1', category_id=category,
                 amount_minor=amount, book_minor=amount if book is None else book,
                 sort_order=0, note='', created_at_ms=1, updated_at_ms=1)
        v.update(overrides)
        self.h.put('expense_category_lines', **v)

    def line_allocation(self, id, recovery_id, line_id, amount=0, book=None):
        self.h.put('expense_recovery_allocations', id=id, recovery_id=recovery_id, line_id=line_id,
                   book_id='b1', amount_minor=amount, book_minor=amount if book is None else book,
                   created_at_ms=2)

    def seal(self):
        self.db.execute('INSERT INTO expense_share_check(id) VALUES(1)')

    def shared_expense(self, tx='t', paid=30000, self_share=10000, other_shares=(10000, 10000),
                       names=('self', 'lin', 'chen')):
        """Posted, unsplit expense shared evenly; single-line member allocations."""
        self.h.expense(tx, paid_minor=paid, gross_minor=paid, book_minor=paid)
        shares = [self_share, *other_shares]
        for i, (name, share) in enumerate(zip(names, shares)):
            self.member(name, tx=tx, name=name, is_self=1 if i == 0 else 0, share=share)
            self.allocation(name + 'a', name, amount=share)
        self.seal()

    def test_generated_sql_matches_reviewed_source(self):
        source = (ROOT / 'docs/database/schema-v23-expense-shares.sql').read_bytes()
        generated = (ROOT / 'entry/src/main/ets/data/rdb/ExpenseShareSchema.ets').read_text()
        checksum = re.search(r'EXPENSE_SHARE_SCHEMA_SHA256: string = "([a-f0-9]+)"', generated).group(1)
        self.assertEqual(hashlib.sha256(source).hexdigest(), checksum)

    def test_additive_migration_keeps_balances_and_totals(self):
        self.assertEqual(self.pre_balances, self.rows('SELECT * FROM v_account_balances ORDER BY account_id'))
        self.assertEqual(self.pre_totals, self.rows('SELECT * FROM v_book_totals ORDER BY book_id,book_currency_id'))
        self.assertEqual([], self.rows('PRAGMA foreign_key_check'))

    def test_shr01_basic_share_settlements_and_personal_budget(self):
        base = self.balances()['cash']
        self.shared_expense()
        # One payment only; two incoming settlement legs raise cash.
        self.settlement('s1', 'lin', amount=4000)
        self.settlement('s2', 'chen', amount=10000)
        self.assertEqual(base - 30000 + 14000, self.balances()['cash'])
        self.assertEqual([('share_received', 4000), ('share_received', 10000)], self.rows(
            "SELECT leg,delta_minor FROM v_effective_movements WHERE leg LIKE 'share_%' ORDER BY delta_minor"))
        # Personal reading: the self member's share, not the full expense.
        self.assertEqual([(10000, 10000)], self.rows(
            'SELECT amount_minor,book_minor FROM v_expense_personal_lines'))
        # Budget counts only the self share; book totals keep the full expense once.
        self.assertEqual([(10000,)], self.rows(
            'SELECT amount_minor FROM v_budget_expense_flows WHERE id=?', ('t',)))
        self.assertEqual([(30000, 0)], self.rows(
            'SELECT expense_minor,income_minor FROM v_book_totals'))
        # Per-member status: pending derived from live settlements.
        self.assertEqual([(10000, 0), (10000, 6000), (10000, 10000)], self.rows(
            'SELECT share_minor,pending_minor FROM v_share_member_status ORDER BY name'))
        self.assertEqual([], self.rows('PRAGMA foreign_key_check'))

    def test_shr02_member_guards_and_publish_seals(self):
        # Draft flow lets publish-time seals reject wrong sums.
        self.h.tx('t', paid_minor=10000, gross_minor=10000, book_minor=10000)
        self.h.move('m', delta=-10000)
        self.member('self', is_self=1, share=3340)
        self.member('lin', share=3330)
        with self.assertRaises(sqlite3.IntegrityError) as short:
            self.h.post('t')
        self.assertIn('SHARE_MEMBER_SUM_MISMATCH', str(short.exception))
        # Overfill is rejected at insert time.
        with self.assertRaises(sqlite3.IntegrityError) as over:
            self.member('chen', share=4000)
        self.assertIn('SHARE_MEMBER_EXCEEDS_PAID', str(over.exception))
        # Exactly one self member per transaction.
        with self.assertRaises(sqlite3.IntegrityError):
            self.member('self2', is_self=1, share=1)
        # Completing the split publishes cleanly once every member is allocated.
        self.db.execute("UPDATE expense_share_members SET share_minor=3330,book_share_minor=3330 WHERE id='lin'")
        self.member('chen', share=3330)
        self.allocation('selfa', 'self', amount=3340)
        self.allocation('lina', 'lin', amount=3330)
        self.allocation('chena', 'chen', amount=3330)
        self.h.post('t')
        # A second self member is still rejected after publishing.
        with self.assertRaises(sqlite3.IntegrityError):
            self.member('self3', is_self=1, share=1)
        # Members require an expense parent: income transactions are rejected.
        self.h.category('b1inc', kind='income')
        self.h.tx('inc', kind='income', category_id='b1inc', paid_minor=1000, gross_minor=1000,
                  book_minor=1000, include_in_budget=0, reimbursement_status='none')
        self.h.move('im', tx='inc', delta=1000, leg='income')
        self.h.post('inc')
        with self.assertRaises(sqlite3.IntegrityError) as wrong_kind:
            self.member('bad', tx='inc', is_self=1, share=1000)
        self.assertIn('SHARE_MEMBER_PARENT_MISMATCH', str(wrong_kind.exception))
        # No self member blocks a later re-publish path via the cross-row seal.
        self.shared_expense(tx='u', paid=1000, self_share=0, other_shares=(1000,), names=('ume', 'ulin'))
        self.db.execute("DELETE FROM expense_share_allocations WHERE member_id='ume'")
        self.db.execute("DELETE FROM expense_share_members WHERE id='ume'")
        with self.assertRaises(sqlite3.IntegrityError) as no_self:
            self.seal()
        self.assertIn('SHARE_SELF_MISSING', str(no_self.exception))

    def test_shr02_fixed_order_split_and_settlement_cancel_isolation(self):
        """SHR-02 计划用例：¥100 三人均摊 33.34/33.33/33.33；撤销一笔到账只恢复对应参与人。"""
        base = self.balances()
        self.h.expense('t', paid_minor=10000, gross_minor=10000, book_minor=10000)
        for i, (name, share) in enumerate([('me', 3340), ('lin', 3330), ('chen', 3330)]):
            self.member(name, name=name, is_self=1 if i == 0 else 0, share=share, sort_order=i)
            self.allocation(name + 'a', name, amount=share)
        self.seal()
        # 固定顺序分配：首位成员承担余数 33.34，三人合计恰为 ¥100；初始待收即各自承担额。
        self.assertEqual([(3330, 3330), (3330, 3330), (3340, 3340)], self.rows(
            'SELECT share_minor,pending_minor FROM v_share_member_status ORDER BY name'))
        self.assertEqual([(3340,)], self.rows('SELECT amount_minor FROM v_expense_personal_lines'))
        self.assertEqual([(3340,)], self.rows(
            'SELECT amount_minor FROM v_budget_expense_flows WHERE id=?', ('t',)))
        self.assertEqual([(10000, 0)], self.rows(
            'SELECT expense_minor,income_minor FROM v_book_totals'))
        # lin 收清、chen 部分归还后，撤销 lin 的整笔到账。
        self.settlement('s1', 'lin', amount=3330)
        self.settlement('s2', 'chen', amount=1000)
        self.assertEqual(base['cash'] - 10000 + 4330, self.balances()['cash'])
        self.db.execute("UPDATE expense_share_settlements SET deleted_at_ms=3,updated_at_ms=3 WHERE id='s1'")
        # 只有 lin 的待收恢复；chen 的到账与待收保持原状。
        self.assertEqual([(3330, 2330), (3330, 3330), (3340, 3340)], self.rows(
            'SELECT share_minor,pending_minor FROM v_share_member_status ORDER BY name'))
        self.assertEqual(0, self.one("SELECT net_received_minor FROM v_share_member_status WHERE member_id='lin'")[0])
        self.assertEqual(1000, self.one("SELECT net_received_minor FROM v_share_member_status WHERE member_id='chen'")[0])
        self.assertEqual([], self.rows("SELECT 1 FROM v_effective_movements WHERE id='s1'"))
        self.assertEqual([(1000,)], self.rows("SELECT delta_minor FROM v_effective_movements WHERE id='s2'"))
        self.assertEqual(base['cash'] - 10000 + 1000, self.balances()['cash'])
        # lin 重新付清后待收归零。
        self.settlement('s3', 'lin', amount=3330)
        self.assertEqual(0, self.one("SELECT pending_minor FROM v_share_member_status WHERE member_id='lin'")[0])
        self.assertEqual([], self.rows('PRAGMA foreign_key_check'))

    def test_member_locks_renames_and_recovery_conflict(self):
        self.shared_expense()
        # Renaming the display snapshot stays possible after settlements.
        self.settlement('s1', 'lin', amount=4000)
        self.db.execute("UPDATE expense_share_members SET name='小林',updated_at_ms=3 WHERE id='lin'")
        with self.assertRaises(sqlite3.IntegrityError) as amount_locked:
            self.db.execute("UPDATE expense_share_members SET share_minor=9000 WHERE id='lin'")
        self.assertIn('SHARE_MEMBER_AMOUNT_LOCKED', str(amount_locked.exception))
        with self.assertRaises(sqlite3.IntegrityError) as identity:
            self.db.execute("UPDATE expense_share_members SET transaction_id='u' WHERE id='lin'")
        self.assertIn('SHARE_MEMBER_IDENTITY_LOCKED', str(identity.exception))
        # Hard-deleting a settled member is blocked; soft delete is the only path.
        with self.assertRaises(sqlite3.IntegrityError) as locked:
            self.db.execute("DELETE FROM expense_share_members WHERE id='lin'")
        self.assertIn('SHARE_MEMBER_LOCKED', str(locked.exception))
        # Members cannot appear while a live recovery exists.
        self.recovery('r1', amount=3000)
        with self.assertRaises(sqlite3.IntegrityError) as conflict:
            self.member('late', share=1)
        self.assertIn('SHARE_MEMBER_RECOVERY_CONFLICT', str(conflict.exception))

    def test_allocation_matrix_guards_and_publish_seal(self):
        # Combined split + share: the line x member matrix must be complete.
        self.h.category('b1daily')
        self.h.tx('t', paid_minor=20000, gross_minor=20000, book_minor=20000)
        self.h.move('m', delta=-20000)
        self.line('l1', amount=12000)
        self.line('l2', category='b1daily', amount=8000, sort_order=1)
        self.member('self', is_self=1, share=10000)
        self.member('lin', share=10000, sort_order=1)
        # Line overfill is rejected immediately (cumulative across members).
        self.allocation('x1', 'self', line='l1', amount=7000)
        with self.assertRaises(sqlite3.IntegrityError) as over_line:
            self.allocation('x2', 'lin', line='l1', amount=6000)
        self.assertIn('SHARE_ALLOCATION_EXCEEDS_LINE', str(over_line.exception))
        self.db.execute("DELETE FROM expense_share_allocations WHERE id='x1'")
        # Member overfill is rejected immediately.
        with self.assertRaises(sqlite3.IntegrityError) as over_member:
            self.allocation('bad3', 'self', line='l2', amount=10001)
        self.assertIn('SHARE_ALLOCATION_EXCEEDS_MEMBER', str(over_member.exception))
        self.allocation('bad2', 'self', line='l1', amount=6000)
        # Incomplete matrix blocks publishing.
        self.allocation('a12', 'self', line='l2', amount=4000, book=4000)
        with self.assertRaises(sqlite3.IntegrityError) as incomplete:
            self.h.post('t')
        self.assertIn('SHARE_ALLOCATION_INCOMPLETE', str(incomplete.exception))
        # Completing the matrix publishes; rows are immutable afterwards.
        self.allocation('b1a', 'lin', line='l1', amount=6000)
        self.allocation('b2a', 'lin', line='l2', amount=4000, book=4000)
        self.h.post('t')
        with self.assertRaises(sqlite3.IntegrityError) as immutable:
            self.db.execute("UPDATE expense_share_allocations SET amount_minor=7000 WHERE id='bad2'")
        self.assertIn('SHARE_ALLOCATION_IMMUTABLE', str(immutable.exception))
        # The self member reads only its own matrix slice per line.
        self.assertEqual([('l1', 6000), ('l2', 4000)], self.rows(
            'SELECT line_id,amount_minor FROM v_expense_personal_lines ORDER BY sort_order'))
        # Allocations are locked once real money exists.
        self.settlement('s1', 'lin', amount=10000)
        with self.assertRaises(sqlite3.IntegrityError) as alloc_locked:
            self.db.execute("DELETE FROM expense_share_allocations WHERE id='b1a'")
        self.assertIn('SHARE_ALLOCATION_LOCKED', str(alloc_locked.exception))

    def test_single_line_allocation_shape(self):
        self.shared_expense(paid=1000, self_share=334, other_shares=(333, 333), names=('me', 'lin', 'chen'))
        # One NULL-line allocation per member only.
        with self.assertRaises(sqlite3.IntegrityError):
            self.allocation('dup', 'me', amount=1)
        # A NULL-line allocation alongside real category lines is a publish seal error.
        self.h.tx('v', paid_minor=1000, gross_minor=1000, book_minor=1000)
        self.h.move('vm', tx='v', delta=-1000)
        self.line('vl1', tx='v', amount=1000)
        self.member('vme', tx='v', is_self=1, share=1000)
        self.allocation('vmea', 'vme', amount=1000)
        with self.assertRaises(sqlite3.IntegrityError) as mixed:
            self.h.post('v')
        self.assertIn('SHARE_ALLOCATION_INCOMPLETE', str(mixed.exception))
        self.db.execute("DELETE FROM expense_share_allocations WHERE id='vmea'")
        self.allocation('vmea1', 'vme', line='vl1', amount=1000)
        self.h.post('v')

    def test_shr03_settlement_guards(self):
        self.shared_expense()
        # Cross-currency landing is rejected in the first version.
        with self.assertRaises(sqlite3.IntegrityError) as currency:
            self.settlement('bad', 'lin', amount=1000, account='usd', currency='USD')
        self.assertIn('SHARE_SETTLEMENT_CURRENCY_MISMATCH', str(currency.exception))
        # Archived or foreign accounts are unavailable.
        self.db.execute("UPDATE accounts SET archived_at_ms=2 WHERE id='bank'")
        with self.assertRaises(sqlite3.IntegrityError) as unavailable:
            self.settlement('bad', 'lin', amount=1000, account='bank')
        self.assertIn('SHARE_ACCOUNT_UNAVAILABLE', str(unavailable.exception))
        # Draft parents reject settlements.
        self.h.tx('d', paid_minor=1000, gross_minor=1000, book_minor=1000)
        self.h.move('dm', tx='d', delta=-1000)
        self.member('dme', tx='d', is_self=1, share=1000)
        with self.assertRaises(sqlite3.IntegrityError) as draft:
            self.settlement('bad', 'dme', amount=1, tx='d')
        self.assertIn('SHARE_SETTLEMENT_PARENT_MISMATCH', str(draft.exception))
        # Book amounts must match the settlement amount in the same currency.
        with self.assertRaises(sqlite3.IntegrityError) as book_mismatch:
            self.settlement('bad', 'lin', amount=1000, book=999)
        self.assertIn('SHARE_SETTLEMENT_BOOK_MISMATCH', str(book_mismatch.exception))
        # Received money may not exceed the member's share.
        with self.assertRaises(sqlite3.IntegrityError) as exceeds:
            self.settlement('bad', 'lin', amount=10001)
        self.assertIn('SHARE_SETTLEMENT_EXCEEDS_PENDING', str(exceeds.exception))
        # Returning more than was received is rejected.
        with self.assertRaises(sqlite3.IntegrityError) as returns:
            self.settlement('bad', 'lin', direction='returned', amount=1)
        self.assertIn('SHARE_RETURN_EXCEEDS_RECEIVED', str(returns.exception))
        # Money fields are immutable; edits soft-delete and re-create.
        self.settlement('s1', 'lin', amount=4000)
        with self.assertRaises(sqlite3.IntegrityError) as immutable:
            self.db.execute("UPDATE expense_share_settlements SET amount_minor=5000 WHERE id='s1'")
        self.assertIn('SHARE_SETTLEMENT_IMMUTABLE', str(immutable.exception))
        with self.assertRaises(sqlite3.IntegrityError) as no_hard_delete:
            self.db.execute("DELETE FROM expense_share_settlements WHERE id='s1'")
        self.assertIn('soft-deleted', str(no_hard_delete.exception))
        # Soft delete undoes the leg and frees the pending claim again.
        self.assertEqual(4000, self.one("SELECT net_received_minor FROM v_share_member_status WHERE member_id='lin'")[0])
        self.db.execute("UPDATE expense_share_settlements SET deleted_at_ms=3,updated_at_ms=3 WHERE id='s1'")
        self.assertEqual(0, self.one("SELECT net_received_minor FROM v_share_member_status WHERE member_id='lin'")[0])
        self.assertEqual([], self.rows("SELECT 1 FROM v_effective_movements WHERE id='s1'"))
        self.settlement('s2', 'lin', amount=10000)
        self.assertEqual([], self.rows('PRAGMA foreign_key_check'))

    def test_settlements_protect_expense_and_accounts(self):
        self.shared_expense()
        self.settlement('s1', 'lin', amount=4000)
        # Soft-deleting the expense would orphan the settlement history.
        with self.assertRaises(sqlite3.IntegrityError) as deleted:
            self.db.execute("UPDATE transactions SET deleted_at_ms=9 WHERE id='t'")
        self.assertIn('EXPENSE_HAS_SHARE_SETTLEMENTS', str(deleted.exception))
        # Shrinking below the promised shares is rejected too.
        with self.assertRaises(sqlite3.IntegrityError) as shrunk:
            self.db.execute("UPDATE transactions SET paid_minor=29999 WHERE id='t'")
        self.assertIn('SHARE_MEMBER_EXCEEDS_PAID', str(shrunk.exception))
        # Accounts with settlement history cannot be deleted or re-typed.
        with self.assertRaises(sqlite3.IntegrityError) as account_deleted:
            self.db.execute("UPDATE accounts SET deleted_at_ms=9 WHERE id='cash'")
        self.assertIn('share settlement history', str(account_deleted.exception))
        with self.assertRaises(sqlite3.IntegrityError) as account_typed:
            self.db.execute("UPDATE accounts SET kind='liability' WHERE id='cash'")
        self.assertIn('share settlement history', str(account_typed.exception))

    def test_shr04_refund_allocations_keep_status_stable(self):
        self.shared_expense()
        # Chen pays in full first, then a merchant refund lands.
        self.settlement('s1', 'chen', amount=10000)
        self.recovery('r1', amount=3000)
        # Refund mapping must cover the recovery exactly and stay within shares.
        with self.assertRaises(sqlite3.IntegrityError) as over_recovery:
            self.refund_allocation('f1', 'r1', 'chen', amount=3001)
        self.assertIn('SHARE_REFUND_EXCEEDS_RECOVERY', str(over_recovery.exception))
        self.refund_allocation('f1', 'r1', 'self', amount=1000)
        self.refund_allocation('f2', 'r1', 'lin', amount=1000)
        self.refund_allocation('f3', 'r1', 'chen', amount=1000)
        self.seal()
        # Refunded members see their claim shrink; overpaid turns positive.
        self.assertEqual([(0, 1000, 1000), (9000, 0, 1000), (9000, 0, 1000)], self.rows(
            'SELECT pending_minor,overpaid_minor,refunded_minor FROM v_share_member_status '
            'ORDER BY name'))
        # Immutable rows: edits delete and reinsert.
        with self.assertRaises(sqlite3.IntegrityError) as immutable:
            self.db.execute("UPDATE expense_share_refund_allocations SET amount_minor=2000 WHERE id='f1'")
        self.assertIn('SHARE_REFUND_IMMUTABLE', str(immutable.exception))
        # Recoveries on shared expenses cannot change while member mappings exist.
        with self.assertRaises(sqlite3.IntegrityError) as pending:
            self.db.execute("UPDATE expense_recoveries SET deleted_at_ms=9 WHERE id='r1'")
        self.assertIn('RECOVERY_ALLOCATION_PENDING', str(pending.exception))
        # The personal budget deducts only the self member's refund slice.
        self.assertEqual([(-1000,), (10000,)], self.rows(
            'SELECT amount_minor FROM v_budget_expense_flows WHERE id IN (?,?) ORDER BY amount_minor',
            ('t', 'r1')))
        # Returning the overpaid part settles the member exactly.
        self.settlement('s2', 'chen', direction='returned', amount=1000)
        self.assertEqual(0, self.one("SELECT overpaid_minor FROM v_share_member_status WHERE member_id='chen'")[0])
        # A refund may exceed a member's share while still inside the recovery.
        self.shared_expense(tx='u', paid=30000, self_share=20000, other_shares=(5000, 5000),
                            names=('ume', 'ulin', 'uchen'))
        self.recovery('ru', tx='u', amount=15000)
        self.refund_allocation('uf1', 'ru', 'uchen', amount=5000)
        self.refund_allocation('uf2', 'ru', 'ulin', amount=5000)
        with self.assertRaises(sqlite3.IntegrityError) as over_share:
            self.refund_allocation('uf3', 'ru', 'uchen', amount=1000)
        self.assertIn('SHARE_REFUND_EXCEEDS_SHARE', str(over_share.exception))
        self.assertEqual([], self.rows('PRAGMA foreign_key_check'))

    def test_refund_without_self_slice_leaves_budget_untouched(self):
        self.shared_expense()
        self.recovery('r1', amount=2000)
        self.refund_allocation('f1', 'r1', 'lin', amount=1000)
        self.refund_allocation('f2', 'r1', 'chen', amount=1000)
        self.seal()
        # The whole refund belongs to others; the personal budget keeps the full share.
        self.assertEqual([(0,), (10000,)], self.rows(
            'SELECT amount_minor FROM v_budget_expense_flows WHERE id IN (?,?) ORDER BY amount_minor',
            ('t', 'r1')))

    def test_shr05_combined_split_share_and_refund_layers(self):
        # Split + share + refund: both conservation layers stay explicit.
        self.h.category('b1daily')
        self.h.expense('t', paid_minor=20000, gross_minor=20000, book_minor=20000)
        self.line('l1', amount=12000)
        self.line('l2', category='b1daily', amount=8000, sort_order=1)
        self.member('self', is_self=1, share=10000)
        self.member('lin', share=10000, sort_order=1)
        self.allocation('a1', 'self', line='l1', amount=6000)
        self.allocation('a2', 'self', line='l2', amount=4000, book=4000)
        self.allocation('b1', 'lin', line='l1', amount=6000)
        self.allocation('b2', 'lin', line='l2', amount=4000, book=4000)
        self.seal()
        # A refund on the food line maps to both layers.
        self.recovery('r1', amount=3000)
        self.line_allocation('ra1', 'r1', 'l1', amount=3000)
        self.refund_allocation('fa1', 'r1', 'self', amount=1500)
        self.refund_allocation('fa2', 'r1', 'lin', amount=1500)
        self.seal()
        # Personal lines: self slice per line; budget follows the same slice.
        self.assertEqual([(6000,), (4000,)], self.rows(
            'SELECT amount_minor FROM v_expense_personal_lines ORDER BY sort_order'))
        self.assertEqual([(-1500,), (4000,), (6000,)], self.rows(
            'SELECT amount_minor FROM v_budget_expense_flows WHERE id IN (?,?) ORDER BY amount_minor',
            ('t', 'r1')))
        # The line layer still reduces only the refunded line.
        self.assertEqual([('l1', 3000)], self.rows(
            'SELECT line_id,amount_minor FROM v_recovery_line_flows'))

    def test_shr07_book_deletion_clears_share_layers_and_v22_gaps(self):
        # Rich b1 data: combined split + share + settlement + refund + line allocation.
        self.test_shr05_combined_split_share_and_refund_layers()
        # After the ¥15 refund slice, Lin's pending claim shrinks to ¥85.
        self.settlement('s1', 'lin', amount=8500)
        # A b2 expense keeps the shared account carry-over meaningful.
        self.h.expense('b2t', book_id='b2', category_id='b2expense', paid_minor=2000,
                       gross_minor=2000, book_minor=2000, account='cash')
        before = self.balances()
        self.db.execute("UPDATE books SET archived_at_ms=3 WHERE id='b1'")
        revision = self.one('SELECT revision FROM books WHERE id=?', ('b1',))[0]
        self.db.execute('INSERT INTO book_deletion_context VALUES(1,?,?,?,?)',
                        ('b1', revision, 'test-share-backup.xqbackup', 99))
        sums = {}
        for account, delta in self.db.execute(
            'SELECT m.account_id,m.delta_minor FROM v_effective_movements m '
            'WHERE m.transaction_id IN (SELECT id FROM transactions WHERE book_id=?) '
            'OR (m.adjustment_id IS NULL AND m.id IN (SELECT e.id FROM prepaid_events e '
            'JOIN prepaid_projects p ON p.id=e.project_id WHERE p.book_id=?))', ('b1', 'b1')):
            sums[account] = sums.get(account, 0) + delta
        for account, currency in self.db.execute('SELECT id,currency_id FROM accounts'):
            self.db.execute('INSERT INTO book_deletion_balances VALUES(?,?,?,?,?)',
                            (account, currency, before[account], sums.get(account, 0), 'carry-' + account))
        self.db.execute('BEGIN')
        self.db.execute("DELETE FROM books WHERE id='b1'")
        self.db.execute('COMMIT')
        # Shared-account balances are carried over exactly.
        self.assertEqual(before, self.balances())
        self.assertEqual([], self.rows('PRAGMA foreign_key_check'))
        for table in ['expense_share_members', 'expense_share_allocations',
                      'expense_share_settlements', 'expense_share_refund_allocations',
                      'expense_category_lines', 'expense_recovery_allocations',
                      'expense_recoveries', 'transactions']:
            self.assertEqual(0, self.one('SELECT COUNT(*) FROM ' + table + " WHERE book_id='b1'")[0],
                             table + ' still has b1 rows')
        for table in ['book_deletion_context', 'book_deletion_balances']:
            self.assertEqual(0, self.one('SELECT COUNT(*) FROM ' + table)[0])
        # b2 data survives untouched.
        self.assertEqual(1, self.one("SELECT COUNT(*) FROM transactions WHERE book_id='b2'")[0])
        # A new shared expense works on the surviving book.
        self.h.expense('b2u', book_id='b2', category_id='b2expense', paid_minor=900,
                       gross_minor=900, book_minor=900, account='cash')
        self.member('b2me', tx='b2u', book_id='b2', is_self=1, share=300)
        self.member('b2lin', tx='b2u', book_id='b2', name='lin', share=300, sort_order=1)
        self.member('b2chen', tx='b2u', book_id='b2', name='chen', share=300, sort_order=2)
        for name in ('b2me', 'b2lin', 'b2chen'):
            self.allocation(name + 'a', name, amount=300, book_id='b2')
        self.seal()

    def test_issue13_wal_reader_snapshot_regression(self):
        """问题13回归：写事务内经独立读连接读行表得到未提交前的旧快照（OHOS RDB 行为），
        旧实现 loadLineStates 取回已被本事务删除的旧行 ID，分摊插入触发
        SHARE_ALLOCATION_PARENT_MISMATCH；修复后由写入指令+新行 ID 组装矩阵，不再写后读。"""
        import os
        import tempfile
        self.h.category('b1daily')
        self.h.expense('t', paid_minor=24000, gross_minor=24000, book_minor=24000)
        self.line('old-1', amount=14000)
        self.line('old-2', category='b1daily', amount=10000, sort_order=1)
        self.db.execute('INSERT INTO expense_line_check(id) VALUES(1)')

        fd, path = tempfile.mkstemp(suffix='.db')
        os.close(fd)
        self.addCleanup(os.unlink, path)
        for suffix in ('-wal', '-shm'):
            wal_path = path + suffix
            self.addCleanup(lambda p=wal_path: os.path.exists(p) and os.unlink(p))
        writer = sqlite3.connect(path)
        writer.isolation_level = None
        self.addCleanup(writer.close)
        self.db.backup(writer)
        writer.execute('PRAGMA journal_mode=WAL')
        writer.execute('PRAGMA foreign_keys=ON')
        reader = sqlite3.connect(path)
        self.addCleanup(reader.close)
        reader.execute('PRAGMA foreign_keys=ON')

        def begin_edit():
            writer.execute('BEGIN')
            writer.execute("UPDATE transactions SET posting_state='draft',revision=revision+1 WHERE id='t'")
            writer.execute("DELETE FROM expense_category_lines WHERE transaction_id='t'")
            writer.execute("INSERT INTO expense_category_lines VALUES "
                           "('new-1','t','b1','b1expense','expense',14000,14000,0,'',1,1,1)")
            writer.execute("INSERT INTO expense_category_lines VALUES "
                           "('new-2','t','b1','b1daily','expense',10000,10000,1,'',1,1,1)")
            for index, name in enumerate(('me', 'lin', 'chen')):
                writer.execute("INSERT INTO expense_share_members VALUES (?,'t','b1',?,?,8000,8000,?,'',1,1,1)",
                               (name, name, 1 if name == 'me' else 0, index))
            # 修复后的行 ID 来自 insertLines 返回值，不再经读连接回读。
            return ['new-1', 'new-2']

        def matrix(line_ids, member_ids, line_totals, member_totals):
            remaining = list(member_totals)
            rows_out = []
            for line_index, total in enumerate(line_totals):
                if line_index == len(line_totals) - 1:
                    rows_out.append(list(remaining))
                    remaining = [0] * len(remaining)
                    continue
                total_weight = sum(member_totals)
                floors, fracs, assigned = [], [], 0
                for capacity, weight in zip(remaining, member_totals):
                    numerator = total * weight
                    capped = min(numerator // total_weight, capacity)
                    floors.append(capped)
                    fracs.append(numerator % total_weight)
                    assigned += capped
                shortage = total - assigned
                order = sorted(range(len(remaining)), key=lambda i: (-fracs[i], i))
                while shortage > 0:
                    placed = False
                    for i in order:
                        if shortage == 0:
                            break
                        if remaining[i] > floors[i]:
                            floors[i] += 1
                            shortage -= 1
                            placed = True
                    assert placed
                rows_out.append(floors)
                remaining = [cap - row for cap, row in zip(remaining, floors)]
            return [[(line_ids[li], member_ids[mi], amount) for mi, amount in enumerate(row)]
                    for li, row in enumerate(rows_out)]

        member_ids, member_totals = ['me', 'lin', 'chen'], [8000, 8000, 8000]
        line_totals = [14000, 10000]

        # 旧实现：写事务内经读连接 loadLineStates，读到的是提交前旧快照。
        begin_edit()
        self.assertEqual([('old-1', 14000, 14000), ('old-2', 10000, 10000)],
                         reader.execute("SELECT id,amount_minor,book_minor FROM expense_category_lines "
                                        "WHERE transaction_id='t' ORDER BY sort_order").fetchall())
        self.assertEqual([('new-1',), ('new-2',)],
                         writer.execute("SELECT id FROM expense_category_lines "
                                        "WHERE transaction_id='t' ORDER BY sort_order").fetchall())
        with self.assertRaises(sqlite3.IntegrityError) as stale:
            writer.execute("INSERT INTO expense_share_allocations VALUES ('bad','me','old-1','b1',4667,4667,1)")
        self.assertIn('SHARE_ALLOCATION_PARENT_MISMATCH', str(stale.exception))
        writer.execute('ROLLBACK')
        self.assertEqual([], reader.execute("SELECT 1 FROM expense_share_members WHERE transaction_id='t'").fetchall())

        # 修复后：指令行值 + insertLines 返回的新行 ID 组装矩阵，全流程提交成功。
        line_ids = begin_edit()
        for row_index, row in enumerate(matrix(line_ids, member_ids, line_totals, member_totals)):
            for line_id, member_id, amount in row:
                writer.execute("INSERT INTO expense_share_allocations VALUES (?,?,?,?,?,?,1)",
                               (f'n{row_index}-{member_id}', member_id, line_id, 'b1', amount, amount))
        writer.execute("UPDATE transactions SET posting_state='posted' WHERE id='t'")
        writer.execute('INSERT INTO expense_line_check(id) VALUES(1)')
        writer.execute('INSERT INTO expense_share_check(id) VALUES(1)')
        writer.execute('COMMIT')

        self.assertEqual([(8000,), (8000,), (8000,)], reader.execute(
            'SELECT SUM(amount_minor) FROM expense_share_allocations GROUP BY member_id '
            'ORDER BY member_id').fetchall())
        self.assertEqual([(14000,), (10000,)], reader.execute(
            'SELECT SUM(amount_minor) FROM expense_share_allocations GROUP BY line_id '
            'ORDER BY line_id').fetchall())
        self.assertEqual([(4667,), (3333,)], reader.execute(
            'SELECT amount_minor FROM v_expense_personal_lines ORDER BY sort_order').fetchall())
        self.assertEqual([(8000, 8000), (8000, 8000), (8000, 8000)], reader.execute(
            'SELECT share_minor,pending_minor FROM v_share_member_status ORDER BY name').fetchall())
        self.assertEqual([], reader.execute('PRAGMA foreign_key_check').fetchall())


if __name__ == '__main__':
    unittest.main()
