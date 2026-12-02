import { relationalStore } from '@kit.ArkData';
import { REIMBURSEMENT_SCHEMA_SHA256, REIMBURSEMENT_SCHEMA_STATEMENTS } from './ReimbursementSchema';
import { ReconciliationMigration } from './ReconciliationMigration';
import { RdbSession } from './RdbSession';
import { Diag } from '../Diag';

/** V21 adds expected reimbursement amounts and voucher type/number to expenses. */
export class ReimbursementMigration {
  static backupName(name: string): string { return name.replace(/\.db$/, '') + '_before_reimbursement_v21.db'; }

  static async status(db: relationalStore.RdbStore): Promise<number> {
    try {
      const version = await ReconciliationMigration.status(db);
      const marker = await db.querySql("SELECT value FROM db_meta WHERE key='reimbursement_schema_checksum'");
      try {
        if (version < 21) {
          if (marker.rowCount !== 0) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
          return version;
        }
        if (!marker.goToFirstRow() || marker.getString(0) !== REIMBURSEMENT_SCHEMA_SHA256) {
          throw new Error('UNSUPPORTED_LEDGER_SCHEMA');
        }
      } finally { marker.close(); }
      const columns = await db.querySql("SELECT COUNT(*) FROM pragma_table_info('transactions') " +
        "WHERE name IN ('expected_reimbursement_minor','voucher_type','voucher_number')");
      try {
        if (!columns.goToFirstRow() || columns.getLong(0) !== 3) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
      } finally { columns.close(); }
      return version;
    } catch (error) {
      Diag.error('ReimbursementMigration.status', error);
      throw error as Error;
    }
  }

  static async apply(db: relationalStore.RdbStore): Promise<void> {
    try {
      for (const sql of REIMBURSEMENT_SCHEMA_STATEMENTS) { await db.executeSql(sql); }
      await db.insert('schema_migrations', { version: 21, checksum: REIMBURSEMENT_SCHEMA_SHA256, applied_at_ms: Date.now() });
      await db.insert('db_meta', { key: 'reimbursement_schema_checksum', value: REIMBURSEMENT_SCHEMA_SHA256 });
    } catch (error) {
      Diag.error('ReimbursementMigration.apply', error);
      throw error as Error;
    }
  }

  static async upgrade(db: relationalStore.RdbStore, name: string): Promise<void> {
    const session = RdbSession.forStore(db);
    const backup = ReimbursementMigration.backupName(name);
    await session.read(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await ReimbursementMigration.status(store) !== 20) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await store.backup(backup);
    });
    await ReimbursementMigration.upgradeCandidate(db);
  }

  static async upgradeCandidate(db: relationalStore.RdbStore): Promise<void> {
    await RdbSession.forStore(db).write(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await ReimbursementMigration.status(store) !== 20) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await ReimbursementMigration.apply(store);
    });
  }
}
