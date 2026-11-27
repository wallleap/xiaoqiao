import { relationalStore } from '@kit.ArkData';
import { ACCOUNT_CREDIT_SCHEMA_SHA256, ACCOUNT_CREDIT_SCHEMA_STATEMENTS } from './AccountCreditSchema';
import { BalanceSnapshotImportMigration } from './BalanceSnapshotImportMigration';
import { RdbSession } from './RdbSession';
import { Diag } from '../Diag';

/** V18 adds credit limit, bill/due day and loan repayment columns; every value defaults to 0 (unset). */
export class AccountCreditMigration {
  static backupName(name: string): string { return name.replace(/\.db$/, '') + '_before_account_credit_v18.db'; }

  static async status(db: relationalStore.RdbStore): Promise<number> {
    try {
      const version = await BalanceSnapshotImportMigration.status(db);
      const marker = await db.querySql("SELECT value FROM db_meta WHERE key='account_credit_schema_checksum'");
      try {
        if (version < 18) {
          if (marker.rowCount !== 0) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
          return version;
        }
        if (!marker.goToFirstRow() || marker.getString(0) !== ACCOUNT_CREDIT_SCHEMA_SHA256) {
          throw new Error('UNSUPPORTED_LEDGER_SCHEMA');
        }
      } finally { marker.close(); }
      const columns = await db.querySql("PRAGMA table_info('accounts')");
      const found: string[] = [];
      try { while (columns.goToNextRow()) { found.push(columns.getString(1)); } } finally { columns.close(); }
      if (!['credit_limit_minor', 'bill_day', 'due_day', 'next_due_date_ms', 'next_due_minor']
        .every((name: string) => found.includes(name))) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
      return version;
    } catch (error) {
      Diag.error('AccountCreditMigration.status', error);
      throw error as Error;
    }
  }

  static async apply(db: relationalStore.RdbStore): Promise<void> {
    try {
      for (const sql of ACCOUNT_CREDIT_SCHEMA_STATEMENTS) { await db.executeSql(sql); }
      const foreignKeys = await db.querySql('PRAGMA foreign_key_check');
      try { if (foreignKeys.rowCount !== 0) { throw new Error('MIGRATION_FOREIGN_KEY_CHECK_FAILED'); } } finally { foreignKeys.close(); }
      const integrity = await db.querySql('PRAGMA quick_check');
      try { if (!integrity.goToFirstRow() || integrity.getString(0) !== 'ok') { throw new Error('MIGRATION_INTEGRITY_CHECK_FAILED'); } } finally { integrity.close(); }
      await db.insert('schema_migrations', { version: 18, checksum: ACCOUNT_CREDIT_SCHEMA_SHA256, applied_at_ms: Date.now() });
      await db.insert('db_meta', { key: 'account_credit_schema_checksum', value: ACCOUNT_CREDIT_SCHEMA_SHA256 });
    } catch (error) {
      Diag.error('AccountCreditMigration.apply', error);
      throw error as Error;
    }
  }

  static async upgrade(db: relationalStore.RdbStore, name: string): Promise<void> {
    const session = RdbSession.forStore(db);
    const backup = AccountCreditMigration.backupName(name);
    await session.read(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await AccountCreditMigration.status(store) !== 17) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await store.backup(backup);
    });
    await AccountCreditMigration.upgradeCandidate(db);
  }

  static async upgradeCandidate(db: relationalStore.RdbStore): Promise<void> {
    await RdbSession.forStore(db).write(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await AccountCreditMigration.status(store) !== 17) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await AccountCreditMigration.apply(store);
    });
  }
}
