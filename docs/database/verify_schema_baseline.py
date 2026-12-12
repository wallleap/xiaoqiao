"""Verify the frozen first-release baseline and the additive-evolution contract.

The baseline in docs/database/schema.sql is frozen once the first external beta ships:
the app must not depend on file-level checksums or dev-cycle version numbers, backups use
a fixed format identifier, and schema-changes.json may only append additive entries that
replay cleanly on top of the baseline.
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
CHANGES = Path(__file__).with_name('schema-changes.json')


def generated():
    text = (RDB / 'LedgerSchema.ets').read_text(encoding='utf-8')
    fmt = re.search(r'LEDGER_SCHEMA_FORMAT: string = "([^"]+)";', text).group(1)
    checksum = re.search(r'LEDGER_SCHEMA_BASELINE_SHA256: string = "([0-9a-f]{64})";', text).group(1)
    def array(marker):
        body = text.split(marker + ' [', 1)[1].split('\n];', 1)[0]
        return json.loads('[' + body + ']')
    statements = array('LEDGER_SCHEMA_STATEMENTS: string[] =')
    changes = array('LEDGER_SCHEMA_CHANGES: LedgerSchemaChange[] =')
    return fmt, checksum, statements, changes


def build(statements):
    db = sqlite3.connect(':memory:', isolation_level=None)
    for sql in statements:
        db.execute(sql)
    return db


class SchemaBaselineTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.fmt, cls.checksum, cls.statements, cls.changes = generated()

    def test_generated_package_matches_source(self):
        self.assertEqual('xiaoqiao-ledger', self.fmt)
        self.assertEqual(sha256(SCHEMA.read_bytes()).hexdigest(), self.checksum)
        result = subprocess.run([sys.executable, str(ROOT / 'tools/generate-rdb-schema.py'), '--check'],
                                capture_output=True, text=True)
        self.assertEqual(0, result.returncode, result.stderr)

    def test_baseline_has_no_dev_cycle_versioning(self):
        self.assertEqual([], sorted(p.name for p in RDB.glob('*Migration.ets')))
        self.assertEqual([], sorted(p.name for p in SCHEMA.parent.glob('schema-v*.sql')))
        db = build(self.statements)
        self.addCleanup(db.close)
        tables = [row[0] for row in db.execute("SELECT name FROM sqlite_master WHERE type='table'")]
        self.assertNotIn('schema_migrations', tables)
        self.assertIn('schema_changes', tables)
        source = SCHEMA.read_text(encoding='utf-8')
        self.assertNotIn('V28', source.splitlines()[0])

    def test_baseline_builds_clean_database_with_explicit_columns(self):
        db = build(self.statements)
        self.addCleanup(db.close)
        self.assertEqual([], db.execute('PRAGMA foreign_key_check').fetchall())
        self.assertEqual('ok', db.execute('PRAGMA integrity_check').fetchone()[0])
        columns = lambda table: [row[1] for row in db.execute(f'PRAGMA table_info({table})')]
        self.assertIn('group_name', columns('tags'))
        self.assertTrue({'merchant_id', 'merchant_name_snapshot', 'address_text'} <= set(columns('recurring_rules')))
        self.assertTrue({'created_at_ms', 'updated_at_ms', 'revision'} <= set(columns('budget_lines')))
        # Adding a column later must not silently widen view outputs or break UNION column counts.
        views = db.execute("SELECT name,sql FROM sqlite_master WHERE type='view'").fetchall()
        for name, sql in views:
            self.assertNotRegex(sql, r'SELECT\s+[a-z]+\.\*', f'{name} uses a wildcard projection')
        triggers = db.execute("SELECT name,sql FROM sqlite_master WHERE type='trigger'").fetchall()
        positional = re.compile(r'INSERT(?:\s+OR\s+\w+)?\s+INTO\s+[a-z_]+\s+(VALUES|SELECT|WITH)', re.IGNORECASE)
        for name, sql in triggers:
            self.assertIsNone(positional.search(sql), f'{name} inserts without an explicit column list')
        tables = [row[0] for row in db.execute("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'")]
        self.assertEqual([], [t for t in tables if db.execute(f'SELECT COUNT(*) FROM {t}').fetchone()[0]])

    def test_changes_replay_on_baseline_and_match_generated_package(self):
        raw = json.loads(CHANGES.read_text())
        self.assertEqual('xiaoqiao-ledger-changes', raw['format'])
        self.assertEqual([entry['id'] for entry in raw['changes']], [entry['id'] for entry in self.changes])
        db = build(self.statements)
        self.addCleanup(db.close)
        for change in self.changes:
            before = db.execute("SELECT type,name,sql FROM sqlite_master ORDER BY type,name").fetchall()
            try:
                for statement in change['statements']:
                    db.execute(statement)
            except sqlite3.Error as error:
                self.fail(f"{change['id']} fails on the baseline: {error}")
            after = db.execute("SELECT type,name,sql FROM sqlite_master ORDER BY type,name").fetchall()
            existing = {name: sql for _, name, sql in before}
            for _, name, sql in after:
                if name in existing:
                    self.assertEqual(existing[name], sql, f"{change['id']} rewrites existing object {name}")
            self.assertEqual([], db.execute('PRAGMA foreign_key_check').fetchall())

    def test_open_restore_and_package_share_the_format_guard(self):
        database = (RDB / 'LedgerDatabase.ets').read_text(encoding='utf-8')
        backup = (RDB / 'LocalLedgerBackup.ets').read_text(encoding='utf-8')
        package = (RDB.parent / 'backup/LedgerBackupPackage.ets').read_text(encoding='utf-8')
        guard = (RDB / 'LedgerSchemaGuard.ets').read_text(encoding='utf-8')
        self.assertIn("key: 'schema_format', value: LEDGER_SCHEMA_FORMAT", database)
        self.assertIn('LedgerSchemaGuard.apply(db', database)
        self.assertIn('LedgerSchemaGuard.require(db)', backup)
        self.assertIn('LedgerSchemaGuard.apply(candidate)', backup)
        self.assertIn("key='schema_format'", guard)
        self.assertNotIn('schema_checksum', guard)
        self.assertNotIn('schema_migrations', guard)
        self.assertIn('schema: LEDGER_SCHEMA_FORMAT', package)
        self.assertIn('manifest.schema !== LEDGER_SCHEMA_FORMAT', package)
        self.assertEqual([], re.findall(r'manifest\.schema !== \d+|schema: \d+|LEDGER_SCHEMA_VERSION', package + database + guard))


if __name__ == '__main__':
    unittest.main()
