import { relationalStore } from '@kit.ArkData';
import { EXPENSE_SHARE_SCHEMA_SHA256, EXPENSE_SHARE_SCHEMA_STATEMENTS } from './ExpenseShareSchema';
import { ExpenseLineMigration } from './ExpenseLineMigration';
import { RdbSession } from './RdbSession';
import { Diag } from '../Diag';

/** V23 shares one expense across members with per-member settlements and refunds. */
export class ExpenseShareMigration {
  static backupName(name: string): string { return name.replace(/\.db$/, '') + '_before_expense_shares_v23.db'; }

  static async status(db: relationalStore.RdbStore): Promise<number> {
    try {
      const version = await ExpenseLineMigration.status(db);
      const marker = await db.querySql("SELECT value FROM db_meta WHERE key='expense_share_schema_checksum'");
      try {
        if (version < 23) {
          if (marker.rowCount !== 0) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
          return version;
        }
        if (!marker.goToFirstRow() || marker.getString(0) !== EXPENSE_SHARE_SCHEMA_SHA256) {
          throw new Error('UNSUPPORTED_LEDGER_SCHEMA');
        }
      } finally { marker.close(); }
      const table = await db.querySql("SELECT name FROM sqlite_master WHERE type='table' " +
        "AND name IN ('expense_share_members','expense_share_allocations','expense_share_settlements','expense_share_refund_allocations')");
      try {
        if (table.rowCount !== 4) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
      } finally { table.close(); }
      return version;
    } catch (error) {
      Diag.error('ExpenseShareMigration.status', error);
      throw error as Error;
    }
  }

  static async apply(db: relationalStore.RdbStore): Promise<void> {
    try {
      for (const sql of EXPENSE_SHARE_SCHEMA_STATEMENTS) { await db.executeSql(sql); }
      await db.insert('schema_migrations', { version: 23, checksum: EXPENSE_SHARE_SCHEMA_SHA256, applied_at_ms: Date.now() });
      await db.insert('db_meta', { key: 'expense_share_schema_checksum', value: EXPENSE_SHARE_SCHEMA_SHA256 });
    } catch (error) {
      Diag.error('ExpenseShareMigration.apply', error);
      throw error as Error;
    }
  }

  static async upgrade(db: relationalStore.RdbStore, name: string): Promise<void> {
    const session = RdbSession.forStore(db);
    const backup = ExpenseShareMigration.backupName(name);
    await session.read(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await ExpenseShareMigration.status(store) !== 22) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await store.backup(backup);
    });
    await ExpenseShareMigration.upgradeCandidate(db);
  }

  static async upgradeCandidate(db: relationalStore.RdbStore): Promise<void> {
    await RdbSession.forStore(db).write(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await ExpenseShareMigration.status(store) !== 22) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await ExpenseShareMigration.apply(store);
    });
  }
}
