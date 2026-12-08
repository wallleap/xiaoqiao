import { LedgerBackupPackage } from '../backup/LedgerBackupPackage';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { relationalStore } from '@kit.ArkData';
import { LEDGER_SCHEMA_SHA256, LEDGER_SCHEMA_STATEMENTS, LEDGER_SCHEMA_VERSION } from './LedgerSchema';
import { LedgerSchemaGuard } from './LedgerSchemaGuard';
import { BUILTIN_CURRENCIES } from '../../core/money/Currencies';
import { RdbSession } from './RdbSession';
import { LocalLedgerBackup } from './LocalLedgerBackup';
import { EXPENSE_CATEGORY_PRESET } from './ExpenseCategoryPreset';
import { INCOME_CATEGORY_PRESET } from './IncomeCategoryPreset';
import { Diag } from '../Diag';

export const DEFAULT_BOOK_ID: string = 'book-default';

/** Creates schema only for an empty database. Compatible stores may receive one-time, nonoverwriting income defaults. */
export class LedgerDatabase {
  static requireName(name: string): void {
    if (name !== 'xiaoqiao.db' && !/^xiaoqiao_app_test_[a-zA-Z0-9_-]+\.db$/.test(name)) {
      throw new Error('INVALID_LEDGER_DATABASE_NAME');
    }
  }

  static async open(context: common.Context, name: string = 'xiaoqiao.db'): Promise<relationalStore.RdbStore> {
    try {
      LedgerDatabase.requireName(name);
      const store = await relationalStore.getRdbStore(context, { name: name, securityLevel: relationalStore.SecurityLevel.S1 });
      const session = RdbSession.forStore(store);
      try {
        await session.read(async (db: relationalStore.RdbStore): Promise<void> => {
          const backup = new LocalLedgerBackup(context, name, session);
          await backup.recover(db);
          await new LedgerBackupPackage(context, name, backup).recover(db);
        });
        const empty = await session.read(async (db: relationalStore.RdbStore): Promise<boolean> => {
          const objects = await db.querySql("SELECT name FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' AND type IN ('table','view','trigger')");
          try { return objects.rowCount === 0; } finally { objects.close(); }
        });
        if (empty) {
          await session.write(async (db: relationalStore.RdbStore): Promise<void> => {
            for (const sql of LEDGER_SCHEMA_STATEMENTS) { if (!sql.startsWith('PRAGMA')) { await db.executeSql(sql); } }
            await LedgerDatabase.seed(db);
          });
        } else {
          await session.read(async (db: relationalStore.RdbStore): Promise<void> => LedgerSchemaGuard.require(db));
          await session.write(async (db: relationalStore.RdbStore): Promise<void> => { await LedgerDatabase.ensureIncomeCategories(db); });
        }
        return store;
      } catch (error) { await store.close(); throw error as Error; }
    } catch (error) {
      Diag.error('LedgerDatabase.open', error);
      throw error as Error;
    }
  }

  /** Add defaults only once, only when this book has never had income categories. */
  private static async ensureIncomeCategories(db: relationalStore.RdbStore): Promise<void> {
    try {
      const marker = await db.querySql("SELECT value FROM db_meta WHERE key='income_categories_v1'");
      try { if (marker.goToFirstRow()) { return; } } finally { marker.close(); }
      const book = await db.querySql("SELECT id FROM books WHERE id=? AND deleted_at_ms IS NULL", [DEFAULT_BOOK_ID]);
      const bookExists = book.rowCount > 0;
      book.close();
      const existing = await db.querySql("SELECT id FROM categories WHERE book_id=? AND kind='income' LIMIT 1", [DEFAULT_BOOK_ID]);
      const hasIncome = existing.rowCount > 0;
      existing.close();
      if (bookExists && !hasIncome) {
        await LedgerDatabase.seedLegacyIncomeCategories(db, Date.now());
      }
      await db.insert('db_meta', { key: 'income_categories_v1', value: '1' });
    } catch (error) {
      Diag.error('LedgerDatabase.ensureIncomeCategories', error);
      throw error as Error;
    }
  }

  private static async seed(db: relationalStore.RdbStore): Promise<void> {
    try {
      const now = Date.now();
      await db.insert('db_meta', { key: 'schema_checksum', value: LEDGER_SCHEMA_SHA256 });
      await db.insert('schema_migrations', { version: LEDGER_SCHEMA_VERSION, checksum: LEDGER_SCHEMA_SHA256, applied_at_ms: now });
      await db.insert('currencies', { id: 'CNY', code: 'CNY', numeric_code: '156', name: '人民币', symbol: '¥',
        minor_unit: 2, valid_from: '2026-01-01', source_version: 'xiaoqiao-cny-v1' });
      for (const currency of BUILTIN_CURRENCIES) {
        await db.executeSql('INSERT OR IGNORE INTO currencies(id,code,name,symbol,minor_unit,valid_from,source_version) VALUES(?,?,?,?,?,?,?)',
          [currency.code, currency.code, currency.name, currency.symbol, currency.scale, '1999-01-01', 'ISO4217-multicurrency-v1']);
      }
      await db.insert('books', { id: DEFAULT_BOOK_ID, name: '日常账本', base_currency_id: 'CNY',
        timezone: 'Asia/Shanghai', created_at_ms: now, updated_at_ms: now });
      await LedgerDatabase.seedExpenseCategories(db, DEFAULT_BOOK_ID, '', now);
      // The reader connection cannot see a freshly inserted book before the bootstrap transaction commits.
      await LedgerDatabase.seedIncomeCategories(db, DEFAULT_BOOK_ID, '', now);
      await LedgerDatabase.seedSpendingNatures(db, DEFAULT_BOOK_ID, '', now);
      await db.insert('db_meta', { key: 'income_categories_v1', value: '1' });
      // No fabricated transactions, budgets, accounts, or opening balances.
    } catch (error) {
      Diag.error('LedgerDatabase.seed', error);
      throw error as Error;
    }
  }

  static async seedNewBookCatalogs(db: relationalStore.RdbStore, bookId: string, now: number): Promise<void> {
    try {
      const prefix = util.generateRandomUUID() + ':';
      await LedgerDatabase.seedExpenseCategories(db, bookId, prefix, now);
      await LedgerDatabase.seedIncomeCategories(db, bookId, prefix, now);
      await LedgerDatabase.seedSpendingNatures(db, bookId, prefix, now);
    } catch (error) {
      Diag.error('LedgerDatabase.seedNewBookCatalogs', error);
      throw error as Error;
    }
  }

  private static async seedSpendingNatures(db: relationalStore.RdbStore, bookId: string, prefix: string, now: number): Promise<void> {
    try {
      const names: string[] = ['生存保障', '体验享受', '成长提升', '突发支出'];
      const tokens: string[] = ['survival', 'experience', 'growth', 'emergency'];
      for (let index = 0; index < names.length; index++) {
        await db.insert('spending_natures', { id: prefix + 'nature-' + tokens[index], book_id: bookId,
          name: names[index], name_key: names[index], color_token: tokens[index], built_in: 1, sort_order: index,
          created_at_ms: now, updated_at_ms: now });
      }
    } catch (error) {
      Diag.error('LedgerDatabase.seedSpendingNatures', error);
      throw error as Error;
    }
  }

  private static async seedExpenseCategories(db: relationalStore.RdbStore, bookId: string, prefix: string, now: number): Promise<void> {
    try {
      for (let index = 0; index < EXPENSE_CATEGORY_PRESET.length; index++) {
        const group = EXPENSE_CATEGORY_PRESET[index];
        const groupId = prefix + 'expense-' + group.key;
        await db.insert('categories', { id: groupId, book_id: bookId, kind: 'expense',
          name: group.name, name_key: group.name, icon_key: group.iconKey, sort_order: index,
          created_at_ms: now, updated_at_ms: now });
        for (let childIndex = 0; childIndex < group.children.length; childIndex++) {
          const child = group.children[childIndex];
          await db.insert('categories', { id: groupId + '-' + child.key, book_id: bookId, kind: 'expense',
            parent_id: groupId, name: child.name, name_key: child.name, icon_key: child.iconKey, sort_order: childIndex,
            created_at_ms: now, updated_at_ms: now });
        }
      }
    } catch (error) {
      Diag.error('LedgerDatabase.seedExpenseCategories', error);
      throw error as Error;
    }
  }

  private static async seedIncomeCategories(db: relationalStore.RdbStore, bookId: string, prefix: string, now: number): Promise<void> {
    try {
      for (let index = 0; index < INCOME_CATEGORY_PRESET.length; index++) {
        const group = INCOME_CATEGORY_PRESET[index];
        const groupId = prefix + 'income-' + group.key;
        await db.insert('categories', { id: groupId, book_id: bookId, kind: 'income',
          name: group.name, name_key: group.name, icon_key: group.iconKey, sort_order: index,
          created_at_ms: now, updated_at_ms: now });
        const children = group.children;
        if (children === undefined) { continue; }
        for (let childIndex = 0; childIndex < children.length; childIndex++) {
          const child = children[childIndex];
          await db.insert('categories', { id: groupId + '-' + child.key, book_id: bookId, kind: 'income',
            parent_id: groupId, name: child.name, name_key: child.name, icon_key: child.iconKey, sort_order: childIndex,
            created_at_ms: now, updated_at_ms: now });
        }
      }
    } catch (error) {
      Diag.error('LedgerDatabase.seedIncomeCategories', error);
      throw error as Error;
    }
  }

  /** Preserve the original one-time backfill for older databases. */
  private static async seedLegacyIncomeCategories(db: relationalStore.RdbStore, now: number): Promise<void> {
    try {
      const names: string[] = ['工资', '奖金', '兼职', '理财', '红包', '其他收入'];
      const icons: string[] = ['salary', 'bonus', 'sidejob', 'investment', 'gift', 'other'];
      for (let index = 0; index < names.length; index++) {
        await db.insert('categories', { id: 'income-' + icons[index], book_id: DEFAULT_BOOK_ID, kind: 'income',
          name: names[index], name_key: names[index], icon_key: icons[index], sort_order: index,
          created_at_ms: now, updated_at_ms: now });
      }
    } catch (error) {
      Diag.error('LedgerDatabase.seedLegacyIncomeCategories', error);
      throw error as Error;
    }
  }
}
