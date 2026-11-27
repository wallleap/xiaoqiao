import { relationalStore } from '@kit.ArkData';
import { BOOK_SCOPE_SCHEMA_SHA256, BOOK_SCOPE_SCHEMA_STATEMENTS } from './BookScopeSchema';
import { AccountCreditMigration } from './AccountCreditMigration';
import { RdbSession } from './RdbSession';
import { RdbTransactionColors } from './RdbTransactionColors';
import { Diag } from '../Diag';

/** V19 separates mutable data by ledger while preserving the shared financial balances. */
export class BookScopeMigration {
  static backupName(name: string): string { return name.replace(/\.db$/, '') + '_before_book_scope_v19.db'; }

  static async status(db: relationalStore.RdbStore): Promise<number> {
    try {
      const version = await AccountCreditMigration.status(db);
      const marker = await db.querySql("SELECT value FROM db_meta WHERE key='book_scope_schema_checksum'");
      try {
        if (version < 19) {
          if (marker.rowCount !== 0) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
          return version;
        }
        if (!marker.goToFirstRow() || marker.getString(0) !== BOOK_SCOPE_SCHEMA_SHA256) {
          throw new Error('UNSUPPORTED_LEDGER_SCHEMA');
        }
      } finally { marker.close(); }
      const triggers = await db.querySql("SELECT name FROM sqlite_master WHERE type='trigger' AND name IN " +
        "('spending_nature_book_insert','merchant_book_insert','import_profile_book_insert','budget_nature_book_insert')");
      try { if (triggers.rowCount !== 4) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); } } finally { triggers.close(); }
      return version;
    } catch (error) {
      Diag.error('BookScopeMigration.status', error);
      throw error as Error;
    }
  }

  static async apply(db: relationalStore.RdbStore): Promise<void> {
    try {
      for (const sql of BOOK_SCOPE_SCHEMA_STATEMENTS) { await db.executeSql(sql); }
      await db.insert('schema_migrations', { version: 19, checksum: BOOK_SCOPE_SCHEMA_SHA256, applied_at_ms: Date.now() });
      await db.insert('db_meta', { key: 'book_scope_schema_checksum', value: BOOK_SCOPE_SCHEMA_SHA256 });
    } catch (error) {
      Diag.error('BookScopeMigration.apply', error);
      throw error as Error;
    }
  }

  static async upgrade(db: relationalStore.RdbStore, name: string): Promise<void> {
    const session = RdbSession.forStore(db);
    const backup = BookScopeMigration.backupName(name);
    await session.read(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await BookScopeMigration.status(store) !== 18) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await store.backup(backup);
    });
    await BookScopeMigration.upgradeCandidate(db);
  }

  static async upgradeCandidate(db: relationalStore.RdbStore): Promise<void> {
    await RdbSession.forStore(db).write(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await BookScopeMigration.status(store) !== 18) { throw new Error('MIGRATION_SOURCE_MISMATCH'); }
      await RdbTransactionColors.validate(store, false);
      await BookScopeMigration.apply(store);
    });
  }
}
