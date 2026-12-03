import { BookScopeMigration } from './BookScopeMigration';
import { ReconciliationMigration } from './ReconciliationMigration';
import { ReimbursementMigration } from './ReimbursementMigration';
import { ExpenseLineMigration } from './ExpenseLineMigration';
import { ExpenseShareMigration } from './ExpenseShareMigration';
import { RecurringMigration } from './RecurringMigration';
import { InstallmentMigration } from './InstallmentMigration';
import { RecurringAmountMigration } from './RecurringAmountMigration';
import { RecurringRuleDeletionMigration } from './RecurringRuleDeletionMigration';
import { BalanceSnapshotImportMigration } from './BalanceSnapshotImportMigration';
import { AccountCreditMigration } from './AccountCreditMigration';
import { BalanceSnapshotMigration } from './BalanceSnapshotMigration';
import { PartialTransferMigration } from './PartialTransferMigration';
import { PrepaidCleanupMigration } from './PrepaidCleanupMigration';
import { CategoryDeletionMigration } from './CategoryDeletionMigration';
import { BookDeletionMigration } from './BookDeletionMigration';
import { BookSettingsMigration } from './BookSettingsMigration';
import { LedgerBackupPackage } from '../backup/LedgerBackupPackage';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { relationalStore } from '@kit.ArkData';
import { REVIEW_SCHEMA_SHA256, REVIEW_SCHEMA_STATEMENTS } from './ReviewSchema';
import { TransferMigration } from './TransferMigration';
import { SpendingNatureMigration } from './SpendingNatureMigration';
import { RecoveryMigration } from './RecoveryMigration';
import { BookCoverMigration } from './BookCoverMigration';
import { AccountDetailsMigration } from './AccountDetailsMigration';
import { PrepaidMigration } from './PrepaidMigration';
import { MulticurrencyMigration } from './MulticurrencyMigration';
import { NatureColorMigration } from './NatureColorMigration';
import { BudgetNatureMigration } from './BudgetNatureMigration';
import { RdbSession } from './RdbSession';
import { LocalLedgerBackup } from './LocalLedgerBackup';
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
    return LedgerDatabase.openInternal(context, name, name.startsWith('xiaoqiao_app_test_'));
  }

  /** Invoked only by the explicit local upgrade confirmation, never ordinary foreground loading. */
  static async upgrade(context: common.Context): Promise<void> {
    try {
      const store = await LedgerDatabase.openInternal(context, 'xiaoqiao.db', true);
      await store.close();
    } catch (error) {
      Diag.error('LedgerDatabase.upgrade', error);
      throw error as Error;
    }
  }

  private static async openInternal(context: common.Context, name: string, allowUpgrade: boolean): Promise<relationalStore.RdbStore> {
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
            for (const sql of REVIEW_SCHEMA_STATEMENTS) { if (!sql.startsWith('PRAGMA')) { await db.executeSql(sql); } }
            await LedgerDatabase.seed(db);
            await TransferMigration.apply(db, '', false);
            await SpendingNatureMigration.apply(db, '', false);
            await BudgetNatureMigration.apply(db, '', false);
            await RecoveryMigration.apply(db, '', false);
            await NatureColorMigration.apply(db, '', false);
            await MulticurrencyMigration.apply(db, '', false);
            await PrepaidMigration.apply(db, '', false);
            await AccountDetailsMigration.apply(db, '', false);
            await BookCoverMigration.apply(db, '', false);
            await BookSettingsMigration.apply(db, '', false);
            await BookDeletionMigration.apply(db, '', false);
            await CategoryDeletionMigration.apply(db, '', false);
            await PrepaidCleanupMigration.apply(db);
            await PartialTransferMigration.apply(db);
            await BalanceSnapshotMigration.apply(db);
            await BalanceSnapshotImportMigration.apply(db);
            await AccountCreditMigration.apply(db);
            await BookScopeMigration.apply(db);
            await ReconciliationMigration.apply(db);
            await ReimbursementMigration.apply(db);
            await ExpenseLineMigration.apply(db);
            await ExpenseShareMigration.apply(db);
             await RecurringMigration.apply(db);
             await InstallmentMigration.apply(db);
             await RecurringRuleDeletionMigration.apply(db);
             await RecurringAmountMigration.apply(db);
           });
         } else {
          let version = await session.read(async (db: relationalStore.RdbStore): Promise<number> => RecurringAmountMigration.status(db));
          if (version < 21 && !allowUpgrade) { throw new Error('LEDGER_UPGRADE_REQUIRED'); }
          if (version === 1) {
            if (!allowUpgrade) { throw new Error('LEDGER_UPGRADE_REQUIRED'); }
            await TransferMigration.upgrade(store, name);
            version = 2;
          }
          if (version === 2) {
            await SpendingNatureMigration.upgrade(store, name);
            version = 3;
          }
          if (version === 3) {
            await BudgetNatureMigration.upgrade(store, name);
            version = 4;
          }
          if (version === 4) { await RecoveryMigration.upgrade(store, name); version = 5; }
          if (version === 5) { await NatureColorMigration.upgrade(store, name); version = 6; }
          if (version === 6) { await MulticurrencyMigration.upgrade(store, name); version = 7; }
          if (version === 7) { await PrepaidMigration.upgrade(store, name); version = 8; }
          if (version === 8) { await AccountDetailsMigration.upgrade(store, name); version = 9; }
          if (version === 9) { await BookCoverMigration.upgrade(store, name); version = 10; }
          if (version === 10) { await BookSettingsMigration.upgrade(store, name); version = 11; }
          if (version === 11) { await BookDeletionMigration.upgrade(store, name); version = 12; }
          if (version === 12) { await CategoryDeletionMigration.upgrade(store, name); version = 13; }
          if (version === 13) { await PrepaidCleanupMigration.upgrade(store, name); version = 14; }
          if (version === 14) { await PartialTransferMigration.upgrade(store, name); version = 15; }
          if (version === 15) { await BalanceSnapshotMigration.upgrade(store, name); version = 16; }
          if (version === 16) { await BalanceSnapshotImportMigration.upgrade(store, name); version = 17; }
          if (version === 17) { await AccountCreditMigration.upgrade(store, name); version = 18; }
          if (version === 18) { await BookScopeMigration.upgrade(store, name); version = 19; }
          if (version === 19) { await ReconciliationMigration.upgrade(store, name); version = 20; }
          if (version === 20) { await ReimbursementMigration.upgrade(store, name); version = 21; }
          if (version === 21) { await ExpenseLineMigration.upgrade(store, name); version = 22; }
          if (version === 22) { await ExpenseShareMigration.upgrade(store, name); version = 23; }
          if (version === 23) { await RecurringMigration.upgrade(store, name); version = 24; }
          if (version === 24) { await InstallmentMigration.upgrade(store, name); version = 25; }
          if (version === 25) { await RecurringRuleDeletionMigration.upgrade(store, name); version = 26; }
          if (version === 26) { await RecurringAmountMigration.upgrade(store, name); }
          await session.write(async (db: relationalStore.RdbStore): Promise<void> => { await LedgerDatabase.ensureIncomeCategories(db); });
        }
        return store;
      } catch (error) { await store.close(); throw error as Error; }
    } catch (error) {
      Diag.error('LedgerDatabase.openInternal', error);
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
        await LedgerDatabase.seedIncomeCategories(db, DEFAULT_BOOK_ID, '', Date.now());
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
      await db.insert('db_meta', { key: 'schema_checksum', value: REVIEW_SCHEMA_SHA256 });
      await db.insert('schema_migrations', { version: 1, checksum: REVIEW_SCHEMA_SHA256, applied_at_ms: now });
      await db.insert('currencies', { id: 'CNY', code: 'CNY', numeric_code: '156', name: '人民币', symbol: '¥',
        minor_unit: 2, valid_from: '2026-01-01', source_version: 'xiaoqiao-cny-v1' });
      await db.insert('books', { id: DEFAULT_BOOK_ID, name: '日常账本', base_currency_id: 'CNY',
        timezone: 'Asia/Shanghai', created_at_ms: now, updated_at_ms: now });
      await LedgerDatabase.seedExpenseCategories(db, DEFAULT_BOOK_ID, '', now);
      // The reader connection cannot see a freshly inserted book before the bootstrap transaction commits.
      await LedgerDatabase.seedIncomeCategories(db, DEFAULT_BOOK_ID, '', now);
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
      const names: string[] = ['生存保障', '体验享受', '成长提升', '突发支出'];
      const tokens: string[] = ['survival', 'experience', 'growth', 'emergency'];
      for (let index = 0; index < names.length; index++) {
        await db.insert('spending_natures', { id: prefix + 'nature-' + tokens[index], book_id: bookId,
          name: names[index], name_key: names[index], color_token: tokens[index], built_in: 1, sort_order: index,
          created_at_ms: now, updated_at_ms: now });
      }
    } catch (error) {
      Diag.error('LedgerDatabase.seedNewBookCatalogs', error);
      throw error as Error;
    }
  }

  private static async seedExpenseCategories(db: relationalStore.RdbStore, bookId: string, prefix: string, now: number): Promise<void> {
    try {
      const names: string[] = ['餐饮', '交通', '服饰', '汽车', '娱乐', '个护', '生活', '学习', '医疗健康', '人情', '公益', '保险', '其他'];
      const icons: string[] = ['food', 'transport', 'clothes', 'car', 'fun', 'care', 'home', 'study', 'health', 'gift', 'charity', 'insurance', 'other'];
      for (let index = 0; index < names.length; index++) {
        await db.insert('categories', { id: prefix + 'expense-' + icons[index], book_id: bookId, kind: 'expense',
          name: names[index], name_key: names[index], icon_key: icons[index], sort_order: index,
          created_at_ms: now, updated_at_ms: now });
      }
      const meals: string[] = ['早餐', '午餐', '晚餐', '夜宵', '外卖'];
      for (let index = 0; index < meals.length; index++) {
        await db.insert('categories', { id: prefix + 'expense-food-' + index, book_id: bookId, kind: 'expense',
          parent_id: prefix + 'expense-food', name: meals[index], name_key: meals[index], icon_key: 'food', sort_order: index,
          created_at_ms: now, updated_at_ms: now });
      }
    } catch (error) {
      Diag.error('LedgerDatabase.seedExpenseCategories', error);
      throw error as Error;
    }
  }

  private static async seedIncomeCategories(db: relationalStore.RdbStore, bookId: string, prefix: string, now: number): Promise<void> {
    try {
      const names: string[] = ['工资', '奖金', '兼职', '理财', '红包', '其他收入'];
      const icons: string[] = ['salary', 'bonus', 'sidejob', 'investment', 'gift', 'other'];
      for (let index = 0; index < names.length; index++) {
        await db.insert('categories', { id: prefix + 'income-' + icons[index], book_id: bookId, kind: 'income',
          name: names[index], name_key: names[index], icon_key: icons[index], sort_order: index,
          created_at_ms: now, updated_at_ms: now });
      }
    } catch (error) {
      Diag.error('LedgerDatabase.seedIncomeCategories', error);
      throw error as Error;
    }
  }
}
