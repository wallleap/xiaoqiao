"""Exercise the ArkTS statistics and budget queries against posted expenses in SQLite."""
import json
import ast
from pathlib import Path
import re
import unittest

import verify_expense_shares


REPOSITORY = (
    Path(__file__).resolve().parents[2]
    / 'entry/src/main/ets/data/rdb/RdbStatisticsRepository.ets'
)
WORKSPACE = REPOSITORY.with_name('LedgerWorkspace.ets')
BUDGET_SQL = REPOSITORY.with_name('BudgetExpenseFlowsSql.ets')
RECOVERY_ALLOCATION = REPOSITORY.with_name('RdbRecoveryAllocation.ets')


def query_after(marker):
    source = REPOSITORY.read_text().rsplit(marker, 1)[1].split('[bookId, startDate, endDateExclusive]', 1)[0]
    return ''.join(json.loads(value) for value in re.findall(r'"(?:[^"\\]|\\.)*"', source))


class StatisticsPersonalTests(unittest.TestCase):
    def setUp(self):
        self.fixture = verify_expense_shares.ExpenseShareTests()
        self.fixture.setUp()
        self.addCleanup(self.fixture.doCleanups)
        self.range_args = ('b1', '2026-10-01', '2026-11-01')

    def expenses(self):
        sql = query_after('const values: StatisticsRawEntry[] = [];')
        return self.fixture.rows(sql, self.range_args)

    def refunds(self):
        sql = query_after('const receipts = await this.store.querySql(')
        return self.fixture.rows(sql, self.range_args)

    def budget_query(self, variable, args):
        source = WORKSPACE.read_text()
        cte = BUDGET_SQL.read_text().split('export const BUDGET_EXPENSE_FLOWS = ', 1)[1].split(';', 1)[0]
        query = source.split(f'const {variable} = await db.querySql(BUDGET_EXPENSE_FLOWS +', 1)[1]
        sql = ''.join(json.loads(value) for value in re.findall(
            r'"(?:[^"\\]|\\.)*"', cte + query.split('[targetBookId, period.start, period.endExclusive', 1)[0]
        ))
        return self.fixture.rows(sql, self.range_args + args)

    def assert_budget(self, total, natures=()):
        self.assertEqual([(str(total),)], self.budget_query('usage', ()))
        self.assertEqual(list(natures), [
            (row[0], row[4]) for row in self.budget_query('lines', ('', 'b1')) if row[0] == 'nature'
        ])

    def nature(self):
        self.fixture.h.put('spending_natures', id='nature', book_id='b1', name='Test', name_key='Test',
                           color_token='neutral', created_at_ms=1, updated_at_ms=1)

    def test_unsplit_expense_reads_self_share_and_refund(self):
        self.fixture.shared_expense()
        self.fixture.recovery('refund', amount=6000)
        for member in ('self', 'lin', 'chen'):
            self.fixture.refund_allocation('refund-' + member, 'refund', member, amount=2000)
        self.fixture.seal()
        self.assertEqual([('t', '10000')], [(row[0], row[6]) for row in self.expenses()])
        self.assertEqual([('refund', '2000')], [(row[0], row[7]) for row in self.refunds()])
        self.assert_budget(8000)

    def test_explicit_lines_read_only_self_and_keep_refund_category(self):
        f = self.fixture
        self.nature()
        f.h.category('b1daily')
        f.h.tx('t', paid_minor=20000, gross_minor=20000, book_minor=20000, spending_nature_id='nature')
        f.h.move('m', delta=-20000)
        f.line('l1', amount=12000)
        f.line('l2', category='b1daily', amount=8000, sort_order=1)
        f.member('self', is_self=1, share=10000)
        f.member('friend', share=10000, sort_order=1)
        for member in ('self', 'friend'):
            f.allocation(member + '-l1', member, line='l1', amount=6000)
            f.allocation(member + '-l2', member, line='l2', amount=4000)
        f.h.post('t')
        f.recovery('refund', amount=3000)
        f.line_allocation('refund-l1', 'refund', 'l1', amount=3000)
        f.refund_allocation('refund-self', 'refund', 'self', amount=1500)
        f.refund_allocation('refund-friend', 'refund', 'friend', amount=1500)
        f.seal()
        self.assertEqual(
            {'l1': '6000', 'l2': '4000'},
            {row[13]: row[6] for row in self.expenses()},
        )
        self.assertEqual(
            [('b1expense', '1500', 'l1', '3000', '3000')],
            [(row[4], row[7], row[10], row[11], row[12]) for row in self.refunds()],
        )
        self.assert_budget(8500, [('nature', '8500')])

    def test_missing_self_cell_means_zero_for_that_category(self):
        f = self.fixture
        self.nature()
        f.h.category('b1daily')
        f.h.tx('t', paid_minor=200, gross_minor=200, book_minor=200, spending_nature_id='nature')
        f.h.move('m', delta=-200)
        f.line('l1', amount=50)
        f.line('l2', category='b1daily', amount=150, sort_order=1)
        f.member('self', is_self=1, share=0)
        f.member('friend', share=200, sort_order=1)
        f.allocation('friend-l1', 'friend', line='l1', amount=50)
        f.allocation('friend-l2', 'friend', line='l2', amount=150)
        f.h.post('t')
        self.assertEqual({'l1': '0', 'l2': '0'}, {row[13]: row[6] for row in self.expenses()})
        self.assert_budget(0, [('nature', '0')])
        f.db.execute("UPDATE spending_natures SET archived_at_ms=2 WHERE id='nature'")
        self.assert_budget(0)

    def test_refund_matrix_query_reads_original_cells_and_refund_margins(self):
        f = self.fixture
        f.h.category('b1daily')
        f.h.tx('t', paid_minor=20000, gross_minor=20000, book_minor=20000)
        f.h.move('m', delta=-20000)
        f.line('l1', amount=10000)
        f.line('l2', category='b1daily', amount=10000, sort_order=1)
        f.member('self', is_self=1, share=10000)
        f.member('friend', share=10000, sort_order=1)
        f.allocation('friend-l1', 'friend', line='l1', amount=10000)
        f.allocation('self-l2', 'self', line='l2', amount=10000)
        f.h.post('t')
        f.recovery('old', amount=5000, local_date='2026-09-30')
        f.line_allocation('old-l1', 'old', 'l1', amount=5000)
        f.refund_allocation('old-friend', 'old', 'friend', amount=5000)
        f.recovery('current', amount=2500)
        f.line_allocation('current-l2', 'current', 'l2', amount=2500)
        f.refund_allocation('current-self', 'current', 'self', amount=2500)
        f.seal()
        source = RECOVERY_ALLOCATION.read_text().split('const rows = await db.querySql(', 1)[1].split(', args);', 1)[0]
        scope = json.dumps(
            't.book_id=? AND EXISTS(SELECT 1 FROM expense_recoveries r WHERE r.transaction_id=t.id '
            'AND r.book_id=t.book_id AND r.deleted_at_ms IS NULL AND r.local_date>=? AND r.local_date<?)'
        )
        literals = re.findall(r"""'(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*" """.strip(), source.replace('+ scope +', '+ ' + scope + ' +'))
        sql = ''.join(ast.literal_eval(value) for value in literals)
        rows = f.rows(sql, self.range_args)
        self.assertEqual([(row[2], row[4], row[5], row[6], row[8]) for row in rows], [
            ('', 0, 'l1', 'friend', '10000'),
            ('', 0, 'l2', 'self', '10000'),
            ('current', 1, 'l2', '', '2500'),
            ('current', 2, '', 'self', '2500'),
            ('old', 1, 'l1', '', '5000'),
            ('old', 2, '', 'friend', '5000'),
        ])
        self.assertEqual(f.rows(sql, ('b2', *self.range_args[1:])), [])

    def test_budget_keeps_normal_expenses_within_book_and_period(self):
        self.nature()
        f = self.fixture
        f.h.expense('regular', spending_nature_id='nature')
        f.h.expense('outside-period', occurred_local_date='2026-11-01', spending_nature_id='nature')
        f.h.expense('other-book', book_id='b2', category_id='b2expense')
        f.h.expense('excluded', include_in_budget=0, spending_nature_id='nature')
        self.assert_budget(2800, [('nature', '2800')])


if __name__ == '__main__':
    unittest.main()
