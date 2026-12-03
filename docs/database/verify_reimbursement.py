"""V21 reimbursement verification on in-memory SQLite; covers plan cases VCH-01..VCH-08 (data layer)."""
import hashlib
from pathlib import Path
import re
import sqlite3
import unittest

from verify_account_details import statements

ROOT = Path(__file__).resolve().parents[2]


class ReimbursementTests(unittest.TestCase):
    def setUp(self):
        import verify_reconciliation
        fixture = verify_reconciliation.ReconciliationTests()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        self.db, self.h = fixture.db, fixture.h
        fixture.migrate()  # Bring the schema to V20 before testing V21.

    def rows(self, sql, args=()):
        return self.db.execute(sql, args).fetchall()

    def one(self, sql, args=()):
        return self.db.execute(sql, args).fetchone()

    def migrate(self):
        for sql in statements('ReimbursementSchema.ets'):
            self.db.execute(sql)

    def test_generated_sql_matches_reviewed_source(self):
        source = (ROOT / 'docs/database/schema-v21-reimbursement.sql').read_bytes()
        generated = (ROOT / 'entry/src/main/ets/data/rdb/ReimbursementSchema.ets').read_text()
        checksum = re.search(r'REIMBURSEMENT_SCHEMA_SHA256: string = "([a-f0-9]+)"', generated).group(1)
        self.assertEqual(hashlib.sha256(source).hexdigest(), checksum)

    def test_additive_migration_keeps_balances_and_defaults(self):
        self.h.expense('t')
        before = (self.one('SELECT * FROM v_account_balances WHERE account_id=?', ('cash',)),
                  self.rows('SELECT * FROM transactions'))
        self.db.execute('BEGIN')
        self.migrate()
        self.db.execute('COMMIT')
        self.assertEqual(before[0], self.one('SELECT * FROM v_account_balances WHERE account_id=?', ('cash',)))
        # Old rows read back with the new defaults.
        self.assertEqual((None, 'unspecified', ''), self.one(
            'SELECT expected_reimbursement_minor,voucher_type,voucher_number FROM transactions WHERE id=?', ('t',)))
        self.assertEqual([], self.rows('PRAGMA foreign_key_check'))

    def test_expected_amount_bounds_and_precision(self):
        self.migrate()
        self.h.expense('t', paid_minor=30000, gross_minor=30000, book_minor=30000)
        self.db.execute("UPDATE transactions SET expected_reimbursement_minor=20000 WHERE id='t'")
        self.assertEqual((20000,), self.one('SELECT expected_reimbursement_minor FROM transactions'))
        # Integer column affinity coerces numeric text; non-integer reals are rejected.
        self.db.execute("UPDATE transactions SET expected_reimbursement_minor='20000' WHERE id='t'")
        self.assertEqual((20000, 'integer'), self.one(
            'SELECT expected_reimbursement_minor,typeof(expected_reimbursement_minor) FROM transactions'))
        for bad in (0, -1, 30001, 20000.5):
            with self.subTest(value=bad), self.assertRaises(sqlite3.IntegrityError):
                self.db.execute('UPDATE transactions SET expected_reimbursement_minor=? WHERE id=?', (bad, 't'))
        self.db.execute("UPDATE transactions SET expected_reimbursement_minor=30000 WHERE id='t'")
        self.db.execute("UPDATE transactions SET expected_reimbursement_minor=NULL WHERE id='t'")
        self.assertEqual((None,), self.one('SELECT expected_reimbursement_minor FROM transactions'))
        # VCH-08: integer minor units keep zero- and three-decimal currency amounts exact.
        self.h.put('accounts', id='yenacct', name='yenacct', kind='asset', currency_id='JPY',
                   created_at_ms=1, updated_at_ms=1)
        self.h.tx('yen', currency_id='JPY', gross_minor=5000, paid_minor=5000, book_minor=25000)
        self.h.move('yenm', tx='yen', account='yenacct', currency='JPY', delta=-5000)
        self.h.fx('yenfx', tx='yen', src='JPY', dst='CNY', from_minor=5000, to_minor=25000, rate='5')
        self.h.post('yen')
        self.db.execute("UPDATE transactions SET expected_reimbursement_minor=5000 WHERE id='yen'")
        self.h.put('accounts', id='kwdacct', name='kwdacct', kind='asset', currency_id='KWD',
                   created_at_ms=1, updated_at_ms=1)
        self.h.tx('kwd', currency_id='KWD', gross_minor=123456, paid_minor=123456, book_minor=300000)
        self.h.move('kwdm', tx='kwd', account='kwdacct', currency='KWD', delta=-123456)
        self.h.fx('kwdfx', tx='kwd', src='KWD', dst='CNY', from_minor=123456, to_minor=300000, rate='2.439024390244')
        self.h.post('kwd')
        self.db.execute("UPDATE transactions SET expected_reimbursement_minor=123456 WHERE id='kwd'")
        self.assertEqual([(123456,), (5000,)], self.rows(
            'SELECT expected_reimbursement_minor FROM transactions WHERE id IN (?,?) ORDER BY id', ('kwd', 'yen')))

    def test_expected_amount_only_on_expenses(self):
        self.migrate()
        self.h.tx('t', kind='income', category_id='b1income', include_in_budget=0)
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("INSERT INTO transactions (id,book_id,kind,category_id,currency_id,gross_minor,"
                            "discount_minor,paid_minor,book_currency_id,book_minor,include_in_budget,"
                            "occurred_at_ms,occurred_local_date,occurred_timezone,occurred_offset_minutes,"
                            "created_at_ms,updated_at_ms,expected_reimbursement_minor) VALUES "
                            "('bad','b1','income','b1income','CNY',2800,0,2800,'CNY',2800,0,1790830800000,"
                            "'2026-10-01','Asia/Shanghai',480,1,1,100)")
        self.h.tx('tr', kind='transfer', category_id=None, include_in_budget=0,
                  gross_minor=2000, paid_minor=2000, book_minor=2000)
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("UPDATE transactions SET expected_reimbursement_minor=100 WHERE id='tr'")

    def test_amount_edit_requires_expected_adjustment_in_same_write(self):
        self.migrate()
        self.h.expense('t', paid_minor=30000, gross_minor=30000, book_minor=30000)
        self.db.execute("UPDATE transactions SET expected_reimbursement_minor=26000 WHERE id='t'")
        # Financial edits go through draft; shrinking the amount below the saved
        # estimate in the same write is rejected.
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("UPDATE transactions SET posting_state='draft',gross_minor=25000,"
                            "paid_minor=25000,book_minor=25000 WHERE id='t'")
        # Adjusting the estimate in the same write is the supported path.
        self.db.execute("UPDATE transactions SET posting_state='draft',gross_minor=25000,paid_minor=25000,"
                        "book_minor=25000,expected_reimbursement_minor=20000 WHERE id='t'")
        self.assertEqual((20000, 25000, 'draft'), self.one(
            'SELECT expected_reimbursement_minor,gross_minor,posting_state FROM transactions'))

    def test_voucher_type_and_number(self):
        self.migrate()
        self.h.expense('t')
        self.assertEqual(('unspecified', ''), self.one('SELECT voucher_type,voucher_number FROM transactions'))
        # VCH-04: the number stays text with leading zeros.
        self.db.execute("UPDATE transactions SET voucher_type='invoice',voucher_number='00001782' WHERE id='t'")
        row = self.one('SELECT voucher_type,voucher_number FROM transactions')
        self.assertEqual(('invoice', '00001782'), row)
        self.assertEqual(str, type(row[1]))
        for good in ('unspecified', 'receipt', 'invoice', 'other'):
            self.db.execute('UPDATE transactions SET voucher_type=? WHERE id=?', (good, 't'))
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("UPDATE transactions SET voucher_type='fapiao' WHERE id='t'")
        # Removing the type while keeping the number is an app-level prompt, not a DB rule.
        self.db.execute("UPDATE transactions SET voucher_type='unspecified' WHERE id='t'")
        self.assertEqual(('unspecified', '00001782'), self.one('SELECT voucher_type,voucher_number FROM transactions'))

    def test_voucher_survives_draft_edit_cycle(self):
        self.migrate()
        self.h.expense('t')
        self.db.execute("UPDATE transactions SET voucher_type='receipt',voucher_number='00001782' WHERE id='t'")
        self.db.execute("UPDATE transactions SET posting_state='draft',note='edit' WHERE id='t'")
        self.db.execute("DELETE FROM account_movements WHERE transaction_id='t'")
        self.h.move('tm2', tx='t', account='cash', delta=-2800)
        self.h.post('t')
        self.assertEqual(('receipt', '00001782', 'edit'), self.one(
            'SELECT voucher_type,voucher_number,note FROM transactions'))

    def test_my_pending_reimbursement_count_and_cross_month_pages(self):
        from verify_account_statement import ts_string_value

        self.migrate()
        for index in range(50):
            self.h.expense(f'pending-{index:02}', reimbursement_status='pending')
        self.h.expense('partial', reimbursement_status='pending', expected_reimbursement_minor=2000,
                       occurred_at_ms=1, occurred_local_date='2026-01-01')
        self.h.expense('estimate-covered', reimbursement_status='pending', expected_reimbursement_minor=500)
        self.h.expense('refunded', reimbursement_status='pending')
        self.h.expense('unmarked', expected_reimbursement_minor=500)
        self.h.expense('other-book', book_id='b2', category_id='b2expense', reimbursement_status='pending')
        self.h.tx('draft', reimbursement_status='pending')

        def recover(tx, kind, amount):
            self.h.put('expense_recoveries', id=f'{tx}-{kind}', transaction_id=tx, book_id='b1', kind=kind,
                       amount_minor=amount, account_id='cash', balance_mode='apply', account_minor=amount,
                       account_currency_id='CNY', occurred_at_ms=2, local_date='2026-10-02',
                       offset_minutes=480, created_at_ms=2, updated_at_ms=2)

        recover('partial', 'reimbursement', 500)
        recover('partial', 'refund', 2000)
        recover('estimate-covered', 'reimbursement', 500)
        recover('refunded', 'refund', 2800)

        source = (ROOT / 'entry/src/main/ets/data/rdb/RdbLedgerSearch.ets').read_text()
        constants = dict(re.findall(r'const (TRANSACTIONS|PENDING_REIMBURSEMENTS) = `([^`]+)`;', source))
        count_expr = re.search(r'db\.querySql\((\x27SELECT COUNT\(\*\) FROM .*?), \[bookId\]', source)[1]
        count = ts_string_value(count_expr, constants)
        list_expr = re.search(r'db\.querySql\((\x27WITH pending AS .*?), args\)', source, re.S)[1]
        cursor_clause = re.search(r"after = '( AND \(sort_ms<\?.+?\))';", source)[1]

        def page(book, cursor=None):
            args = (book, book)
            if cursor is not None:
                args += (cursor[1], cursor[1], cursor[0])
            return self.rows(ts_string_value(list_expr, dict(constants, after=cursor_clause if cursor else '')), args)

        self.assertEqual((51,), self.one(count, ('b1',)))
        first = page('b1')
        self.assertEqual([f'pending-{index:02}' for index in reversed(range(50))], [row[0] for row in first[:50]])
        self.assertEqual(51, len(first))
        remaining = page('b1', first[49])
        self.assertEqual([('partial', '300')], [(row[0], row[30]) for row in remaining])
        self.assertEqual((1,), self.one(count, ('b2',)))
        self.assertEqual(['other-book'], [row[0] for row in page('b2')])

        self.db.execute("UPDATE expense_recoveries SET deleted_at_ms=3 WHERE id='refunded-refund'")
        self.assertEqual((52,), self.one(count, ('b1',)))
        self.assertEqual([('refunded', '2800')], [(row[0], row[30]) for row in page('b1') if row[0] == 'refunded'])

    def test_vch01_vch02_pending_amounts(self):
        self.migrate()
        self.h.expense('t', paid_minor=30000, gross_minor=30000, book_minor=30000)
        self.db.execute("UPDATE transactions SET expected_reimbursement_minor=20000,"
                        "reimbursement_status='pending' WHERE id='t'")
        self.h.put('expense_recoveries', id='r1', transaction_id='t', book_id='b1', kind='reimbursement',
                   amount_minor=5000, account_id='cash', balance_mode='apply', account_minor=5000,
                   account_currency_id='CNY', occurred_at_ms=1, local_date='2026-10-02',
                   offset_minutes=480, created_at_ms=1, updated_at_ms=1)

        def pending():
            return self.one("SELECT MAX(0, MIN(COALESCE(t.expected_reimbursement_minor, t.paid_minor) - "
                            "(SELECT COALESCE(SUM(amount_minor),0) FROM v_expense_recoveries r "
                            " WHERE r.transaction_id=t.id AND r.kind='reimbursement'), t.paid_minor - "
                            "(SELECT COALESCE(SUM(amount_minor),0) FROM v_expense_recoveries r "
                            " WHERE r.transaction_id=t.id))) FROM transactions t WHERE t.id='t'")[0]

        # VCH-01: pending ¥150 (200-50), remaining collectable ¥250 (300-50).
        self.assertEqual(15000, pending())
        self.assertEqual(25000, self.one("SELECT paid_minor - COALESCE(SUM(r.amount_minor),0) "
                                         'FROM transactions t JOIN v_expense_recoveries r ON r.transaction_id=t.id '
                                         "WHERE t.id='t' AND r.kind IN ('refund','reimbursement')")[0])
        # VCH-02: refund ¥140 narrows both pending and remaining to ¥110.
        self.h.put('expense_recoveries', id='r2', transaction_id='t', book_id='b1', kind='refund',
                   amount_minor=14000, account_id='cash', balance_mode='apply', account_minor=14000,
                   account_currency_id='CNY', occurred_at_ms=2, local_date='2026-10-03',
                   offset_minutes=480, created_at_ms=2, updated_at_ms=2)
        self.assertEqual(11000, pending())
        self.assertEqual((30000,), self.one('SELECT paid_minor FROM transactions'))

    def test_vch03_toggle_keeps_estimate_and_balances(self):
        self.migrate()
        self.h.expense('t', paid_minor=30000, gross_minor=30000, book_minor=30000)
        self.db.execute("UPDATE transactions SET expected_reimbursement_minor=20000,"
                        "reimbursement_status='pending' WHERE id='t'")
        before = dict(self.rows('SELECT account_id,balance_minor FROM v_account_balances'))
        self.db.execute("UPDATE transactions SET reimbursement_status='none' WHERE id='t'")
        self.db.execute("UPDATE transactions SET reimbursement_status='pending' WHERE id='t'")
        self.assertEqual((20000, 'pending'), self.one(
            'SELECT expected_reimbursement_minor,reimbursement_status FROM transactions'))
        self.assertEqual(before, dict(self.rows('SELECT account_id,balance_minor FROM v_account_balances')))

    def test_pdf_attachment_document_paths_and_sharing(self):
        """VCH-04/VCH-05 data layer: documents/<sha>.pdf attachments persist and can be shared."""
        self.migrate()
        self.h.expense('t')
        self.h.expense('u', account='cash')
        args = dict(content_sha256='c' * 64, mime_type='application/pdf', byte_size=2048,
                    state='staged', created_at_ms=1)
        # Path rules stay generic: traversal is still rejected for documents.
        with self.assertRaises(sqlite3.IntegrityError):
            self.h.put('attachments', id='bad', relative_path='documents/../secret.pdf', **args)
        self.h.put('attachments', id='pdf', relative_path=f"documents/{'c' * 64}.pdf", **args)
        # Staged attachments cannot be linked before they are ready.
        with self.assertRaises(sqlite3.IntegrityError):
            self.h.put('transaction_attachments', transaction_id='t', attachment_id='pdf', sort_order=0)
        self.db.execute("UPDATE attachments SET state='ready' WHERE id='pdf'")
        # VCH-05: the same PDF links to two posted transactions.
        self.h.put('transaction_attachments', transaction_id='t', attachment_id='pdf', sort_order=0)
        self.h.put('transaction_attachments', transaction_id='u', attachment_id='pdf', sort_order=0)
        links = self.rows('SELECT transaction_id,sort_order FROM transaction_attachments ORDER BY transaction_id')
        self.assertEqual([('t', 0), ('u', 0)], links)
        # Removing one link keeps the other transaction able to open the PDF.
        self.db.execute("DELETE FROM transaction_attachments WHERE transaction_id='t'")
        self.assertEqual(('u', 'application/pdf'), self.one(
            'SELECT ta.transaction_id,a.mime_type FROM transaction_attachments ta '
            'JOIN attachments a ON a.id=ta.attachment_id'))
        self.assertEqual(1, self.one('SELECT COUNT(*) FROM attachments WHERE id=? AND state=?', ('pdf', 'ready'))[0])


if __name__ == '__main__':
    unittest.main()
