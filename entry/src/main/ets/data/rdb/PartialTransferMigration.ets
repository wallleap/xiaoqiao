import { relationalStore } from '@kit.ArkData';
import { PARTIAL_TRANSFER_SCHEMA_SHA256, PARTIAL_TRANSFER_SCHEMA_STATEMENTS } from './PartialTransferSchema';
import { PrepaidCleanupMigration } from './PrepaidCleanupMigration';
import { RdbSession } from './RdbSession';
import { Diag } from '../Diag';

/** V15 preserves existing settlements and enables an explicitly untracked transfer account. */
export class PartialTransferMigration {
  static backupName(name: string): string { return name.replace(/\.db$/, '') + '_before_partial_transfer_v15.db'; }
  static async status(db: relationalStore.RdbStore): Promise<number> {
    try {
      const version = await PrepaidCleanupMigration.status(db);
      const marker = await db.querySql("SELECT value FROM db_meta WHERE key='partial_transfer_schema_checksum'");
      try {
        if (version < 15) {
          if (marker.rowCount !== 0) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
          return version;
        }
        if (!marker.goToFirstRow() || marker.getString(0) !== PARTIAL_TRANSFER_SCHEMA_SHA256) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
        return version;
      } finally { marker.close(); }
    } catch (error) {
      Diag.error('PartialTransferMigration.status', error);
      throw error as Error;
    }
  }
  static async apply(db: relationalStore.RdbStore): Promise<void> {
    try {
      for (const sql of PARTIAL_TRANSFER_SCHEMA_STATEMENTS) { await db.executeSql(sql); }
      const foreignKeys = await db.querySql('PRAGMA foreign_key_check');
      try { if (foreignKeys.rowCount !== 0) { throw new Error('MIGRATION_FOREIGN_KEY_CHECK_FAILED'); } } finally { foreignKeys.close(); }
      const integrity = await db.querySql('PRAGMA quick_check');
      try { if (!integrity.goToFirstRow() || integrity.getString(0) !== 'ok') { throw new Error('MIGRATION_INTEGRITY_CHECK_FAILED'); } } finally { integrity.close(); }
      await db.insert('schema_migrations', { version: 15, checksum: PARTIAL_TRANSFER_SCHEMA_SHA256, applied_at_ms: Date.now() });
      await db.insert('db_meta', { key: 'partial_transfer_schema_checksum', value: PARTIAL_TRANSFER_SCHEMA_SHA256 });
    } catch (error) {
      Diag.error('PartialTransferMigration.apply', error);
      throw error as Error;
    }
  }
  static async upgrade(db: relationalStore.RdbStore, name: string): Promise<void> {
    const session = RdbSession.forStore(db);
    await session.read(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await PartialTransferMigration.status(store) !== 14) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await store.backup(PartialTransferMigration.backupName(name));
    });
    await PartialTransferMigration.upgradeCandidate(db);
  }
  static async upgradeCandidate(db: relationalStore.RdbStore): Promise<void> {
    await RdbSession.forStore(db).write(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await PartialTransferMigration.status(store) !== 14) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await PartialTransferMigration.apply(store);
    });
  }
}
