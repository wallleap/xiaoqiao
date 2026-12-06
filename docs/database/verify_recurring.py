"""V24 recurring rule verification on in-memory SQLite; covers plan cases RECURRENCE-01..08 (data layer)."""
import calendar
from pathlib import Path
import sqlite3
import unittest

from verify_expense_shares import ExpenseShareTests

ROOT = Path(__file__).resolve().parents[2]


def _next_month(year, month):
    return (year + 1, 1) if month == 12 else (year, month + 1)


def expand_monthly(anchor, count):
    """Reference monthly expansion: same day-of-month, shorter months collapse
    to the month end, the anchor day never moves (ArkTS expansion must match)."""
    year, month, day = (int(part) for part in anchor.split('-'))
    dates = [anchor]
    for _ in range(count - 1):
        year, month = _next_month(year, month)
        dates.append('%04d-%02d-%02d' % (year, month, min(day, calendar.monthrange(year, month)[1])))
    return dates


def expand_yearly(anchor, count):
    """Reference yearly expansion: Feb 29 anchors fall to Feb 28 in common years."""
    year, month, day = (int(part) for part in anchor.split('-'))
    dates = [anchor]
    for _ in range(count - 1):
        year += 1
        dates.append('%04d-%02d-%02d' % (year, month, min(day, calendar.monthrange(year, month)[1])))
    return dates


def expand_weekly(anchor, count):
    """Reference weekly expansion: fixed 7-day steps."""
    import datetime
    start = datetime.date.fromisoformat(anchor)
    return [(start + datetime.timedelta(days=7 * k)).isoformat() for k in range(count)]


class RecurringTests(unittest.TestCase):
    def setUp(self):
        fixture = ExpenseShareTests()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        self.db, self.h = fixture.db, fixture.h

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

    # -- schedule contract reference (RECURRENCE-01 / RECURRENCE-02) ------------

    def test_recurrence01_monthly_day31_collapses_to_month_end(self):
        common = expand_monthly('2026-01-31', 15)
        self.assertEqual(['2026-01-31', '2026-02-28', '2026-03-31', '2026-04-30', '2026-05-31',
                          '2026-06-30', '2026-07-31', '2026-08-31', '2026-09-30', '2026-10-31',
                          '2026-11-30', '2026-12-31', '2027-01-31', '2027-02-28', '2027-03-31'], common)
        leap = expand_monthly('2028-01-31', 3)
        self.assertEqual(['2028-01-31', '2028-02-29', '2028-03-31'], leap)

    def test_recurrence02_yearly_feb29_falls_to_feb_end_in_common_years(self):
        self.assertEqual(['2024-02-29', '2025-02-28', '2026-02-28', '2027-02-28', '2028-02-29'],
                         expand_yearly('2024-02-29', 5))

    def test_weekly_reference_steps(self):
        self.assertEqual(['2026-11-28', '2026-12-05', '2026-12-12'], expand_weekly('2026-11-28', 3))

    # -- rule guards ------------------------------------------------------------

    def test_rule_requires_live_book(self):
        self.fails('RECURRING_RULE_BOOK_MISSING',
                   "INSERT INTO recurring_rules (id,book_id,name,kind,currency_id,paid_minor,"
                   "book_currency_id,freq,anchor_local_date,timezone_id,created_at_ms,updated_at_ms)"
                   " VALUES ('rx','nope','x','expense','CNY',100,'CNY','monthly','2026-12-31','UTC',1,1)")

    def test_rule_category_must_match_kind_and_book(self):
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'RECURRING_RULE_CATEGORY_UNAVAILABLE'):
            self.rule('r2', category_id='b1income')
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'RECURRING_RULE_CATEGORY_UNAVAILABLE'):
            self.rule('r3', category_id='b2expense')
        self.rule('rok')

    def test_rule_merchant_snapshot_and_book_guard(self):
        for book in ('b1', 'b2'):
            self.h.put('merchants', id='shop-' + book, book_id=book, name='Shop', normalized_name='shop',
                       created_at_ms=1, updated_at_ms=1)
        self.rule('rm', merchant_id='shop-b1', merchant_name_snapshot='楼下便利店', address_text='一号路')
        self.assertEqual(('shop-b1', '楼下便利店', '一号路'), self.one(
            "SELECT merchant_id,merchant_name_snapshot,address_text FROM v_recurring_rule_overview WHERE id='rm'"))
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'MERCHANT_BOOK_MISMATCH'):
            self.rule('rx', merchant_id='shop-b2')
        self.fails('MERCHANT_BOOK_MISMATCH', "UPDATE recurring_rules SET merchant_id='shop-b2' WHERE id='rm'")
        for column, value in (('merchant_name_snapshot', ''), ('address_text', ''), ('address_text', 'a' * 201)):
            self.fails('CHECK', f"UPDATE recurring_rules SET {column}=? WHERE id='rm'", (value,))
        self.rule('rplain')
        self.assertEqual((None, None, None), self.one(
            "SELECT merchant_id,merchant_name_snapshot,address_text FROM recurring_rules WHERE id='rplain'"))

    def test_rule_transfer_requires_both_accounts(self):
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'RECURRING_RULE_TRANSFER_ACCOUNTS_REQUIRED'):
            self.rule(kind='transfer', category_id=None, counter_account_id=None)
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'CHECK'):
            self.rule(kind='transfer', category_id=None, counter_account_id='cash')
        self.rule(kind='transfer', category_id=None, counter_account_id='bank')

    def test_rule_same_currency_book_mismatch(self):
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'RECURRING_RULE_BOOK_MISMATCH'):
            self.rule(book_minor=240000)
        self.rule(id='rok', currency_id='USD', book_minor=None, account_id='usd')

    def test_rule_source_transaction_guard(self):
        self.h.tx('src2', kind='income', category_id='b1income', include_in_budget=0)
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'RECURRING_RULE_SOURCE_MISMATCH'):
            self.rule(source_transaction_id='src2')
        self.h.expense('src1')
        self.rule(source_transaction_id='src1')

    def test_rule_end_conditions(self):
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'CHECK'):
            self.rule(end_kind='until_date')
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'CHECK'):
            self.rule(end_kind='count')
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'RECURRING_RULE_END_BEFORE_ANCHOR'):
            self.rule(end_kind='until_date', end_local_date='2026-11-30')
        self.rule(id='rok', end_kind='until_date', end_local_date='2027-12-31')
        self.rule(id='rok2', end_kind='count', end_count=12)

    def test_rule_identity_locked_but_template_and_status_editable(self):
        self.rule('r1')
        self.db.execute("UPDATE recurring_rules SET paid_minor=300000,book_minor=300000 WHERE id='r1'")
        self.db.execute("UPDATE recurring_rules SET status='paused' WHERE id='r1'")
        self.db.execute("UPDATE recurring_rules SET note='水电燃气' WHERE id='r1'")
        self.fails('RECURRING_RULE_IDENTITY_LOCKED', "UPDATE recurring_rules SET kind='income' WHERE id='r1'")
        self.fails('RECURRING_RULE_IDENTITY_LOCKED', "UPDATE recurring_rules SET source_transaction_id='t' WHERE id='r1'")
        self.fails('RECURRING_RULE_BOOK_MISMATCH', "UPDATE recurring_rules SET paid_minor=310000 WHERE id='r1'")

    def test_rule_soft_delete_then_frozen(self):
        self.rule('r1')
        self.fails('recurring rule must be soft-deleted', "DELETE FROM recurring_rules WHERE id='r1'")
        self.db.execute("UPDATE recurring_rules SET deleted_at_ms=9 WHERE id='r1'")
        self.fails('RECURRING_RULE_DELETED', "UPDATE recurring_rules SET name='x' WHERE id='r1'")

    # -- rule tags ---------------------------------------------------------------

    def test_rule_tags_guards(self):
        self.rule('r1')
        self.h.put('tags', id='tg1', book_id='b1', name='fixed', name_key='fixed',
                   created_at_ms=1, updated_at_ms=1)
        self.db.execute("INSERT INTO recurring_rule_tags VALUES('r1','tg1','b1')")
        self.fails('UNIQUE', "INSERT INTO recurring_rule_tags VALUES('r1','tg1','b1')")
        self.fails('RECURRING_TAG_UNAVAILABLE', "INSERT INTO recurring_rule_tags VALUES('r1','tg2','b1')")
        self.fails('RECURRING_TAG_RULE_MISSING', "INSERT INTO recurring_rule_tags VALUES('rx','tg1','b1')")
        self.fails('RECURRING_TAG_IMMUTABLE', "UPDATE recurring_rule_tags SET tag_id='tg1' WHERE rule_id='r1'")
        self.db.execute("DELETE FROM recurring_rule_tags WHERE rule_id='r1'")

    # -- occurrences -------------------------------------------------------------

    def test_occurrence_idempotent_per_planned_date(self):
        self.rule('r1')
        self.occ('o1', date='2026-12-31')
        self.fails('UNIQUE', "INSERT INTO recurring_occurrences (id,rule_id,book_id,scheduled_local_date,"
                   "status,created_at_ms,updated_at_ms) VALUES ('o2','r1','b1','2026-12-31','pending',1,1)")
        self.rule('r2')
        self.occ('o2', rule_id='r2', date='2026-12-31')

    def test_occurrence_requires_live_rule_and_account(self):
        self.fails('RECURRING_OCCURRENCE_RULE_MISSING',
                   "INSERT INTO recurring_occurrences (id,rule_id,book_id,scheduled_local_date,status,"
                   "created_at_ms,updated_at_ms) VALUES ('o1','rx','b1','2026-12-31','pending',1,1)")
        self.rule('r1')
        self.rule('r2')
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'RECURRING_OCCURRENCE_ACCOUNT_UNAVAILABLE'):
            self.occ('o2', rule_id='r2', date='2027-01-31', account_id='ghost')
        self.occ('o2', rule_id='r2', date='2027-01-31', account_id='bank')

    def test_posted_occurrence_requires_posted_same_kind_transaction(self):
        self.rule('r1')
        self.h.tx('draft1')
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'RECURRING_OCCURRENCE_TRANSACTION_MISMATCH'):
            self.occ('o1', status='posted', transaction_id='draft1', processed_at_ms=5)
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'CHECK'):
            self.occ('o1', status='posted', processed_at_ms=5)
        self.h.expense('gen1')
        self.occ('o1', status='posted', transaction_id='gen1', processed_at_ms=5)

    def test_first_occurrence_posted_from_source_transaction(self):
        """RECURRENCE-08「本次即首期」：规则锚点期次直接绑定来源交易，一次只建一期。"""
        self.h.expense('src1')
        self.rule('r1', source_transaction_id='src1', end_kind='count', end_count=1)
        self.occ('o1', status='posted', transaction_id='src1', processed_at_ms=5)
        self.seal()
        self.assertEqual(('posted', 'src1'),
                         self.one("SELECT status,transaction_id FROM recurring_occurrences WHERE id='o1'"))
        self.assertEqual((0, 1, 0, 0),
                         self.one("SELECT pending_count,posted_count,skipped_count,failed_count "
                                  "FROM v_recurring_rule_overview WHERE id='r1'"))
        self.fails('UNIQUE', "INSERT INTO recurring_occurrences(id,rule_id,book_id,scheduled_local_date,"
                             "status,transaction_id,processed_at_ms,created_at_ms,updated_at_ms) "
                             "VALUES('o2','r1','b1','2027-01-31','posted','src1',6,6,6)")

    def test_confirm_pending_occurrence_then_freeze(self):
        self.rule('r1')
        self.occ('o1', amount_minor=260000)
        self.h.expense('gen1')
        self.db.execute("UPDATE recurring_occurrences SET status='posted',transaction_id='gen1',"
                        "processed_at_ms=5 WHERE id='o1'")
        self.assertEqual(('posted', 'gen1'),
                         self.one("SELECT status,transaction_id FROM recurring_occurrences WHERE id='o1'"))
        self.fails('RECURRING_OCCURRENCE_POSTED_IMMUTABLE',
                   "UPDATE recurring_occurrences SET amount_minor=270000 WHERE id='o1'")
        self.fails('RECURRING_OCCURRENCE_POSTED_IMMUTABLE',
                   "UPDATE recurring_occurrences SET status='skipped' WHERE id='o1'")
        self.fails('RECURRING_OCCURRENCE_IDENTITY_LOCKED',
                   "UPDATE recurring_occurrences SET transaction_id='gen2' WHERE id='o1'")
        self.fails('RECURRING_OCCURRENCE_IDENTITY_LOCKED',
                   "UPDATE recurring_occurrences SET transaction_id=NULL WHERE id='o1'")

    def test_occurrence_identity_locked(self):
        self.rule('r1')
        self.occ('o1')
        self.fails('RECURRING_OCCURRENCE_IDENTITY_LOCKED',
                   "UPDATE recurring_occurrences SET scheduled_local_date='2027-01-31' WHERE id='o1'")
        self.fails('RECURRING_OCCURRENCE_IDENTITY_LOCKED',
                   "UPDATE recurring_occurrences SET rule_id='r2' WHERE id='o1'")

    def test_occurrence_status_flows(self):
        self.rule('r1')
        self.occ('o1')
        self.db.execute("UPDATE recurring_occurrences SET status='skipped' WHERE id='o1'")
        self.db.execute("UPDATE recurring_occurrences SET status='pending' WHERE id='o1'")
        self.db.execute("UPDATE recurring_occurrences SET status='failed',error_code='FX_MISSING' WHERE id='o1'")
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'CHECK'):
            self.db.execute("UPDATE recurring_occurrences SET status='failed',error_code=NULL WHERE id='o1'")
        self.db.execute("UPDATE recurring_occurrences SET status='pending',error_code=NULL WHERE id='o1'")
        self.fails('CHECK', "UPDATE recurring_occurrences SET error_code='X' WHERE id='o1'")

    def test_occurrence_delete_only_pending(self):
        self.rule('r1')
        self.occ('o1')
        self.db.execute("DELETE FROM recurring_occurrences WHERE id='o1'")
        self.occ('o2', status='skipped')
        self.fails('processed recurring occurrence', "DELETE FROM recurring_occurrences WHERE id='o2'")
        self.occ('o3', date='2027-01-31', status='failed', error_code='FX_MISSING')
        self.fails('processed recurring occurrence', "DELETE FROM recurring_occurrences WHERE id='o3'")

    def test_failed_occurrence_kept_when_transaction_deleted(self):
        """RECURRENCE-03/07 data layer: deleting a generated entry keeps the
        processed occurrence so the same period is never rebuilt."""
        self.rule('r1')
        self.h.expense('gen1')
        self.occ('o1', status='posted', transaction_id='gen1', processed_at_ms=5)
        self.db.execute("UPDATE transactions SET deleted_at_ms=9 WHERE id='gen1'")
        self.fails('processed recurring occurrence', "DELETE FROM recurring_occurrences WHERE id='o1'")
        self.assertEqual('gen1', self.one("SELECT transaction_id FROM recurring_occurrences WHERE id='o1'")[0])

    # -- end envelope seal --------------------------------------------------------

    def test_seal_enforces_count_envelope(self):
        self.rule('r1', end_kind='count', end_count=2)
        self.occ('o1', date='2026-12-31')
        self.occ('o2', date='2027-01-31')
        self.seal()
        self.occ('o3', date='2027-02-28')
        self.fails('RECURRING_COUNT_EXCEEDED', 'INSERT INTO recurring_check(id) VALUES(1)')

    def test_seal_enforces_end_date_envelope(self):
        self.rule('r1', end_kind='until_date', end_local_date='2027-01-31')
        self.occ('o1', date='2026-12-31')
        self.seal()
        self.occ('o2', date='2027-02-28')
        self.fails('RECURRING_END_DATE_EXCEEDED', 'INSERT INTO recurring_check(id) VALUES(1)')

    # -- views --------------------------------------------------------------------

    def test_overview_and_occurrence_views(self):
        self.rule('r1')
        self.rule('r2', freq='weekly', anchor_local_date='2026-11-02')
        self.h.expense('gen1')
        self.occ('o1', rule_id='r1', date='2026-12-31', status='posted', transaction_id='gen1', processed_at_ms=5)
        self.occ('o2', rule_id='r1', date='2027-01-31', status='skipped')
        self.occ('o3', rule_id='r1', date='2027-02-28', status='failed', error_code='FX_MISSING')
        self.occ('o4', rule_id='r1', date='2027-03-31')
        row = self.one("SELECT pending_count,posted_count,skipped_count,failed_count,earliest_open_date,"
                       "last_posted_date FROM v_recurring_rule_overview WHERE id='r1'")
        self.assertEqual((1, 1, 1, 1, '2027-02-28', '2026-12-31'), row)
        row2 = self.one("SELECT pending_count,posted_count FROM v_recurring_rule_overview WHERE id='r2'")
        self.assertEqual((0, 0), row2)
        joined = self.one("SELECT name,kind,freq,rule_status,occurrence_id,transaction_id FROM "
                          "v_recurring_occurrences WHERE occurrence_id='o1'")
        self.assertEqual(('房租', 'expense', 'monthly', 'active', 'o1', 'gen1'), joined)

    # -- book deletion -------------------------------------------------------------

    def test_book_deletion_clears_recurring_layers(self):
        self.rule('r1')
        self.rule('r2', freq='weekly', anchor_local_date='2026-11-02')
        self.occ('o1')
        self.occ('o2', rule_id='r2', date='2026-11-02', status='skipped')
        self.h.expense('gen1')
        self.occ('o3', date='2027-01-31', status='posted', transaction_id='gen1', processed_at_ms=5)
        self.db.execute("UPDATE books SET archived_at_ms=3 WHERE id='b1'")
        revision = self.one('SELECT revision FROM books WHERE id=?', ('b1',))[0]
        self.db.execute('INSERT INTO book_deletion_context VALUES(1,?,?,?,?)',
                        ('b1', revision, 'test-recurring-backup.xqbackup', 99))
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
        for table in ['recurring_rules', 'recurring_rule_tags', 'recurring_occurrences']:
            self.assertEqual(0, self.one('SELECT COUNT(*) FROM ' + table + " WHERE book_id='b1'")[0],
                             table + ' still has b1 rows')
        for table in ['book_deletion_context', 'book_deletion_balances']:
            self.assertEqual(0, self.one('SELECT COUNT(*) FROM ' + table)[0])
        # b2 rules can still be created after the deletion pass.
        self.rule('r9', book_id='b2', category_id='b2expense')


if __name__ == '__main__':
    unittest.main()
