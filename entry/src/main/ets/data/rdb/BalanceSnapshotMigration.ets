import { relationalStore } from '@kit.ArkData';
import { BALANCE_SNAPSHOT_SCHEMA_SHA256, BALANCE_SNAPSHOT_SCHEMA_STATEMENTS } from './BalanceSnapshotSchema';
import { PartialTransferMigration } from './PartialTransferMigration';
import { RdbSession } from './RdbSession';
import { Diag } from '../Diag';

/** V16 adds history-only imported balance observations. */
export class BalanceSnapshotMigration {
  static backupName(name: string): string { return name.replace(/\.db$/, '') + '_before_balance_snapshots_v16.db'; }
  static async status(db: relationalStore.RdbStore): Promise<number> {
    try {
      const version = await PartialTransferMigration.status(db);
      const marker = await db.querySql("SELECT value FROM db_meta WHERE key='balance_snapshot_schema_checksum'");
      try {
        if (version < 16) {
          if (marker.rowCount !== 0) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
          return version;
        }
        if (!marker.goToFirstRow() || marker.getString(0) !== BALANCE_SNAPSHOT_SCHEMA_SHA256) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
        return version;
      } finally { marker.close(); }
    } catch (error) {
      Diag.error('BalanceSnapshotMigration.status', error);
      throw error as Error;
    }
  }
  static async apply(db: relationalStore.RdbStore): Promise<void> {
    try {
      for (const sql of BALANCE_SNAPSHOT_SCHEMA_STATEMENTS) { await db.executeSql(sql); }
      const foreignKeys = await db.querySql('PRAGMA foreign_key_check');
      try { if (foreignKeys.rowCount !== 0) { throw new Error('MIGRATION_FOREIGN_KEY_CHECK_FAILED'); } } finally { foreignKeys.close(); }
      const integrity = await db.querySql('PRAGMA quick_check');
      try { if (!integrity.goToFirstRow() || integrity.getString(0) !== 'ok') { throw new Error('MIGRATION_INTEGRITY_CHECK_FAILED'); } } finally { integrity.close(); }
      await db.insert('schema_migrations', { version: 16, checksum: BALANCE_SNAPSHOT_SCHEMA_SHA256, applied_at_ms: Date.now() });
      await db.insert('db_meta', { key: 'balance_snapshot_schema_checksum', value: BALANCE_SNAPSHOT_SCHEMA_SHA256 });
    } catch (error) {
      Diag.error('BalanceSnapshotMigration.apply', error);
      throw error as Error;
    }
  }
  static async upgrade(db: relationalStore.RdbStore, name: string): Promise<void> {
    const session = RdbSession.forStore(db);
    await session.read(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await BalanceSnapshotMigration.status(store) !== 15) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await store.backup(BalanceSnapshotMigration.backupName(name));
    });
    await BalanceSnapshotMigration.upgradeCandidate(db);
  }
  static async upgradeCandidate(db: relationalStore.RdbStore): Promise<void> {
    await RdbSession.forStore(db).write(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await BalanceSnapshotMigration.status(store) !== 15) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await BalanceSnapshotMigration.apply(store);
    });
  }
}
