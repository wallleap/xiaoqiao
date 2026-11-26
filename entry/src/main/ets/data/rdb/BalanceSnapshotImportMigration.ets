import { relationalStore } from '@kit.ArkData';
import { BALANCE_SNAPSHOT_IMPORT_SCHEMA_SHA256, BALANCE_SNAPSHOT_IMPORT_SCHEMA_STATEMENTS } from './BalanceSnapshotImportSchema';
import { BalanceSnapshotMigration } from './BalanceSnapshotMigration';
import { RdbSession } from './RdbSession';
import { Diag } from '../Diag';

/** V17 links imported balance observations to their batch rows. */
export class BalanceSnapshotImportMigration {
  static backupName(name: string): string { return name.replace(/\.db$/, '') + '_before_balance_snapshot_import_v17.db'; }
  static async status(db: relationalStore.RdbStore): Promise<number> {
    try {
      const version = await BalanceSnapshotMigration.status(db);
      const marker = await db.querySql("SELECT value FROM db_meta WHERE key='balance_snapshot_import_schema_checksum'");
      try {
        if (version < 17) {
          if (marker.rowCount !== 0) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
          return version;
        }
        if (!marker.goToFirstRow() || marker.getString(0) !== BALANCE_SNAPSHOT_IMPORT_SCHEMA_SHA256) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
        return version;
      } finally { marker.close(); }
    } catch (error) {
      Diag.error('BalanceSnapshotImportMigration.status', error);
      throw error as Error;
    }
  }
  static async apply(db: relationalStore.RdbStore): Promise<void> {
    try {
      for (const sql of BALANCE_SNAPSHOT_IMPORT_SCHEMA_STATEMENTS) { await db.executeSql(sql); }
      const foreignKeys = await db.querySql('PRAGMA foreign_key_check');
      try { if (foreignKeys.rowCount !== 0) { throw new Error('MIGRATION_FOREIGN_KEY_CHECK_FAILED'); } } finally { foreignKeys.close(); }
      const integrity = await db.querySql('PRAGMA quick_check');
      try { if (!integrity.goToFirstRow() || integrity.getString(0) !== 'ok') { throw new Error('MIGRATION_INTEGRITY_CHECK_FAILED'); } } finally { integrity.close(); }
      await db.insert('schema_migrations', { version: 17, checksum: BALANCE_SNAPSHOT_IMPORT_SCHEMA_SHA256, applied_at_ms: Date.now() });
      await db.insert('db_meta', { key: 'balance_snapshot_import_schema_checksum', value: BALANCE_SNAPSHOT_IMPORT_SCHEMA_SHA256 });
    } catch (error) {
      Diag.error('BalanceSnapshotImportMigration.apply', error);
      throw error as Error;
    }
  }
  static async upgrade(db: relationalStore.RdbStore, name: string): Promise<void> {
    const session = RdbSession.forStore(db);
    await session.read(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await BalanceSnapshotImportMigration.status(store) !== 16) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await store.backup(BalanceSnapshotImportMigration.backupName(name));
    });
    await BalanceSnapshotImportMigration.upgradeCandidate(db);
  }
  static async upgradeCandidate(db: relationalStore.RdbStore): Promise<void> {
    await RdbSession.forStore(db).write(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await BalanceSnapshotImportMigration.status(store) !== 16) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await BalanceSnapshotImportMigration.apply(store);
    });
  }
}
