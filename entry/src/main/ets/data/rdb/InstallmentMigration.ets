import { relationalStore } from '@kit.ArkData';
import { INSTALLMENT_SCHEMA_SHA256, INSTALLMENT_SCHEMA_STATEMENTS } from './InstallmentSchema';
import { RecurringMigration } from './RecurringMigration';
import { RdbSession } from './RdbSession';
import { Diag } from '../Diag';

/** V25 adds credit card installment plans with repayment allocations. */
export class InstallmentMigration {
  static backupName(name: string): string { return name.replace(/\.db$/, '') + '_before_installment_v25.db'; }

  static async status(db: relationalStore.RdbStore): Promise<number> {
    try {
      const version = await RecurringMigration.status(db);
      const marker = await db.querySql("SELECT value FROM db_meta WHERE key='installment_schema_checksum'");
      try {
        if (version < 25) {
          if (marker.rowCount !== 0) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
          return version;
        }
        if (!marker.goToFirstRow() || marker.getString(0) !== INSTALLMENT_SCHEMA_SHA256) {
          throw new Error('UNSUPPORTED_LEDGER_SCHEMA');
        }
      } finally { marker.close(); }
      const table = await db.querySql("SELECT name FROM sqlite_master WHERE type='table' " +
        "AND name IN ('installment_plans','installment_periods','installment_payment_allocations','installment_check')");
      try {
        if (table.rowCount !== 4) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
      } finally { table.close(); }
      return version;
    } catch (error) {
      Diag.error('InstallmentMigration.status', error);
      throw error as Error;
    }
  }

  static async apply(db: relationalStore.RdbStore): Promise<void> {
    try {
      for (const sql of INSTALLMENT_SCHEMA_STATEMENTS) { await db.executeSql(sql); }
      await db.insert('schema_migrations', { version: 25, checksum: INSTALLMENT_SCHEMA_SHA256, applied_at_ms: Date.now() });
      await db.insert('db_meta', { key: 'installment_schema_checksum', value: INSTALLMENT_SCHEMA_SHA256 });
    } catch (error) {
      Diag.error('InstallmentMigration.apply', error);
      throw error as Error;
    }
  }

  static async upgrade(db: relationalStore.RdbStore, name: string): Promise<void> {
    const session = RdbSession.forStore(db);
    const backup = InstallmentMigration.backupName(name);
    await session.read(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await InstallmentMigration.status(store) !== 24) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await store.backup(backup);
    });
    await InstallmentMigration.upgradeCandidate(db);
  }

  static async upgradeCandidate(db: relationalStore.RdbStore): Promise<void> {
    await RdbSession.forStore(db).write(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await InstallmentMigration.status(store) !== 24) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await InstallmentMigration.apply(store);
    });
  }
}
