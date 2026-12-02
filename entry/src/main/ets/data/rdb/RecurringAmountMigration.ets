import { relationalStore } from '@kit.ArkData';
import { RECURRING_AMOUNT_SCHEMA_SHA256, RECURRING_AMOUNT_SCHEMA_STATEMENTS } from './RecurringAmountSchema';
import { RecurringRuleDeletionMigration } from './RecurringRuleDeletionMigration';
import { RdbSession } from './RdbSession';
import { Diag } from '../Diag';

/** V27 adds amount changes dated by a recurring rule’s planned occurrences. */
export class RecurringAmountMigration {
  static backupName(name: string): string { return name.replace(/\.db$/, '') + '_before_recurring_amount_v27.db'; }

  static async status(db: relationalStore.RdbStore): Promise<number> {
    try {
      const version = await RecurringRuleDeletionMigration.status(db);
      const marker = await db.querySql("SELECT value FROM db_meta WHERE key='recurring_amount_schema_checksum'");
      try {
        if (version < 27) {
          if (marker.rowCount !== 0) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
          return version;
        }
        if (!marker.goToFirstRow() || marker.getString(0) !== RECURRING_AMOUNT_SCHEMA_SHA256) {
          throw new Error('UNSUPPORTED_LEDGER_SCHEMA');
        }
      } finally { marker.close(); }
      if (version !== 27) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
      const schema = await db.querySql("SELECT name FROM sqlite_master WHERE " +
        "(type='table' AND name='recurring_amount_segments') OR (type='view' AND name='v_recurring_amount_occurrences')");
      try {
        if (schema.rowCount !== 2) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
      } finally { schema.close(); }
      return version;
    } catch (error) {
      Diag.error('RecurringAmountMigration.status', error);
      throw error as Error;
    }
  }

  static async apply(db: relationalStore.RdbStore): Promise<void> {
    try {
      for (const sql of RECURRING_AMOUNT_SCHEMA_STATEMENTS) { await db.executeSql(sql); }
      await db.insert('schema_migrations', { version: 27, checksum: RECURRING_AMOUNT_SCHEMA_SHA256, applied_at_ms: Date.now() });
      await db.insert('db_meta', { key: 'recurring_amount_schema_checksum', value: RECURRING_AMOUNT_SCHEMA_SHA256 });
    } catch (error) {
      Diag.error('RecurringAmountMigration.apply', error);
      throw error as Error;
    }
  }

  static async upgrade(db: relationalStore.RdbStore, name: string): Promise<void> {
    const session = RdbSession.forStore(db);
    const backup = RecurringAmountMigration.backupName(name);
    await session.read(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await RecurringAmountMigration.status(store) !== 26) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await store.backup(backup);
    });
    await RecurringAmountMigration.upgradeCandidate(db);
  }

  static async upgradeCandidate(db: relationalStore.RdbStore): Promise<void> {
    await RdbSession.forStore(db).write(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await RecurringAmountMigration.status(store) !== 26) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await RecurringAmountMigration.apply(store);
    });
  }
}
