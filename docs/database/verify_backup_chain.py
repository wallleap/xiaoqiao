"""Verify the local backup chain stays in sync with the migration registry.

Device acceptance (2026-12-01, backup/restore round) found that the workspace
added the V24/V25/V26 migrations but left LocalLedgerBackup.check() and
inspectCandidate() at version 23, so exporting a backup on a fully migrated
database failed with BACKUP_VERSION_UNSUPPORTED and produced a 0-byte
.xqbackup file. These tests scrape the migration registry (every migration
inserts its version into schema_migrations) and require the backup chain to
cover exactly the same versions.
"""
from pathlib import Path
import re
import unittest

RDB = Path(__file__).resolve().parent.parent.parent / 'entry/src/main/ets/data/rdb'


def migration_registry():
    """version -> migration class name, scraped from apply() inserts."""
    registry = {}
    for path in RDB.glob('*Migration*.ets'):
        text = path.read_text(encoding='utf-8')
        match = re.search(r"insert\('schema_migrations', \{ version: (\d+),", text)
        if match:
            version = int(match.group(1))
            klass = re.search(r'export class (\w+)', text)
            if klass is None:
                raise AssertionError(f'{path.name}: migration class not found')
            if version in registry and registry[version] != klass.group(1):
                raise AssertionError(f'duplicate migration version {version}')
            registry[version] = klass.group(1)
    if not registry:
        raise AssertionError('no migrations found')
    return registry


def backup_source():
    return (RDB / 'LocalLedgerBackup.ets').read_text(encoding='utf-8')


class BackupChainTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.registry = migration_registry()
        cls.source = backup_source()

    def test_registry_spans_expected_versions(self):
        versions = [1] + sorted(self.registry)
        self.assertEqual(versions, list(range(1, len(versions) + 1)),
                         'migration versions must be a gapless 1..N range (v1 is the baseline schema)')
        self.assertGreaterEqual(versions[-1], 27, 'registry must include the V27 recurring amounts migration')

    def test_check_accepts_current_schema_version(self):
        current = max(self.registry)
        match = re.search(r"if \(version !== (\d+) && \(!allowLegacy \|\| !\[([^\]]*)\]"
                          r"\.includes\(version\)\)\) \{ throw new Error\('BACKUP_VERSION_UNSUPPORTED'\); \}",
                          self.source)
        self.assertIsNotNone(match, 'LocalLedgerBackup.check version guard not found')
        expected = int(match.group(1))
        self.assertEqual(expected, current,
                         f'check() requires version {expected} but the migration registry tops at {current}')
        legacy = [int(value.strip()) for value in match.group(2).split(',') if value.strip()]
        self.assertEqual(legacy, list(range(2, current)), 'allowLegacy list must cover 2..current-1')

    def test_schema_reader_and_package_manifest_use_current_version(self):
        current = max(self.registry)
        reader = (RDB / 'TransferMigration.ets').read_text()
        package = (RDB.parent / 'backup/LedgerBackupPackage.ets').read_text()
        self.assertEqual(int(re.search(r'rows\.rowCount > (\d+)', reader).group(1)), current)
        self.assertIn(f'rows.getLong(0) !== {current}', reader)
        self.assertEqual(int(re.search(r'schema: (\d+)', package).group(1)), current)
        self.assertEqual([int(item) for item in re.findall(r'manifest\.schema !== (\d+)', package)],
                         list(range(2, current + 1)))

    def test_candidate_chain_upgrades_every_registered_version(self):
        current = max(self.registry)
        steps = re.findall(r"if \(version === (\d+)\) \{\s*await (\w+)\.upgradeCandidate\(candidate\);\s*version = (\d+);\s*\}",
                           self.source)
        by_source = {int(source): (migration, int(target)) for source, migration, target in steps}
        for version in range(2, current):
            self.assertIn(version, by_source,
                          f'candidate chain has no upgrade step from version {version}')
            migration, target = by_source[version]
            self.assertEqual(migration, self.registry[version + 1],
                             f'candidate chain step {version} uses {migration}, registry says {self.registry[version + 1]}')
            self.assertEqual(target, version + 1, f'candidate chain step {version} must bump to {version + 1}')
        final = re.search(r"if \(version !== (\d+)\) \{ throw new Error\('BACKUP_VERSION_UNSUPPORTED'\); \}",
                          self.source)
        self.assertIsNotNone(final, 'candidate chain final version guard not found')
        self.assertEqual(int(final.group(1)), current,
                         'candidate chain must finish at the current registry version')


if __name__ == '__main__':
    unittest.main()
