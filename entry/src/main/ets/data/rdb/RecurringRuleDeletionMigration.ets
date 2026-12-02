import { relationalStore } from '@kit.ArkData';
import { RECURRING_RULE_DELETION_SCHEMA_SHA256, RECURRING_RULE_DELETION_SCHEMA_STATEMENTS } from './RecurringRuleDeletionSchema';
import { InstallmentMigration } from './InstallmentMigration';
import { RdbSession } from './RdbSession';
import { Diag } from '../Diag';

/** V26: deleting a recurring rule clears its occurrence history so generated
 *  entries become reusable as the first period of a new rule. */
export class RecurringRuleDeletionMigration {
  static backupName(name: string): string { return name.replace(/\.db$/, '') + '_before_recurring_rule_deletion_v26.db'; }

  static async status(db: relationalStore.RdbStore): Promise<number> {
    try {
      const version = await InstallmentMigration.status(db);
      const marker = await db.querySql("SELECT value FROM db_meta WHERE key='recurring_rule_deletion_schema_checksum'");
      try {
        if (version < 26) {
          if (marker.rowCount !== 0) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
          return version;
        }
        if (!marker.goToFirstRow() || marker.getString(0) !== RECURRING_RULE_DELETION_SCHEMA_SHA256) {
          throw new Error('UNSUPPORTED_LEDGER_SCHEMA');
        }
      } finally { marker.close(); }
      const table = await db.querySql("SELECT name FROM sqlite_master WHERE type='table' " +
        "AND name='recurring_rule_deletion_context'");
      try {
        if (table.rowCount !== 1) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
      } finally { table.close(); }
      return version;
    } catch (error) {
      Diag.error('RecurringRuleDeletionMigration.status', error);
      throw error as Error;
    }
  }

  static async apply(db: relationalStore.RdbStore): Promise<void> {
    try {
      for (const sql of RECURRING_RULE_DELETION_SCHEMA_STATEMENTS) { await db.executeSql(sql); }
      await db.insert('schema_migrations', { version: 26, checksum: RECURRING_RULE_DELETION_SCHEMA_SHA256, applied_at_ms: Date.now() });
      await db.insert('db_meta', { key: 'recurring_rule_deletion_schema_checksum', value: RECURRING_RULE_DELETION_SCHEMA_SHA256 });
    } catch (error) {
      Diag.error('RecurringRuleDeletionMigration.apply', error);
      throw error as Error;
    }
  }

  static async upgrade(db: relationalStore.RdbStore, name: string): Promise<void> {
    const session = RdbSession.forStore(db);
    const backup = RecurringRuleDeletionMigration.backupName(name);
    await session.read(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await RecurringRuleDeletionMigration.status(store) !== 25) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await store.backup(backup);
    });
    await RecurringRuleDeletionMigration.upgradeCandidate(db);
  }

  static async upgradeCandidate(db: relationalStore.RdbStore): Promise<void> {
    await RdbSession.forStore(db).write(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await RecurringRuleDeletionMigration.status(store) !== 25) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await RecurringRuleDeletionMigration.apply(store);
    });
  }
}
