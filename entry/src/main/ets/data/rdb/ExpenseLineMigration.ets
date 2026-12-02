import { relationalStore } from '@kit.ArkData';
import { EXPENSE_LINE_SCHEMA_SHA256, EXPENSE_LINE_SCHEMA_STATEMENTS } from './ExpenseLineSchema';
import { ReimbursementMigration } from './ReimbursementMigration';
import { RdbSession } from './RdbSession';
import { Diag } from '../Diag';

/** V22 splits one expense across multiple category lines with per-line recovery allocation. */
export class ExpenseLineMigration {
  static backupName(name: string): string { return name.replace(/\.db$/, '') + '_before_expense_lines_v22.db'; }

  static async status(db: relationalStore.RdbStore): Promise<number> {
    try {
      const version = await ReimbursementMigration.status(db);
      const marker = await db.querySql("SELECT value FROM db_meta WHERE key='expense_line_schema_checksum'");
      try {
        if (version < 22) {
          if (marker.rowCount !== 0) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
          return version;
        }
        if (!marker.goToFirstRow() || marker.getString(0) !== EXPENSE_LINE_SCHEMA_SHA256) {
          throw new Error('UNSUPPORTED_LEDGER_SCHEMA');
        }
      } finally { marker.close(); }
      const table = await db.querySql("SELECT name FROM sqlite_master WHERE type='table' " +
        "AND name IN ('expense_category_lines','expense_recovery_allocations')");
      try {
        if (table.rowCount !== 2) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
      } finally { table.close(); }
      return version;
    } catch (error) {
      Diag.error('ExpenseLineMigration.status', error);
      throw error as Error;
    }
  }

  static async apply(db: relationalStore.RdbStore): Promise<void> {
    try {
      for (const sql of EXPENSE_LINE_SCHEMA_STATEMENTS) { await db.executeSql(sql); }
      await db.insert('schema_migrations', { version: 22, checksum: EXPENSE_LINE_SCHEMA_SHA256, applied_at_ms: Date.now() });
      await db.insert('db_meta', { key: 'expense_line_schema_checksum', value: EXPENSE_LINE_SCHEMA_SHA256 });
    } catch (error) {
      Diag.error('ExpenseLineMigration.apply', error);
      throw error as Error;
    }
  }

  static async upgrade(db: relationalStore.RdbStore, name: string): Promise<void> {
    const session = RdbSession.forStore(db);
    const backup = ExpenseLineMigration.backupName(name);
    await session.read(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await ExpenseLineMigration.status(store) !== 21) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await store.backup(backup);
    });
    await ExpenseLineMigration.upgradeCandidate(db);
  }

  static async upgradeCandidate(db: relationalStore.RdbStore): Promise<void> {
    await RdbSession.forStore(db).write(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await ExpenseLineMigration.status(store) !== 21) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await ExpenseLineMigration.apply(store);
    });
  }
}
