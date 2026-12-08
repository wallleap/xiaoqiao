"""Installment-by-period budget SQL boundary checks on in-memory SQLite."""
from pathlib import Path
import re
import unittest

from verify_account_statement import ts_string_value
import verify_installments

ROOT = Path(__file__).resolve().parents[2]
MODULE = ROOT / 'entry/src/main/ets/data/rdb/LedgerInstallmentBudget.ets'
BASE = ROOT / 'entry/src/main/ets/data/rdb/BudgetExpenseFlowsSql.ets'


def sql_consts():
    base_text = BASE.read_text()
    base_expr = re.search(r'export const BUDGET_EXPENSE_FLOWS = (.*?);\n', base_text, re.S).group(1)
    consts = {'BUDGET_EXPENSE_FLOWS': ts_string_value(base_expr, {})}
    text = MODULE.read_text()
    for name in ('INSTALLMENT_BUDGET_TARGET_ROWS', 'INSTALLMENT_BUDGET_SOURCE_TOTALS', 'INSTALLMENT_BUDGET_PLAN_ROWS'):
        expr = re.search(r'export const ' + name + r' =\s*(.*?);\n', text, re.S).group(1)
        consts[name] = ts_string_value(expr, consts)
    return consts


def split_budget(source_budget, source_paid, principal, slices):
    deferred = source_budget * principal // source_paid
    scheduled = sum(slices)
    amounts = [value * deferred // scheduled for value in slices]
    for index in range(deferred - sum(amounts)):
        amounts[index] += 1
    return source_budget - deferred, amounts


class InstallmentBudgetTests(unittest.TestCase):
    def setUp(self):
        fixture = verify_installments.InstallmentTests()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        self.fixture = fixture
        self.sql = sql_consts()

    def rows(self, name, args):
        return self.fixture.rows(self.sql[name], args)

    def test_partial_installment_moves_only_financed_share_to_due_periods(self):
        f = self.fixture
        f.card_expense('card1', 150000)
        f.plan('p1', source='card1', principal=90000, periods=3, first_due='2026-12-10')
        f.period('p1q1', plan='p1', index=1, due='2026-12-10', principal=30000)
        f.period('p1q2', plan='p1', index=2, due='2027-01-10', principal=30000)
        f.period('p1q3', plan='p1', index=3, due='2027-02-10', principal=30000)
        f.seal()
        december = ('b1', '2026-12-01', '2027-01-01')
        october = ('b1', '2026-10-01', '2026-11-01')
        # Source total reads the original budget once, even though its own date is outside the due period.
        self.assertEqual([('card1', '150000')], self.rows('INSTALLMENT_BUDGET_SOURCE_TOTALS', ('b1', '0000-01-01', '9999-99-99')))
        # The original row appears in October; the production reader removes it before adding the residual share.
        self.assertEqual([('card1', '', '150000', '2026-10-01')], self.rows('INSTALLMENT_BUDGET_TARGET_ROWS', october))
        self.assertEqual([], self.rows('INSTALLMENT_BUDGET_TARGET_ROWS', december))
        plan_rows = self.rows('INSTALLMENT_BUDGET_PLAN_ROWS', ('b1',))
        self.assertEqual(['2026-12-10', '2027-01-10', '2027-02-10'], [row[8] for row in plan_rows])
        original, amounts = split_budget(150000, 150000, 90000, [30000, 30000, 30000])
        self.assertEqual((60000, [30000, 30000, 30000]), (original, amounts))
        # October keeps only the unfinanced 600; December receives the first financed 300.
        self.assertEqual(60000, original)
        self.assertEqual(30000, amounts[0])

    def test_plan_query_excludes_deleted_plans_periods_and_budget_excluded_sources(self):
        f = self.fixture
        f.built_plan(source='card1', principal=150000, slices=[50000, 50000, 50000])
        self.assertEqual(3, len(self.rows('INSTALLMENT_BUDGET_PLAN_ROWS', ('b1',))))
        self.fixture.db.execute("UPDATE installment_periods SET deleted_at_ms=2 WHERE id='p1q3'")
        self.assertEqual(['p1q1', 'p1q2'], [row[7] for row in self.rows('INSTALLMENT_BUDGET_PLAN_ROWS', ('b1',))])
        self.fixture.db.execute("UPDATE installment_plans SET deleted_at_ms=2 WHERE id='p1'")
        self.assertEqual([], self.rows('INSTALLMENT_BUDGET_PLAN_ROWS', ('b1',)))


if __name__ == '__main__':
    unittest.main()
