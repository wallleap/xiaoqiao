"""Verify the feature indicators returned by the home ledger's snapshot query."""
import re
import unittest

from verify_account_statement import ROOT, ts_string_value
import verify_expense_shares
import verify_installments
import verify_recurring_amount_segments


class LedgerFeatureBadgeTests(unittest.TestCase):
    def test_snapshot_reads_feature_links_and_reflects_removal(self):
        recurring = verify_recurring_amount_segments.RecurringAmountSegmentTests()
        recurring.setUp()
        self.addCleanup(recurring.doCleanups)
        recurring.migrate()
        fixture = recurring.fixture
        db = recurring.db

        installments = verify_installments.InstallmentTests()
        installments.db, installments.h = db, fixture.h
        installments.built_plan()
        installments.built_plan('no-payments', source='unused-card')
        installments.repayment()
        installments.repayment('unallocated')
        installments.alloc(period='p1q1')
        installments.seal()

        shares = verify_expense_shares.ExpenseShareTests()
        shares.db, shares.h = db, fixture.h
        shares.member('self', tx='card1', is_self=1, share=50000)
        shares.allocation('self-allocation', 'self', amount=50000)
        shares.member('guest', tx='card1', share=100000)
        shares.allocation('guest-allocation', 'guest', amount=100000)
        shares.seal()

        fixture.rule(source_transaction_id='card1', status='paused')
        fixture.h.expense('occurrence')
        fixture.occ(date='2026-10-01', status='posted', transaction_id='occurrence', processed_at_ms=1)
        fixture.h.expense('ordinary')
        fixture.h.expense('other-book', book_id='b2', category_id='b2expense')

        source = (ROOT / 'entry/src/main/ets/data/rdb/LedgerWorkspace.ets').read_text()
        columns = ts_string_value(re.search(r'const LEDGER_FEATURE_COLUMNS =\s*(.*?);', source, re.S)[1], {})
        query = ts_string_value(re.search(r'db\.querySql\(("SELECT t\.id,t\.note,CASE .*?), \[targetBookId',
                                           source, re.S)[1], {'LEDGER_FEATURE_COLUMNS': columns})

        def features(book_id):
            rows = db.execute(query, (book_id, '2026-10-01', '2026-11-01'))
            self.assertEqual(['has_share', 'has_installment', 'has_recurring'],
                             [column[0] for column in rows.description[43:]])
            return {row[0]: row[43:] for row in rows}

        self.assertEqual({
            'card1': (1, 1, 1),
            'unused-card': (0, 1, 0),
            'rep1': (0, 1, 0),
            'unallocated': (0, 0, 0),
            'occurrence': (0, 0, 1),
            'ordinary': (0, 0, 0),
        }, features('b1'))
        self.assertEqual({'other-book': (0, 0, 0)}, features('b2'))

        db.execute("UPDATE recurring_rules SET deleted_at_ms=2 WHERE id='r1'")
        db.execute("UPDATE installment_plans SET deleted_at_ms=2 WHERE id='no-payments'")
        db.execute("DELETE FROM installment_payment_allocations WHERE id='a1'")
        after = features('b1')
        self.assertEqual((1, 1, 0), after['card1'])
        for entry in ('unused-card', 'rep1', 'occurrence'):
            self.assertEqual((0, 0, 0), after[entry])
