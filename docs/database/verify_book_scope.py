"""Verify book-scoped catalogs and cross-book guards on in-memory SQLite."""
import json
from pathlib import Path
import re
import sqlite3
import unittest

from verify_expense_shares import ExpenseShareTests
import verify_balance_snapshots
import verify_book_deletion


class BookScopeTests(unittest.TestCase):
    def setUp(self):
        fixture = verify_balance_snapshots.BalanceSnapshotTests()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        self.db, self.h = fixture.db, fixture.h

    def rows(self, sql, args=()):
        return self.db.execute(sql, args).fetchall()

    def fixture(self):
        for book in ('b1', 'b2'):
            self.h.put('spending_natures', id='custom-' + book, book_id=book, name='Trips', name_key='Trips',
                       color_token='neutral', custom_color='#123456', created_at_ms=1, updated_at_ms=2)
            self.h.put('merchants', id='coffee-' + book, book_id=book, name='Coffee', normalized_name='coffee',
                       default_address='Shared address', created_at_ms=1, updated_at_ms=1)
            self.h.put('import_profiles', id='mapping-' + book, book_id=book, name='Card', source_kind='generic',
                       profile_version=1, parse_options_json='{}', column_mapping_json='{"note":2}',
                       value_mapping_json='{}', created_at_ms=1, updated_at_ms=2)
        for book, amount in [('b1', 450), ('b2', 275)]:
            self.h.tx(id='tx-' + book, book_id=book, category_id=book + 'expense', merchant_id='coffee-' + book,
                      merchant_name_snapshot='Coffee receipt', address_text='Receipt address', spending_nature_id='custom-' + book,
                      gross_minor=amount, paid_minor=amount, book_minor=amount, include_in_budget=1)
            self.h.move(id='move-' + book, tx='tx-' + book, account='cash', delta=-amount)
            self.h.post('tx-' + book)
            self.h.put('budgets', id='budget-' + book, book_id=book, currency_id='CNY', total_minor=1000,
                       period_start_date='2026-11-01', period_end_date_exclusive='2026-12-01',
                       created_at_ms=1, updated_at_ms=1)
            self.h.put('budget_nature_lines', id='line-' + book, book_id=book, budget_id='budget-' + book,
                       spending_nature_id='custom-' + book, amount_minor=400, created_at_ms=1, updated_at_ms=1)
        self.h.put('prepaid_projects', id='project', book_id='b2', name='Card', currency_id='CNY',
                   created_at_ms=1, updated_at_ms=1)
        self.h.put('prepaid_events', id='fund', project_id='project', sequence_no=1, kind='fund', amount_minor=100,
                   book_minor=100, account_id='cash', account_currency_id='CNY', cash_minor=100, cash_book_minor=100,
                   local_date='2026-11-20', occurred_at_ms=1, offset_minutes=0, created_at_ms=1,
                   quote_json='{"cashRate":"1","entry":{"spendingNatureId":"custom-b2","note":"preserve"}}')
        self.db.execute("UPDATE prepaid_events SET posting_state='posted' WHERE id='fund'")
        self.db.execute("UPDATE spending_natures SET archived_at_ms=3 WHERE id LIKE 'custom-%'")
        self.db.execute("INSERT OR REPLACE INTO db_meta VALUES('active_book_id','b2')")
        self.db.execute("INSERT INTO db_meta VALUES('transaction_colors_v1',?)",
                        ('{"version":1,"expense":"red","income":"green","transfer":"blue"}',))

    def test_cross_book_writes_are_rejected_and_book_deletion_keeps_other_data(self):
        self.fixture()
        nature, merchant = 'custom-b1', 'coffee-b1'
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'invalid spending nature update'):
            self.db.execute("UPDATE transactions SET spending_nature_id=? WHERE id='tx-b2'", (nature,))
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'MERCHANT_BOOK_MISMATCH'):
            self.db.execute("UPDATE transactions SET merchant_id=? WHERE id='tx-b2'", (merchant,))
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'BUDGET_NATURE_BOOK_MISMATCH'):
            self.db.execute("UPDATE budget_nature_lines SET spending_nature_id=? WHERE id='line-b2'", (nature,))
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'PREPAID_NATURE_BOOK_MISMATCH'):
            self.h.put('prepaid_events', id='foreign-nature', project_id='project', sequence_no=2, kind='fund',
                       amount_minor=100, book_minor=100, account_id='cash', account_currency_id='CNY', cash_minor=100,
                       cash_book_minor=100, local_date='2026-11-20', occurred_at_ms=2, offset_minutes=0,
                       quote_json=json.dumps({'entry': {'spendingNatureId': nature}}), created_at_ms=2)
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'PREPAID_HISTORY_LOCKED'):
            self.db.execute("UPDATE prepaid_events SET quote_json='{}' WHERE id='fund'")
        before = dict(self.rows('SELECT account_id,balance_minor FROM v_account_balances'))
        self.db.execute("UPDATE books SET archived_at_ms=4 WHERE id='b1'")
        deletion = verify_book_deletion.BookDeletionTests()
        deletion.db = self.db
        self.db.execute('BEGIN')
        deletion.prepare()
        self.db.execute("DELETE FROM books WHERE id='b1'")
        self.db.execute('COMMIT')
        self.assertEqual(before, dict(self.rows('SELECT account_id,balance_minor FROM v_account_balances')))
        for table in ('spending_natures', 'merchants', 'import_profiles'):
            self.assertEqual([('b2',)], self.rows('SELECT DISTINCT book_id FROM ' + table))

class EntryDetailScopeTests(unittest.TestCase):
    """Cross-book entry detail: account statement rows span books, entryDetail must not filter by the active book."""

    def setUp(self):
        fixture = ExpenseShareTests()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        self.db, self.h = fixture.db, fixture.h
        text = (Path(__file__).resolve().parents[2] / 'entry/src/main/ets/data/rdb/LedgerWorkspace.ets').read_text()
        self.detail_sql = re.search(r'const rows = await db\.querySql\("(.*)",\s*\[id\]\)', text).group(1)
        self.linked_sql = re.search(r"const linked = await db\.querySql\('(.*)', \[id\]\)", text).group(1)

    def test_entry_detail_loads_entries_from_other_books(self):
        # Fixture active book is b2; the expense lives in b1 (as seen from the cross-book account statement).
        self.h.expense(id='tx-b1-cross', account='cash', book_id='b1', category_id='b1expense',
                       gross_minor=18000, paid_minor=18000, book_minor=18000)
        self.assertEqual([], self.db.execute(self.linked_sql, ('tx-b1-cross',)).fetchall())
        row = self.db.execute(self.detail_sql, ('tx-b1-cross',)).fetchone()
        self.assertIsNotNone(row)
        self.assertEqual(('b1', '18000'), (row[1], row[14]))


if __name__ == '__main__':
    unittest.main()
