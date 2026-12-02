"""V25 installment plan verification on in-memory SQLite; covers plan cases INST-01..08 (data layer)."""
import hashlib
from pathlib import Path
import re
import sqlite3
import unittest

from verify_account_details import statements
import verify_recurring

ROOT = Path(__file__).resolve().parents[2]


class InstallmentTests(unittest.TestCase):
    def setUp(self):
        fixture = verify_recurring.RecurringTests()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        self.db, self.h = fixture.db, fixture.h
        # RecurringTests.setUp already brings the schema to V24.
        for sql in statements('InstallmentSchema.ets'):
            self.db.execute(sql)

    def rows(self, sql, args=()):
        return self.db.execute(sql, args).fetchall()

    def one(self, sql, args=()):
        return self.db.execute(sql, args).fetchone()

    def fails(self, pattern, sql, args=()):
        with self.assertRaisesRegex(sqlite3.IntegrityError, pattern):
            self.db.execute(sql, args)

    def seal(self):
        self.db.execute('INSERT INTO installment_check(id) VALUES(1)')

    # -- fixtures ------------------------------------------------------------------

    def card_expense(self, id='card1', amount=150000, account='credit', currency='CNY',
                     book='b1', category='b1expense'):
        self.h.tx(id, book_id=book, kind='expense', category_id=category, currency_id=currency,
                  gross_minor=amount, paid_minor=amount, book_currency_id=currency, book_minor=amount)
        self.h.move(id + 'm', tx=id, account=account, currency=currency, delta=-amount, leg='expense')
        self.h.post(id)

    def repayment(self, id='rep1', amount=150000, account='credit', source='cash', currency='CNY',
                  book='b1', purpose='credit_repayment', fee=0, fee_in_budget=1):
        self.h.tx(id, book_id=book, kind='transfer', category_id=None, currency_id=currency,
                  gross_minor=amount, paid_minor=amount, book_currency_id=currency, book_minor=amount,
                  include_in_budget=0)
        self.h.put('fx_transfer_details', transaction_id=id, purpose=purpose, currency_id=currency,
                   to_currency_id=currency, from_account_id=source, to_account_id=account,
                   principal_minor=amount, out_minor=amount + fee, in_minor=amount, fee_minor=fee,
                   book_fee_minor=fee, fee_in_budget=fee_in_budget)
        self.h.move(id + 'o', tx=id, account=source, currency=currency, delta=-(amount + fee), leg='transfer_out')
        self.h.move(id + 'i', tx=id, account=account, currency=currency, delta=amount, leg='transfer_in')
        self.h.post(id)

    def plan(self, id='p1', source='card1', account='credit', currency='CNY', book='b1',
             principal=150000, periods=3, first_due='2026-12-10', **overrides):
        v = dict(id=id, book_id=book, source_transaction_id=source, account_id=account,
                 currency_id=currency, principal_minor=principal, total_periods=periods,
                 first_due_local_date=first_due, fee_mode='none', created_at_ms=1, updated_at_ms=1)
        v.update(overrides)
        self.h.put('installment_plans', **v)

    def period(self, id='q1', plan='p1', index=1, due='2026-12-10', principal=50000, fee=0,
               book='b1', **overrides):
        v = dict(id=id, plan_id=plan, book_id=book, period_index=index, due_local_date=due,
                 principal_minor=principal, planned_fee_minor=fee, created_at_ms=1, updated_at_ms=1)
        v.update(overrides)
        self.h.put('installment_periods', **v)

    def alloc(self, id='a1', plan='p1', period='q1', repayment='rep1', amount=50000,
              operation='op1', book='b1', **overrides):
        v = dict(id=id, plan_id=plan, period_id=period, book_id=book,
                 repayment_transaction_id=repayment, allocated_principal_minor=amount,
                 operation_id=operation, created_at_ms=1)
        v.update(overrides)
        self.h.put('installment_payment_allocations', **v)

    def built_plan(self, id='p1', source='card1', principal=150000, slices=None, first_due='2026-12-10',
                   fee_mode='none', fee=0, account='credit', currency='CNY'):
        """Card expense + plan + exact periods; slices default to an even split."""
        self.card_expense(source, principal, account=account, currency=currency)
        count = len(slices) if slices else 3
        self.plan(id, source=source, principal=principal, periods=count, first_due=first_due,
                  fee_mode=fee_mode, fee_minor=fee if fee_mode in ('per_period', 'one_time') else None,
                  account=account, currency=currency)
        if slices is None:
            base, rest = divmod(principal, count)
            slices = [base + (1 if i < rest else 0) for i in range(count)]
        import datetime
        start = datetime.date.fromisoformat(first_due)
        for i, slice_principal in enumerate(slices):
            self.period(id + 'q%d' % (i + 1), plan=id, index=i + 1,
                        due=(start + datetime.timedelta(days=30 * i)).isoformat(),
                        principal=slice_principal, fee=fee if fee_mode == 'per_period' else 0)
        self.seal()

    # -- generation seal -------------------------------------------------------------

    def test_generated_sql_matches_reviewed_source(self):
        source = (ROOT / 'docs/database/schema-v25-installments.sql').read_bytes()
        generated = (ROOT / 'entry/src/main/ets/data/rdb/InstallmentSchema.ets').read_text()
        checksum = re.search(r'INSTALLMENT_SCHEMA_SHA256: string = "([a-f0-9]+)"', generated).group(1)
        self.assertEqual(hashlib.sha256(source).hexdigest(), checksum)

    def plan_fails(self, pattern, **kwargs):
        with self.assertRaisesRegex(sqlite3.IntegrityError, pattern):
            self.plan(**kwargs)

    def test_plans_by_account_sql_resolves_subquery_columns(self):
        """Regression: plansByAccount 的外层 ORDER BY 必须能解析 planColumns 生成的子查询列。"""
        from verify_account_statement import ts_string_value
        self.built_plan('p1', source='card1')
        text = (ROOT / 'entry/src/main/ets/data/rdb/RdbInstallmentPlans.ets').read_text()
        columns = ts_string_value(re.search(
            r'private static planColumns\(\): string \{\s*return (.*?);\n  \}', text, re.S).group(1), {})
        method = re.search(r'static async plansByAccount\(.*?\n  \}', text, re.S).group(0)
        call = re.search(r'db\.querySql\((.*?), \[accountId\]\);', method, re.S).group(1)
        sql = ts_string_value(call.replace('RdbInstallmentPlans.planColumns()', 'PLAN_COLUMNS'),
                              {'PLAN_COLUMNS': columns})
        self.assertTrue(sql.startswith('SELECT t.*,'))
        self.assertEqual(1, sql.count('?'))
        rows = self.db.execute(sql, ('credit',)).fetchall()
        self.assertEqual(1, len(rows))
        row = rows[0]
        self.assertEqual('p1', row[0])
        self.assertEqual('b1', row[1])
        self.assertEqual('card1', row[2])
        self.assertEqual('credit', row[3])
        self.assertEqual('active', row[22])
        self.assertEqual(self.one('SELECT name FROM books WHERE id=?', ('b1',))[0], row[24])
        self.assertEqual(0, row[25])

    # -- plan insert guards -----------------------------------------------------------

    def test_plan_requires_live_book(self):
        self.card_expense()
        self.plan_fails('INSTALLMENT_PLAN_BOOK_MISSING', book='nope')

    def test_plan_source_must_be_posted_applied_expense(self):
        self.h.tx('draft1')
        self.plan_fails('INSTALLMENT_SOURCE_INVALID', source='draft1')
        self.h.batch()
        self.h.imported('imp1', mode='preserve')
        self.plan_fails('INSTALLMENT_SOURCE_INVALID', source='imp1')
        self.h.tx('inc1', kind='income', category_id='b1income', include_in_budget=0,
                  paid_minor=2800, book_minor=2800)
        self.h.post('inc1')
        self.plan_fails('INSTALLMENT_SOURCE_INVALID', source='inc1')

    def test_plan_principal_cannot_exceed_source(self):
        self.card_expense(amount=150000)
        self.plan_fails('INSTALLMENT_PRINCIPAL_EXCEEDS_SOURCE', principal=150001)
        self.plan(principal=150000)

    def test_plan_requires_liability_account_with_card_movement(self):
        self.h.expense('cashpay', account='cash')
        self.fails('INSTALLMENT_PLAN_ACCOUNT_INVALID',
                   "INSERT INTO installment_plans (id,book_id,source_transaction_id,account_id,"
                   "currency_id,principal_minor,total_periods,first_due_local_date,fee_mode,"
                   "created_at_ms,updated_at_ms) VALUES ('px','b1','cashpay','cash','CNY',2800,3,"
                   "'2026-12-10','none',1,1)")
        self.plan_fails('INSTALLMENT_SOURCE_ACCOUNT_MISMATCH', source='cashpay', principal=2800)
        self.card_expense()
        self.plan()

    def test_plan_fee_mode_and_shape_checks(self):
        self.card_expense()
        self.fails('CHECK', "INSERT INTO installment_plans (id,book_id,source_transaction_id,account_id,"
                    "currency_id,principal_minor,total_periods,first_due_local_date,fee_mode,fee_minor,"
                    "created_at_ms,updated_at_ms) VALUES ('px','b1','card1','credit','CNY',150000,3,"
                    "'2026-12-10','none',500,1,1)")
        self.fails('CHECK', "INSERT INTO installment_plans (id,book_id,source_transaction_id,account_id,"
                    "currency_id,principal_minor,total_periods,first_due_local_date,fee_mode,"
                    "created_at_ms,updated_at_ms) VALUES ('px','b1','card1','credit','CNY',150000,3,"
                    "'2026-12-10','per_period',1,1)")
        self.fails('CHECK', "INSERT INTO installment_plans (id,book_id,source_transaction_id,account_id,"
                    "currency_id,principal_minor,total_periods,first_due_local_date,fee_mode,"
                    "created_at_ms,updated_at_ms) VALUES ('px','b1','card1','credit','CNY',150000,0,"
                    "'2026-12-10','none',1,1)")
        self.fails('CHECK', "INSERT INTO installment_plans (id,book_id,source_transaction_id,account_id,"
                    "currency_id,principal_minor,total_periods,first_due_local_date,fee_mode,"
                    "created_at_ms,updated_at_ms) VALUES ('px','b1','card1','credit','CNY',2,3,"
                    "'2026-12-10','none',1,1)")
        self.plan(fee_mode='per_period', fee_minor=500)

    def test_one_active_plan_per_source(self):
        self.card_expense()
        self.plan('p1')
        self.fails('UNIQUE constraint failed: installment_plans.source_transaction_id',
                   "INSERT INTO installment_plans (id,book_id,source_transaction_id,account_id,"
                   "currency_id,principal_minor,total_periods,first_due_local_date,fee_mode,"
                   "created_at_ms,updated_at_ms) VALUES ('p2','b1','card1','credit','CNY',150000,3,"
                   "'2026-12-10','none',1,1)")
        self.db.execute("UPDATE installment_plans SET status='closed',closed_at_ms=9 WHERE id='p1'")
        self.plan('p2')
        self.db.execute("UPDATE installment_plans SET deleted_at_ms=9 WHERE id='p2'")
        self.plan('p3')

    # -- plan update guards -----------------------------------------------------------

    def test_plan_identity_locked_but_schedule_editable(self):
        self.built_plan()
        self.db.execute("UPDATE installment_plans SET first_due_local_date='2027-01-10' WHERE id='p1'")
        self.db.execute("UPDATE installment_plans SET adjustment_note='银行调整' WHERE id='p1'")
        self.fails('INSTALLMENT_PLAN_IDENTITY_LOCKED',
                   "UPDATE installment_plans SET source_transaction_id='x' WHERE id='p1'")
        self.fails('INSTALLMENT_PLAN_IDENTITY_LOCKED',
                   "UPDATE installment_plans SET account_id='cash' WHERE id='p1'")
        self.fails('INSTALLMENT_PLAN_IDENTITY_LOCKED',
                   "UPDATE installment_plans SET currency_id='USD' WHERE id='p1'")

    def test_plan_soft_delete_flow(self):
        self.built_plan()
        self.fails('installment plan must be soft-deleted', "DELETE FROM installment_plans WHERE id='p1'")
        self.repayment('rep1', amount=50000)
        self.alloc(period='p1q1', amount=50000)
        self.fails('INSTALLMENT_PLAN_HAS_PAYMENTS',
                   "UPDATE installment_plans SET deleted_at_ms=9 WHERE id='p1'")
        self.db.execute("DELETE FROM installment_payment_allocations WHERE id='a1'")
        self.db.execute("UPDATE installment_plans SET deleted_at_ms=9 WHERE id='p1'")
        self.fails('INSTALLMENT_PLAN_DELETED',
                   "UPDATE installment_plans SET adjustment_note='x' WHERE id='p1'")

    # -- period guards ------------------------------------------------------------------

    def test_period_guards(self):
        self.built_plan()
        self.fails('INSTALLMENT_PERIOD_INDEX_EXCEEDED',
                   "INSERT INTO installment_periods (id,plan_id,book_id,period_index,due_local_date,"
                   "principal_minor,created_at_ms,updated_at_ms) VALUES ('qx','p1','b1',4,"
                   "'2027-03-10',50000,1,1)")
        self.fails('UNIQUE', "INSERT INTO installment_periods (id,plan_id,book_id,period_index,"
                   "due_local_date,principal_minor,created_at_ms,updated_at_ms) VALUES "
                   "('qx','p1','b1',1,'2027-03-10',50000,1,1)")
        self.db.execute("UPDATE installment_periods SET due_local_date='2026-12-25' WHERE id='p1q1'")
        self.fails('INSTALLMENT_PERIOD_IDENTITY_LOCKED',
                   "UPDATE installment_periods SET period_index=2 WHERE id='p1q1'")
        self.repayment('rep1', amount=50000)
        self.alloc(period='p1q1', amount=50000)
        self.fails('INSTALLMENT_PERIOD_BELOW_ALLOCATED',
                   "UPDATE installment_periods SET principal_minor=49999 WHERE id='p1q1'")
        self.db.execute("DELETE FROM installment_payment_allocations WHERE id='a1'")
        self.db.execute("UPDATE installment_plans SET deleted_at_ms=9 WHERE id='p1'")
        self.fails('INSTALLMENT_PERIOD_PLAN_MISSING',
                   "INSERT INTO installment_periods (id,plan_id,book_id,period_index,due_local_date,"
                   "principal_minor,created_at_ms,updated_at_ms) VALUES ('qx','p1','b1',2,"
                   "'2027-01-09',50000,1,1)")

    def test_period_delete_only_unallocated(self):
        self.built_plan()
        self.db.execute("DELETE FROM installment_periods WHERE id='p1q3'")
        self.repayment('rep1', amount=50000)
        self.alloc(period='p1q1', amount=50000)
        self.fails('allocated installment period must be kept',
                   "DELETE FROM installment_periods WHERE id='p1q1'")
        self.db.execute("DELETE FROM installment_periods WHERE id='p1q2'")

    # -- allocation guards ----------------------------------------------------------------

    def test_allocation_guards(self):
        self.built_plan('p1', source='card1')
        self.built_plan('p2', source='card2', principal=50000, first_due='2026-12-11')
        self.h.tx('draft1', kind='transfer', category_id=None, include_in_budget=0,
                  gross_minor=50000, paid_minor=50000, book_minor=50000)
        self.repayment('rep1', amount=50000)
        self.repayment('rep2', amount=50000, account='bank', source='cash', purpose='transfer')
        self.fails('INSTALLMENT_ALLOCATION_PERIOD_MISMATCH', 'INSERT INTO installment_payment_allocations'
                    " (id,plan_id,period_id,book_id,repayment_transaction_id,allocated_principal_minor,"
                    "operation_id,created_at_ms) VALUES ('ax','p1','p2q1','b1','rep1',50000,'opx',1)")
        self.fails('INSTALLMENT_REPAYMENT_INVALID', 'INSERT INTO installment_payment_allocations'
                    " (id,plan_id,period_id,book_id,repayment_transaction_id,allocated_principal_minor,"
                    "operation_id,created_at_ms) VALUES ('ax','p1','p1q1','b1','draft1',50000,'opx',1)")
        self.fails('INSTALLMENT_REPAYMENT_ACCOUNT_MISMATCH', 'INSERT INTO installment_payment_allocations'
                    " (id,plan_id,period_id,book_id,repayment_transaction_id,allocated_principal_minor,"
                    "operation_id,created_at_ms) VALUES ('ax','p1','p1q1','b1','rep2',50000,'opx',1)")
        self.db.execute("UPDATE installment_plans SET status='closed',closed_at_ms=9 WHERE id='p2'")
        self.fails('INSTALLMENT_ALLOCATION_PLAN_UNAVAILABLE', 'INSERT INTO installment_payment_allocations'
                    " (id,plan_id,period_id,book_id,repayment_transaction_id,allocated_principal_minor,"
                    "operation_id,created_at_ms) VALUES ('ax','p2','p2q1','b1','rep1',50000,'opx',1)")
        self.alloc('a1', period='p1q1', amount=45000, operation='op1')
        self.fails('INSTALLMENT_PERIOD_EXCEEDED', "INSERT INTO installment_payment_allocations "
                    "(id,plan_id,period_id,book_id,repayment_transaction_id,allocated_principal_minor,"
                    "operation_id,created_at_ms) VALUES ('ax','p1','p1q1','b1','rep1',5001,'opx',1)")
        self.fails('UNIQUE', "INSERT INTO installment_payment_allocations "
                    "(id,plan_id,period_id,book_id,repayment_transaction_id,allocated_principal_minor,"
                    "operation_id,created_at_ms) VALUES ('ax2','p1','p1q2','b1','rep1',5000,'op1',1)")
        self.fails('INSTALLMENT_ALLOCATION_IMMUTABLE',
                   "UPDATE installment_payment_allocations SET allocated_principal_minor=40000 WHERE id='a1'")

    def test_allocation_delete_while_active_but_not_after_close(self):
        self.built_plan()
        self.repayment('rep1', amount=50000)
        self.alloc('a1', period='p1q1', amount=50000)
        self.db.execute("DELETE FROM installment_payment_allocations WHERE id='a1'")
        self.alloc('a2', period='p1q1', amount=50000, operation='op2')
        self.db.execute("UPDATE installment_plans SET status='closed',closed_at_ms=9 WHERE id='p1'")
        self.fails('closed installment plan keeps its allocation history',
                   "DELETE FROM installment_payment_allocations WHERE id='a2'")

    # -- INST acceptance (data layer) ---------------------------------------------------

    def test_inst01_repayment_spans_plans_with_remainder(self):
        """INST-01: ¥1,500 还款跨 A¥900+B¥500+C¥300，剩 ¥100 再分 ¥101 被拒绝。"""
        self.card_expense('cardA', 90000)
        self.card_expense('cardB', 50000)
        self.card_expense('cardC', 30000)
        self.plan('pA', source='cardA', principal=90000, periods=2)
        self.period('pAq1', plan='pA', index=1, principal=45000)
        self.period('pAq2', plan='pA', index=2, due='2027-01-09', principal=45000)
        self.plan('pB', source='cardB', principal=50000, periods=1)
        self.period('pBq1', plan='pB', index=1, principal=50000)
        self.plan('pC', source='cardC', principal=30000, periods=1)
        self.period('pCq1', plan='pC', index=1, principal=30000)
        self.seal()
        self.repayment('rep1', amount=150000)
        self.alloc('aA1', plan='pA', period='pAq1', repayment='rep1', amount=45000, operation='opA1')
        self.alloc('aA2', plan='pA', period='pAq2', repayment='rep1', amount=45000, operation='opA2')
        self.alloc('aB', plan='pB', period='pBq1', repayment='rep1', amount=50000, operation='opB')
        self.assertEqual((140000, 10000),
                         self.one("SELECT SUM(allocated_principal_minor),"
                                  "150000-SUM(allocated_principal_minor) FROM installment_payment_allocations"))
        # The remaining ¥100 of the repayment cannot cover a ¥101 slice.
        self.fails('INSTALLMENT_REPAYMENT_EXCEEDED', "INSERT INTO installment_payment_allocations "
                   "(id,plan_id,period_id,book_id,repayment_transaction_id,allocated_principal_minor,"
                   "operation_id,created_at_ms) VALUES ('ax','pC','pCq1','b1','rep1',10100,'opx',1)")
        # The exact ¥100 remainder may fund plan C's open slice.
        self.alloc('ax', plan='pC', period='pCq1', repayment='rep1', amount=10000, operation='opx')
        self.fails('INSTALLMENT_REPAYMENT_EXCEEDED', "INSERT INTO installment_payment_allocations "
                   "(id,plan_id,period_id,book_id,repayment_transaction_id,allocated_principal_minor,"
                   "operation_id,created_at_ms) VALUES ('ay','pC','pCq1','b1','rep1',1,'opy',1)")

    def test_inst01_six_thousand_in_six_periods_first_repayment(self):
        """INST-01 计划用例：¥6,000 分 6 期，首次还款本金 ¥1,000。"""
        before = {name: self.h.balance(name) for name in ('cash', 'credit')}
        self.built_plan(principal=600000, slices=[100000] * 6)
        # 买入时支出与预算各计一次 ¥6,000，信用卡负债即 ¥6,000。
        self.assertEqual(before['credit'] - 600000, self.h.balance('credit'))
        self.assertEqual([(600000,)], self.rows(
            "SELECT amount_minor FROM v_budget_expense_flows WHERE id='card1'"))
        self.assertEqual((600000, 0), self.one(
            "SELECT expense_minor,income_minor FROM v_book_totals WHERE book_id='b1' AND book_currency_id='CNY'"))
        self.assertEqual((0, 600000, 6, 0, 'active'), self.one(
            "SELECT allocated_minor,remaining_minor,period_count,paid_period_count,plan_state "
            "FROM v_installment_plans WHERE id='p1'"))
        # 首期还本金 ¥1,000：负债降 ¥1,000，剩余本金 ¥5,000，期间支出不重复增加。
        self.repayment('rep1', amount=100000)
        self.alloc('a1', period='p1q1', repayment='rep1', amount=100000, operation='op1')
        self.assertEqual(before['credit'] - 600000 + 100000, self.h.balance('credit'))
        self.assertEqual(before['cash'] - 100000, self.h.balance('cash'))
        self.assertEqual((100000, 500000, 1, '2027-01-09', 'active'), self.one(
            "SELECT allocated_minor,remaining_minor,paid_period_count,next_due_local_date,plan_state "
            "FROM v_installment_plans WHERE id='p1'"))
        self.assertEqual([], self.rows(
            "SELECT 1 FROM v_budget_expense_flows WHERE id='rep1' AND amount_minor<>0"))
        self.assertEqual((600000, 0), self.one(
            "SELECT expense_minor,income_minor FROM v_book_totals WHERE book_id='b1' AND book_currency_id='CNY'"))
        self.assertEqual([], self.rows('PRAGMA foreign_key_check'))

    def test_inst02_remainder_distribution_seals(self):
        """INST-02: ¥100 分 3 期，尾差 33.34/33.33/33.33 精确凑整。"""
        self.built_plan(principal=10000, slices=[3334, 3333, 3333])
        self.seal()
        self.assertEqual(10000, self.one("SELECT SUM(principal_minor) FROM installment_periods")[0])

    def test_inst03_zero_and_three_decimal_currencies(self):
        """INST-03: JPY（0 位）与 KWD（3 位）小数币种按最小单位记账，账本本位币独立。"""
        self.h.put('books', id='b3', name='b3', base_currency_id='JPY', timezone='Asia/Tokyo',
                   created_at_ms=1, updated_at_ms=1)
        self.h.category('b3expense', book='b3', kind='expense')
        self.h.put('accounts', id='jpy', name='jpy', kind='liability', currency_id='JPY',
                   created_at_ms=1, updated_at_ms=1)
        self.h.put('accounts', id='jpycash', name='jpycash', kind='asset', currency_id='JPY',
                   created_at_ms=1, updated_at_ms=1)
        self.card_expense('jcard', 15000, account='jpy', currency='JPY', book='b3', category='b3expense')
        self.plan('pj', source='jcard', account='jpy', currency='JPY', book='b3', principal=15000,
                  periods=3, first_due='2026-12-25')
        self.period('pjq1', plan='pj', book='b3', index=1, due='2026-12-25', principal=5000)
        self.period('pjq2', plan='pj', book='b3', index=2, due='2027-01-25', principal=5000)
        self.period('pjq3', plan='pj', book='b3', index=3, due='2027-02-25', principal=5000)
        self.seal()
        self.repayment('jrep', amount=5000, account='jpy', source='jpycash', currency='JPY', book='b3')
        self.alloc('ja1', plan='pj', period='pjq1', book='b3', repayment='jrep', amount=5000,
                   operation='jop1')
        self.assertEqual('active',
                         self.one("SELECT plan_state FROM v_installment_plans WHERE id='pj'")[0])
        self.h.put('books', id='b4', name='b4', base_currency_id='KWD', timezone='Asia/Kuwait',
                   created_at_ms=1, updated_at_ms=1)
        self.h.category('b4expense', book='b4', kind='expense')
        self.h.put('accounts', id='kwd', name='kwd', kind='liability', currency_id='KWD',
                   created_at_ms=1, updated_at_ms=1)
        self.card_expense('kcard', 15000, account='kwd', currency='KWD', book='b4', category='b4expense')
        self.plan('pk', source='kcard', account='kwd', currency='KWD', book='b4', principal=15000,
                  periods=3, first_due='2026-12-25')
        self.period('pkq1', plan='pk', book='b4', index=1, due='2026-12-25', principal=5000)
        self.period('pkq2', plan='pk', book='b4', index=2, due='2027-01-25', principal=5000)
        self.period('pkq3', plan='pk', book='b4', index=3, due='2027-02-25', principal=5000)
        self.seal()

    def test_inst04_source_and_repayment_locked(self):
        """INST-04: 已关联的分期来源消费与还款交易不可删除、不可转草稿。"""
        self.built_plan()
        self.repayment('rep1', amount=50000)
        self.alloc(period='p1q1', amount=50000)
        self.fails('INSTALLMENT_SOURCE_LOCKED', "UPDATE transactions SET deleted_at_ms=9 WHERE id='card1'")
        self.fails('INSTALLMENT_SOURCE_LOCKED',
                   "UPDATE transactions SET posting_state='draft' WHERE id='card1'")
        self.fails('INSTALLMENT_REPAYMENT_LOCKED', "UPDATE transactions SET deleted_at_ms=9 WHERE id='rep1'")
        self.fails('INSTALLMENT_REPAYMENT_LOCKED',
                    "UPDATE transactions SET posting_state='draft' WHERE id='rep1'")

    def test_inst04_fee_charged_once_and_budget_follows_setting(self):
        """INST-04 计划用例：本期还本金 ¥1,000 另付手续费 ¥20，手续费只计一次支出、按设置计预算。"""
        self.built_plan(principal=600000, slices=[100000] * 6)
        before = {name: self.h.balance(name) for name in ('cash', 'credit')}
        self.repayment('rep1', amount=100000, fee=2000)
        self.alloc('a1', period='p1q1', repayment='rep1', amount=100000, operation='op1')
        # 信用卡收到本金 ¥1,000，付款账户按实际扣款 ¥1,020。
        self.assertEqual(before['credit'] + 100000, self.h.balance('credit'))
        self.assertEqual(before['cash'] - 102000, self.h.balance('cash'))
        # 手续费只计一次支出并计入预算；本金是转账，不进支出。
        self.assertEqual([(2000,)], self.rows(
            "SELECT amount_minor FROM v_budget_expense_flows WHERE id='rep1' AND amount_minor<>0"))
        self.assertEqual((602000, 0), self.one(
            "SELECT expense_minor,income_minor FROM v_book_totals WHERE book_id='b1' AND book_currency_id='CNY'"))
        # 用户设置手续费不计预算：支出仍计一次，预算不含手续费。
        self.repayment('rep2', amount=100000, fee=2000, fee_in_budget=0)
        self.alloc('a2', plan='p1', period='p1q2', repayment='rep2', amount=100000, operation='op2')
        self.assertEqual([], self.rows(
            "SELECT 1 FROM v_budget_expense_flows WHERE id='rep2' AND amount_minor<>0"))
        self.assertEqual((604000, 0), self.one(
            "SELECT expense_minor,income_minor FROM v_book_totals WHERE book_id='b1' AND book_currency_id='CNY'"))
        self.assertEqual((200000, 400000, 2, '2027-02-08', 'active'), self.one(
            "SELECT allocated_minor,remaining_minor,paid_period_count,next_due_local_date,plan_state "
            "FROM v_installment_plans WHERE id='p1'"))
        self.assertEqual([], self.rows('PRAGMA foreign_key_check'))

    def test_inst05_cross_book_allocation_rejected(self):
        """INST-05: b2 的还款不能关联 b1 的分期计划。"""
        self.built_plan()
        self.repayment('rep2', amount=50000, book='b2')
        self.fails('INSTALLMENT_REPAYMENT_INVALID', "INSERT INTO installment_payment_allocations "
                   "(id,plan_id,period_id,book_id,repayment_transaction_id,allocated_principal_minor,"
                   "operation_id,created_at_ms) VALUES ('ax','p1','p1q1','b1','rep2',50000,'opx',1)")
        self.fails('INSTALLMENT_ALLOCATION_PLAN_UNAVAILABLE', "INSERT INTO installment_payment_allocations "
                   "(id,plan_id,period_id,book_id,repayment_transaction_id,allocated_principal_minor,"
                   "operation_id,created_at_ms) VALUES ('ax','p1','p1q1','b2','rep2',50000,'opx',1)")

    def test_early_settlement_applies_real_repayment_to_every_open_period(self):
        self.built_plan()
        self.repayment('partial', amount=50000)
        self.alloc('first', period='p1q1', repayment='partial', amount=50000)
        self.repayment('too-small', amount=99999)
        self.repayment('full', amount=100000, fee=2000)
        balance_sql = 'SELECT account_id,balance_minor FROM v_account_balances ORDER BY account_id'
        balances = self.rows(balance_sql)
        self.db.execute('BEGIN')
        self.alloc('second', period='p1q2', repayment='too-small', amount=50000, operation='settle-0')
        with self.assertRaises(sqlite3.IntegrityError):
            self.alloc('third', period='p1q3', repayment='too-small', amount=50000, operation='settle-1')
        self.db.execute('ROLLBACK')
        self.assertEqual(('active', 100000, 3, 1), self.one(
            "SELECT plan_state,remaining_minor,period_count,paid_period_count FROM v_installment_plans WHERE id='p1'"))
        self.assertEqual(balances, self.rows(balance_sql))
        self.db.execute('BEGIN')
        self.alloc('second', period='p1q2', repayment='full', amount=50000, operation='settle-0')
        self.alloc('third', period='p1q3', repayment='full', amount=50000, operation='settle-1')
        self.seal()
        self.db.execute('COMMIT')
        self.assertEqual(('settled', 0, 3, 3), self.one(
            "SELECT plan_state,remaining_minor,period_count,paid_period_count FROM v_installment_plans WHERE id='p1'"))
        self.assertEqual(balances, self.rows(balance_sql))
        self.assertEqual((2000, 100000), self.one(
            "SELECT fee_minor,in_minor FROM v_transfer_details WHERE transaction_id='full'"))

    def test_inst06_early_settlement_closes_and_keeps_history(self):
        """INST-06/07/08: 提前结清关闭计划，未分配期次清理，已还历史保留。"""
        self.built_plan()
        self.repayment('rep1', amount=50000)
        self.alloc('a1', period='p1q1', amount=50000)
        self.fails('CHECK', "UPDATE installment_plans SET status='closed' WHERE id='p1'")
        self.db.execute("UPDATE installment_plans SET status='closed',closed_at_ms=9 WHERE id='p1'")
        self.db.execute("DELETE FROM installment_periods WHERE id='p1q2'")
        self.db.execute("DELETE FROM installment_periods WHERE id='p1q3'")
        self.fails('allocated installment period must be kept',
                   "DELETE FROM installment_periods WHERE id='p1q1'")
        self.fails('closed installment plan keeps its allocation history',
                   "DELETE FROM installment_payment_allocations WHERE id='a1'")
        self.fails('INSTALLMENT_PLAN_CLOSED',
                   "UPDATE installment_plans SET principal_minor=140000 WHERE id='p1'")
        self.fails('INSTALLMENT_PLAN_CLOSED',
                   "UPDATE installment_plans SET status='active',closed_at_ms=NULL WHERE id='p1'")
        self.fails('INSTALLMENT_PLAN_CLOSED', "INSERT INTO installment_periods (id,plan_id,book_id,"
                   "period_index,due_local_date,principal_minor,created_at_ms,updated_at_ms) "
                   "VALUES ('qx','p1','b1',2,'2027-01-09',50000,1,1)")
        self.fails('INSTALLMENT_ALLOCATION_PLAN_UNAVAILABLE', "INSERT INTO installment_payment_allocations "
                   "(id,plan_id,period_id,book_id,repayment_transaction_id,allocated_principal_minor,"
                   "operation_id,created_at_ms) VALUES ('ax','p1','p1q1','b1','rep1',1,'opx',1)")
        self.fails('INSTALLMENT_REPAYMENT_LOCKED', "UPDATE transactions SET deleted_at_ms=9 WHERE id='rep1'")
        # Closing releases the source purchase.
        self.db.execute("UPDATE transactions SET deleted_at_ms=9 WHERE id='card1'")

    # -- views ---------------------------------------------------------------------------

    def test_plan_views_states(self):
        self.built_plan(fee_mode='per_period', fee=500)
        row = self.one("SELECT allocated_minor,remaining_minor,period_count,paid_period_count,"
                       "next_due_local_date,planned_fee_total_minor,plan_state,fee_minor "
                       "FROM v_installment_plans WHERE id='p1'")
        self.assertEqual((0, 150000, 3, 0, '2026-12-10', 1500, 'active', 500), row)
        self.repayment('rep1', amount=100000)
        self.alloc('a1', period='p1q1', amount=50000, operation='op1')
        self.alloc('a2', period='p1q2', repayment='rep1', amount=50000, operation='op2')
        row = self.one("SELECT allocated_minor,remaining_minor,paid_period_count,next_due_local_date,"
                       "plan_state FROM v_installment_plans WHERE id='p1'")
        self.assertEqual((100000, 50000, 2, '2027-02-08', 'active'), row)
        self.repayment('rep2', amount=50000)
        self.alloc('a3', period='p1q3', repayment='rep2', amount=50000, operation='op3')
        row = self.one("SELECT remaining_minor,paid_period_count,next_due_local_date,plan_state "
                       "FROM v_installment_plans WHERE id='p1'")
        self.assertEqual((0, 3, None, 'settled'), row)
        self.db.execute("UPDATE installment_plans SET status='closed',closed_at_ms=9 WHERE id='p1'")
        self.assertEqual('closed', self.one("SELECT plan_state FROM v_installment_plans WHERE id='p1'")[0])
        joined = self.one("SELECT period_index,period_principal_minor,allocated_minor,remaining_minor,"
                          "plan_fee_minor FROM v_installment_periods WHERE period_id='p1q1'")
        self.assertEqual((1, 50000, 50000, 0, 500), joined)
        alloc_row = self.one("SELECT allocation_id,repayment_occurred_at_ms,repayment_note,period_index "
                             "FROM v_installment_allocations WHERE allocation_id='a3'")
        self.assertEqual(('a3', 1790830800000, '', 3), alloc_row)

    # -- installment seal -----------------------------------------------------------------

    def test_seal_requires_exact_period_rebuild(self):
        self.card_expense()
        self.plan(periods=3)
        self.period('q1', index=1, principal=50000)
        self.fails('INSTALLMENT_PERIOD_COUNT_MISMATCH', 'INSERT INTO installment_check(id) VALUES(1)')
        self.period('q2', index=2, due='2027-01-09', principal=50000)
        self.period('q3', index=3, due='2027-02-08', principal=49999)
        self.fails('INSTALLMENT_PRINCIPAL_MISMATCH', 'INSERT INTO installment_check(id) VALUES(1)')
        self.db.execute("UPDATE installment_periods SET principal_minor=50000 WHERE id='q3'")
        self.seal()

    # -- book deletion ----------------------------------------------------------------------

    def test_book_deletion_clears_installment_layers(self):
        self.built_plan()
        self.repayment('rep1', amount=50000)
        self.alloc(period='p1q1', amount=50000)
        self.db.execute("UPDATE books SET archived_at_ms=3 WHERE id='b1'")
        revision = self.one('SELECT revision FROM books WHERE id=?', ('b1',))[0]
        self.db.execute('INSERT INTO book_deletion_context VALUES(1,?,?,?,?)',
                        ('b1', revision, 'test-installment-backup.xqbackup', 99))
        before = dict(self.rows('SELECT account_id,balance_minor FROM v_account_balances'))
        sums = {}
        for account, delta in self.db.execute(
            'SELECT m.account_id,m.delta_minor FROM v_effective_movements m '
            'WHERE m.transaction_id IN (SELECT id FROM transactions WHERE book_id=?)', ('b1',)):
            sums[account] = sums.get(account, 0) + delta
        for account, currency in self.rows('SELECT id,currency_id FROM accounts'):
            self.db.execute('INSERT INTO book_deletion_balances VALUES(?,?,?,?,?)',
                            (account, currency, before[account], sums.get(account, 0), 'carry-' + account))
        self.db.execute('BEGIN')
        self.db.execute("DELETE FROM books WHERE id='b1'")
        self.db.execute('COMMIT')
        self.assertEqual([], self.rows('PRAGMA foreign_key_check'))
        for table in ['installment_plans', 'installment_periods', 'installment_payment_allocations']:
            self.assertEqual(0, self.one('SELECT COUNT(*) FROM ' + table + " WHERE book_id='b1'")[0],
                             table + ' still has b1 rows')
        for table in ['book_deletion_context', 'book_deletion_balances']:
            self.assertEqual(0, self.one('SELECT COUNT(*) FROM ' + table)[0])
        # b2 plans can still be created after the deletion pass.
        self.card_expense('card2', 50000, book='b2', category='b2expense')
        self.plan('p2', source='card2', book='b2', principal=50000, periods=1)


if __name__ == '__main__':
    unittest.main()
