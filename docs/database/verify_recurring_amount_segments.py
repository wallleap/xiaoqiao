"""V27 recurring amount changes against the generated SQLite schema."""
from hashlib import sha256
import json
from pathlib import Path
import re
import sqlite3
import unittest

from verify_account_details import statements
import verify_recurring_rule_deletion


ROOT = Path(__file__).resolve().parents[2]
RDB = ROOT / 'entry/src/main/ets/data/rdb'


class RecurringAmountSegmentTests(unittest.TestCase):
    def setUp(self):
        self.fixture = verify_recurring_rule_deletion.RecurringRuleDeletionTests()
        self.fixture.setUp()
        self.addCleanup(self.fixture.doCleanups)
        self.db = self.fixture.db

    def migrate(self):
        self.db.execute('BEGIN')
        try:
            for sql in statements('RecurringAmountSchema.ets'):
                self.db.execute(sql)
            self.db.execute('COMMIT')
        except Exception:
            self.db.execute('ROLLBACK')
            raise

    def save(self, date, amount):
        # Execute the same upsert and occurrence invalidation the ArkTS writer uses.
        body = (RDB / 'RdbRecurringRules.ets').read_text().split('static async saveAmountSegment(', 1)[1]
        queries = re.findall(r'await db\.executeSql\((.*?),\n\s+\[', body.split('\n  }', 1)[0], re.S)
        upsert, invalidate = [
            ''.join(json.loads(value) if value.startswith('"') else value[1:-1]
                    for value in re.findall(r'''"[^"]*"|'[^']*'(?!\w)''', sql))
            for sql in queries
        ]
        self.db.execute(upsert, ('r1', 'b1', date, amount))
        self.db.execute(invalidate, (9, 'r1', 'b1', date, 'r1', 'b1', date))

    def test_generated_schema_and_atomic_upgrade(self):
        source = (ROOT / 'docs/database/schema-v27-recurring-amount-segments.sql').read_bytes()
        self.assertIn(sha256(source).hexdigest(), (RDB / 'RecurringAmountSchema.ets').read_text())
        self.fixture.rule()
        self.fixture.occ()
        before = self.fixture.rows('SELECT * FROM recurring_occurrences')
        self.db.execute('CREATE VIEW v_recurring_amount_occurrences AS SELECT 1 AS collision')
        with self.assertRaises(sqlite3.OperationalError):
            self.migrate()
        self.assertEqual([], self.fixture.rows("SELECT name FROM sqlite_master WHERE name='recurring_amount_segments'"))
        self.assertEqual(before, self.fixture.rows('SELECT * FROM recurring_occurrences'))
        self.db.execute('DROP VIEW v_recurring_amount_occurrences')
        self.migrate()
        self.assertEqual(before, self.fixture.rows('SELECT * FROM recurring_occurrences'))
        self.assertEqual([(250000,)], self.fixture.rows('SELECT effective_paid_minor FROM v_recurring_amount_occurrences'))

    def test_boundary_override_revision_and_backup_round_trip(self):
        self.fixture.rule(anchor_local_date='2026-01-01', paid_minor=150000, book_minor=150000)
        self.fixture.h.expense('jan', paid_minor=150000, gross_minor=150000, book_minor=150000)
        self.fixture.occ('jan', date='2026-01-01', status='posted', transaction_id='jan', processed_at_ms=1)
        self.fixture.occ('feb', date='2026-02-01', status='skipped')
        self.fixture.occ('mar', date='2026-03-01', actual_local_date='2026-02-28', status='failed', error_code='FX_MISSING')
        self.fixture.occ('apr', date='2026-04-01', amount_minor=170000, account_id='bank')
        self.fixture.occ('may', date='2026-05-01')
        self.migrate()
        self.save('2026-05-01', 200000)
        self.save('2026-03-01', 180000)
        query = ('SELECT occurrence_id,status,COALESCE(amount_minor,effective_paid_minor),effective_book_minor,'
                 'occurrence_revision,actual_local_date,account_id FROM v_recurring_amount_occurrences ORDER BY scheduled_local_date')
        expected = [
            ('jan', 'posted', 150000, 150000, 1, None, None),
            ('feb', 'skipped', 150000, 150000, 1, None, None),
            ('mar', 'failed', 180000, 180000, 2, '2026-02-28', None),
            ('apr', 'pending', 170000, 180000, 1, None, 'bank'),
            ('may', 'pending', 200000, 200000, 2, None, None),
        ]
        self.assertEqual(expected, self.fixture.rows(query))
        self.save('2026-03-01', 185000)
        expected[2] = ('mar', 'failed', 185000, 185000, 3, '2026-02-28', None)
        expected[3] = ('apr', 'pending', 170000, 185000, 1, None, 'bank')
        self.assertEqual(expected, self.fixture.rows(query))
        with sqlite3.connect(':memory:') as restored:
            self.db.backup(restored)
            self.assertEqual(expected, restored.execute(query).fetchall())
            self.assertEqual([], restored.execute('PRAGMA foreign_key_check').fetchall())

    def test_cross_currency_segment_does_not_reuse_old_book_amount(self):
        self.fixture.rule(currency_id='USD', book_currency_id='CNY', paid_minor=1234, book_minor=9000, account_id='usd')
        self.fixture.occ()
        self.migrate()
        self.save('2026-12-31', 1350)
        self.assertEqual([(1350, None)], self.fixture.rows(
            'SELECT effective_paid_minor,effective_book_minor FROM v_recurring_amount_occurrences'))

    def test_book_scope_and_rule_cleanup(self):
        self.fixture.rule()
        self.migrate()
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'RECURRING_RULE_NOT_FOUND'):
            self.db.execute("INSERT INTO recurring_amount_segments VALUES('r1','b2','2026-12-31',180000)")
        self.save('2026-12-31', 180000)
        self.db.execute("UPDATE recurring_rules SET deleted_at_ms=9 WHERE id='r1'")
        self.assertEqual([], self.fixture.rows('SELECT * FROM recurring_amount_segments'))
        with self.assertRaisesRegex(sqlite3.IntegrityError, 'RECURRING_RULE_NOT_FOUND'):
            self.save('2026-12-31', 180000)

    def test_deleting_target_book_cascades_only_its_amount_segments(self):
        self.fixture.rule()
        self.fixture.rule('r2', book_id='b2', category_id='b2expense')
        self.migrate()
        self.save('2026-12-31', 180000)
        self.db.execute("INSERT INTO recurring_amount_segments VALUES('r2','b2','2026-12-31',160000)")
        self.db.execute("INSERT OR REPLACE INTO db_meta(key,value) VALUES('active_book_id','b2')")
        self.db.execute("UPDATE books SET archived_at_ms=3 WHERE id='b1'")
        self.db.execute("INSERT INTO book_deletion_context VALUES(1,'b1',1,'fixture.xqbackup',9)")
        self.db.execute("INSERT INTO book_deletion_balances " +
                        "SELECT account_id,currency_id,balance_minor,0,'carry-'||account_id FROM v_account_balances")
        self.db.execute("DELETE FROM books WHERE id='b1'")
        self.assertEqual([('r2', 'b2')], self.fixture.rows('SELECT rule_id,book_id FROM recurring_amount_segments'))
        self.assertEqual([], self.fixture.rows('PRAGMA foreign_key_check'))


if __name__ == '__main__':
    unittest.main()
