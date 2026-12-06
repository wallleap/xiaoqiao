"""Verify the V28 merged baseline stays the only schema the app creates, accepts and backs up.

Replaces the former migration-chain check: incremental V1~V27 migrations were merged into
docs/database/schema.sql, so the generated LedgerSchema.ets, the open/restore guards and the
backup manifest must all agree on a single version and checksum.
"""
from hashlib import sha256
import json
from pathlib import Path
import re
import sqlite3
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
RDB = ROOT / 'entry/src/main/ets/data/rdb'
SCHEMA = Path(__file__).with_name('schema.sql')


def generated():
    text = (RDB / 'LedgerSchema.ets').read_text(encoding='utf-8')
    version = int(re.search(r'LEDGER_SCHEMA_VERSION: number = (\d+);', text).group(1))
    checksum = re.search(r'LEDGER_SCHEMA_SHA256: string = "([0-9a-f]{64})";', text).group(1)
    statements = json.loads(text.split('LEDGER_SCHEMA_STATEMENTS: string[] = ', 1)[1].strip().rstrip(';'))
    return version, checksum, statements


class SchemaBaselineTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.version, cls.checksum, cls.statements = generated()

    def test_generated_package_matches_source(self):
        self.assertEqual(28, self.version)
        self.assertEqual(sha256(SCHEMA.read_bytes()).hexdigest(), self.checksum)
        result = subprocess.run([sys.executable, str(ROOT / 'tools/generate-rdb-schema.py'), '--check'],
                                capture_output=True, text=True)
        self.assertEqual(0, result.returncode, result.stderr)

    def test_no_incremental_migrations_remain(self):
        self.assertEqual([], sorted(p.name for p in RDB.glob('*Migration.ets')))
        self.assertEqual(['LedgerSchema.ets'], sorted(p.name for p in RDB.glob('*Schema.ets')))
        self.assertEqual([], sorted(p.name for p in SCHEMA.parent.glob('schema-v*.sql')))

    def test_baseline_builds_clean_database_with_new_fields(self):
        db = sqlite3.connect(':memory:', isolation_level=None)
        self.addCleanup(db.close)
        for sql in self.statements:
            db.execute(sql)
        self.assertEqual([], db.execute('PRAGMA foreign_key_check').fetchall())
        self.assertEqual('ok', db.execute('PRAGMA integrity_check').fetchone()[0])
        columns = lambda table: [row[1] for row in db.execute(f'PRAGMA table_info({table})')]
        self.assertIn('group_name', columns('tags'))
        self.assertTrue({'merchant_id', 'merchant_name_snapshot', 'address_text'} <= set(columns('recurring_rules')))
        self.assertTrue({'created_at_ms', 'updated_at_ms', 'revision'} <= set(columns('budget_lines')))
        tables = [row[0] for row in db.execute("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'")]
        self.assertEqual([], [t for t in tables if db.execute(f'SELECT COUNT(*) FROM {t}').fetchone()[0]])

    def test_open_restore_and_package_share_the_baseline_guard(self):
        database = (RDB / 'LedgerDatabase.ets').read_text(encoding='utf-8')
        backup = (RDB / 'LocalLedgerBackup.ets').read_text(encoding='utf-8')
        package = (RDB.parent / 'backup/LedgerBackupPackage.ets').read_text(encoding='utf-8')
        guard = (RDB / 'LedgerSchemaGuard.ets').read_text(encoding='utf-8')
        self.assertIn("version: LEDGER_SCHEMA_VERSION, checksum: LEDGER_SCHEMA_SHA256", database)
        self.assertIn("key: 'schema_checksum', value: LEDGER_SCHEMA_SHA256", database)
        self.assertIn('LedgerSchemaGuard.require(db)', database)
        self.assertIn('LedgerSchemaGuard.require(db)', backup)
        self.assertIn('rows.getLong(0) !== LEDGER_SCHEMA_VERSION', guard)
        self.assertIn('rows.rowCount !== 1', guard)
        self.assertIn('schema: LEDGER_SCHEMA_VERSION', package)
        self.assertIn('manifest.schema !== LEDGER_SCHEMA_VERSION', package)
        self.assertEqual([], re.findall(r'manifest\.schema !== \d+|schema: \d+', package))


if __name__ == '__main__':
    unittest.main()
