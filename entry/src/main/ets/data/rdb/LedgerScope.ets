import { relationalStore } from '@kit.ArkData';
import { CurrencyUnit } from '../../core/money/CurrencyUnit';
import { RdbSession } from './RdbSession';
import { RecurringPoster } from './RecurringPoster';

/** LedgerWorkspace 交给各功能分库的共享上下文：串行会话、周期补记器与当前活跃账本状态。 */
export class LedgerScope {
  readonly session: RdbSession;
  readonly recurringPoster: RecurringPoster;
  private readonly currentBookId: () => string;
  private readonly currentBookCurrency: () => CurrencyUnit;
  private readonly readActiveBook: (db: relationalStore.RdbStore) => Promise<string>;
  private readonly adoptBook: (db: relationalStore.RdbStore) => Promise<string>;
  private readonly loadBookSettings: (db: relationalStore.RdbStore, id: string) => Promise<void>;

  constructor(session: RdbSession, recurringPoster: RecurringPoster, currentBookId: () => string,
    currentBookCurrency: () => CurrencyUnit, readActiveBook: (db: relationalStore.RdbStore) => Promise<string>,
    adoptBook: (db: relationalStore.RdbStore) => Promise<string>,
    loadBookSettings: (db: relationalStore.RdbStore, id: string) => Promise<void>) {
    this.session = session;
    this.recurringPoster = recurringPoster;
    this.currentBookId = currentBookId;
    this.currentBookCurrency = currentBookCurrency;
    this.readActiveBook = readActiveBook;
    this.adoptBook = adoptBook;
    this.loadBookSettings = loadBookSettings;
  }

  bookId(): string { return this.currentBookId(); }

  bookCurrency(): CurrencyUnit { return this.currentBookCurrency(); }

  /** 读取数据库记录的活跃账本，不改变工作区状态。 */
  activeBookFromMeta(db: relationalStore.RdbStore): Promise<string> { return this.readActiveBook(db); }

  /** 读取并采用数据库记录的活跃账本，返回其 ID。 */
  adoptActiveBook(db: relationalStore.RdbStore): Promise<string> { return this.adoptBook(db); }

  readBookSettings(db: relationalStore.RdbStore, id: string): Promise<void> { return this.loadBookSettings(db, id); }
}
