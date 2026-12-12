"""Account metadata checks against the frozen first-release baseline, using disposable in-memory databases only."""
import sqlite3
import unittest
import verify_schema as schema_tests


class AccountDetailsTests(unittest.TestCase):
    def setUp(self):
        fixture = schema_tests.SchemaTests()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        self.db = fixture.db
        self.db.execute("UPDATE accounts SET icon_key='cash' WHERE id='cash'")
        self.db.execute("UPDATE accounts SET icon_key='credit_card' WHERE id='credit'")
        fixture.adjust(id='opening-a', account='cash', after=12345)
        fixture.adjust(id='opening-c', account='credit', after=-4321)

    def test_metadata_constraints_and_backup_round_trip(self):
        self.db.execute("UPDATE accounts SET account_type='debit_card',issuer_key='icbk',card_tail='1234',note='工资卡' WHERE id='bank'")
        for invalid in ['123', '12345', '12a4', '１２３４']:
            with self.assertRaises(sqlite3.IntegrityError):
                self.db.execute("UPDATE accounts SET card_tail=? WHERE id='bank'", (invalid,))
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("UPDATE accounts SET note=? WHERE id='bank'", ('a' * 501,))
        copy = sqlite3.connect(':memory:')
        self.addCleanup(copy.close)
        self.db.backup(copy)
        row = copy.execute("SELECT account_type,issuer_key,card_tail,note FROM accounts WHERE id='bank'").fetchone()
        self.assertEqual(('debit_card', 'icbk', '1234', '工资卡'), row)

    def test_edit_type_keeps_identity_name_currency_and_movements(self):
        before = self.db.execute("SELECT id,name,kind,currency_id FROM accounts WHERE id='cash'").fetchone()
        movements = self.db.execute('SELECT * FROM v_effective_movements ORDER BY id').fetchall()
        self.db.execute("UPDATE accounts SET account_type='debit_card',issuer_key='icbk',card_tail='1234',note='工资卡',revision=revision+1 WHERE id='cash' AND kind='asset' AND currency_id='CNY' AND revision=1")
        self.assertEqual(before, self.db.execute("SELECT id,name,kind,currency_id FROM accounts WHERE id='cash'").fetchone())
        self.assertEqual(movements, self.db.execute('SELECT * FROM v_effective_movements ORDER BY id').fetchall())
        self.assertEqual(('debit_card', 'icbk', '1234', '工资卡', 2), self.db.execute("SELECT account_type,issuer_key,card_tail,note,revision FROM accounts WHERE id='cash'").fetchone())


if __name__ == '__main__':
    unittest.main()
