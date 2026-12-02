import { relationalStore } from '@kit.ArkData';
import { RECONCILIATION_SCHEMA_SHA256, RECONCILIATION_SCHEMA_STATEMENTS } from './ReconciliationSchema';
import { BookScopeMigration } from './BookScopeMigration';
import { RdbSession } from './RdbSession';
import { Diag } from '../Diag';

/** V20 adds account statement reconciliation with bank posted dates. */
export class ReconciliationMigration {
  static backupName(name: string): string { return name.replace(/\.db$/, '') + '_before_reconciliation_v20.db'; }

  static async status(db: relationalStore.RdbStore): Promise<number> {
    try {
      const version = await BookScopeMigration.status(db);
      const marker = await db.querySql("SELECT value FROM db_meta WHERE key='reconciliation_schema_checksum'");
      try {
        if (version < 20) {
          if (marker.rowCount !== 0) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
          return version;
        }
        if (!marker.goToFirstRow() || marker.getString(0) !== RECONCILIATION_SCHEMA_SHA256) {
          throw new Error('UNSUPPORTED_LEDGER_SCHEMA');
        }
      } finally { marker.close(); }
      const table = await db.querySql("SELECT name FROM sqlite_master WHERE type='table' AND name='account_reconciliations'");
      try { if (table.rowCount !== 1) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); } } finally { table.close(); }
      return version;
    } catch (error) {
      Diag.error('ReconciliationMigration.status', error);
      throw error as Error;
    }
  }

  static async apply(db: relationalStore.RdbStore): Promise<void> {
    try {
      for (const sql of RECONCILIATION_SCHEMA_STATEMENTS) { await db.executeSql(sql); }
      await db.insert('schema_migrations', { version: 20, checksum: RECONCILIATION_SCHEMA_SHA256, applied_at_ms: Date.now() });
      await db.insert('db_meta', { key: 'reconciliation_schema_checksum', value: RECONCILIATION_SCHEMA_SHA256 });
    } catch (error) {
      Diag.error('ReconciliationMigration.apply', error);
      throw error as Error;
    }
  }

  static async upgrade(db: relationalStore.RdbStore, name: string): Promise<void> {
    const session = RdbSession.forStore(db);
    const backup = ReconciliationMigration.backupName(name);
    await session.read(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await ReconciliationMigration.status(store) !== 19) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await store.backup(backup);
    });
    await ReconciliationMigration.upgradeCandidate(db);
  }

  static async upgradeCandidate(db: relationalStore.RdbStore): Promise<void> {
    await RdbSession.forStore(db).write(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await ReconciliationMigration.status(store) !== 19) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await ReconciliationMigration.apply(store);
    });
  }
}
