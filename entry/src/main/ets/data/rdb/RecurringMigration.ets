import { relationalStore } from '@kit.ArkData';
import { RECURRING_SCHEMA_SHA256, RECURRING_SCHEMA_STATEMENTS } from './RecurringSchema';
import { ExpenseShareMigration } from './ExpenseShareMigration';
import { RdbSession } from './RdbSession';
import { Diag } from '../Diag';

/** V24 adds recurring entry rules with per-period occurrences. */
export class RecurringMigration {
  static backupName(name: string): string { return name.replace(/\.db$/, '') + '_before_recurring_v24.db'; }

  static async status(db: relationalStore.RdbStore): Promise<number> {
    try {
      const version = await ExpenseShareMigration.status(db);
      const marker = await db.querySql("SELECT value FROM db_meta WHERE key='recurring_schema_checksum'");
      try {
        if (version < 24) {
          if (marker.rowCount !== 0) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
          return version;
        }
        if (!marker.goToFirstRow() || marker.getString(0) !== RECURRING_SCHEMA_SHA256) {
          throw new Error('UNSUPPORTED_LEDGER_SCHEMA');
        }
      } finally { marker.close(); }
      const table = await db.querySql("SELECT name FROM sqlite_master WHERE type='table' " +
        "AND name IN ('recurring_rules','recurring_rule_tags','recurring_occurrences','recurring_check')");
      try {
        if (table.rowCount !== 4) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
      } finally { table.close(); }
      return version;
    } catch (error) {
      Diag.error('RecurringMigration.status', error);
      throw error as Error;
    }
  }

  static async apply(db: relationalStore.RdbStore): Promise<void> {
    try {
      for (const sql of RECURRING_SCHEMA_STATEMENTS) { await db.executeSql(sql); }
      await db.insert('schema_migrations', { version: 24, checksum: RECURRING_SCHEMA_SHA256, applied_at_ms: Date.now() });
      await db.insert('db_meta', { key: 'recurring_schema_checksum', value: RECURRING_SCHEMA_SHA256 });
    } catch (error) {
      Diag.error('RecurringMigration.apply', error);
      throw error as Error;
    }
  }

  static async upgrade(db: relationalStore.RdbStore, name: string): Promise<void> {
    const session = RdbSession.forStore(db);
    const backup = RecurringMigration.backupName(name);
    await session.read(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await RecurringMigration.status(store) !== 23) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await store.backup(backup);
    });
    await RecurringMigration.upgradeCandidate(db);
  }

  static async upgradeCandidate(db: relationalStore.RdbStore): Promise<void> {
    await RdbSession.forStore(db).write(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await RecurringMigration.status(store) !== 23) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await RecurringMigration.apply(store);
    });
  }
}
