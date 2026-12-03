import { relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { currencyUnit } from '../../core/money/Currencies';
import { Money } from '../../core/money/Money';
import { FxConversion } from '../../core/money/FxConversion';
import { ExchangeRate } from '../../core/money/ExchangeRate';
import { ExpenseCommand, ExpenseRecord } from '../../domain/model/ExpenseRecord';
import { IncomeCommand, IncomeRecord } from '../../domain/model/IncomeRecord';
import { TransferCommand, TransferRecord } from '../../domain/model/TransferRecord';
import { RecurringOccurrenceView, recurringPostingTime } from '../../domain/model/RecurringEntry';
import { RdbLedgerRepository } from './RdbLedgerRepository';
import { RdbRecurringRules } from './RdbRecurringRules';
import { RdbTransferRepository } from './RdbTransferRepository';
import { Diag } from '../Diag';

/** 周期期次入账：复用普通记账/转账写入体，在调用方写事务内一次完成账目与期次封口。 */
export class RecurringPoster {
  private readonly ledger: RdbLedgerRepository;
  private readonly transfers: RdbTransferRepository;

  constructor(ledger: RdbLedgerRepository, transfers: RdbTransferRepository) {
    this.ledger = ledger;
    this.transfers = transfers;
  }

  /** 由期次生成账目并把期次置为已入账；返回新交易 ID。跨币种须提供有效报价。 */
  async post(db: relationalStore.RdbStore, bookId: string, occurrence: RecurringOccurrenceView,
    bookFx: FxConversion | undefined, now: number): Promise<string> {
    try {
      const transactionId = util.generateRandomUUID();
      const amount = Money.fromMinorText(occurrence.amountMinor.length > 0 ? occurrence.amountMinor : occurrence.paidMinor,
        currencyUnit(occurrence.currencyId));
      const localDate = occurrence.actualLocalDate.length > 0 ? occurrence.actualLocalDate : occurrence.scheduledLocalDate;
      const timezone = occurrence.timezoneId;
      const postingTime = recurringPostingTime(localDate, timezone);
      const occurredAtMs = postingTime.occurredAtMs;
      const offsetMinutes = postingTime.offsetMinutes;
      const accountId = occurrence.accountId.length > 0 ? occurrence.accountId : occurrence.ruleAccountId;
      const tagIds = await RdbRecurringRules.listRuleTags(db, occurrence.ruleId);
      if (occurrence.kind === 'transfer') {
        await this.postTransfer(db, bookId, occurrence, transactionId, amount, accountId, localDate,
          occurredAtMs, timezone, offsetMinutes, tagIds, bookFx);
      } else {
        await this.postIncomeExpense(db, bookId, occurrence, transactionId, amount, accountId, localDate,
          occurredAtMs, timezone, offsetMinutes, tagIds, bookFx);
      }
      const changed = await RdbRecurringRules.postOccurrence(db, occurrence.occurrenceId, transactionId, now);
      if (changed !== 1) { throw new Error('OCCURRENCE_ALREADY_PROCESSED'); }
      return transactionId;
    } catch (error) {
      Diag.error('RecurringPoster.post', error);
      throw error as Error;
    }
  }

  /** 跨币种本位币金额：模板固定值优先，否则按报价换算；缺报价保留待处理。 */
  private resolveBookPaid(occurrence: RecurringOccurrenceView, amount: Money,
    bookFx: FxConversion | undefined): Money {
    if (occurrence.currencyId === occurrence.bookCurrencyId) { return amount; }
    if (bookFx === undefined) { throw new Error('RECURRING_RATE_REQUIRED'); }
    if (occurrence.bookMinor.length > 0 && occurrence.amountMinor.length === 0 && occurrence.actualLocalDate.length === 0) {
      return Money.fromMinorText(occurrence.bookMinor, currencyUnit(occurrence.bookCurrencyId));
    }
    return new ExchangeRate(amount.currency, currencyUnit(occurrence.bookCurrencyId), bookFx.rate).convert(amount);
  }

  private async requireAccountCurrency(db: relationalStore.RdbStore, accountId: string,
    currencyId: string): Promise<void> {
    try {
      const rows = await db.querySql('SELECT currency_id FROM accounts WHERE id=? AND deleted_at_ms IS NULL', [accountId]);
      try {
        if (!rows.goToFirstRow()) { throw new Error('ACCOUNT_UNAVAILABLE'); }
        if (rows.getString(0) !== currencyId) { throw new Error('RECURRING_ACCOUNT_CURRENCY'); }
      } finally { rows.close(); }
    } catch (error) {
      Diag.error('RecurringPoster.requireAccountCurrency', error);
      throw error as Error;
    }
  }

  private async postIncomeExpense(db: relationalStore.RdbStore, bookId: string, occurrence: RecurringOccurrenceView,
    transactionId: string, amount: Money, accountId: string, localDate: string, occurredAtMs: number,
    timezone: string, offsetMinutes: number, tagIds: string[], bookFx: FxConversion | undefined): Promise<void> {
    if (occurrence.categoryId.length === 0) { throw new Error('RECURRING_CATEGORY_REQUIRED'); }
    const bookPaid = this.resolveBookPaid(occurrence, amount, bookFx);
    const cross = occurrence.currencyId !== occurrence.bookCurrencyId ? bookFx : undefined;
    if (accountId.length > 0) { await this.requireAccountCurrency(db, accountId, occurrence.currencyId); }
    if (occurrence.kind === 'income') {
      const command: IncomeCommand = { id: transactionId, bookId: bookId, categoryId: occurrence.categoryId,
        amount: amount, bookAmount: bookPaid, bookFx: cross,
        accountId: accountId.length > 0 ? accountId : undefined,
        accountAmount: accountId.length > 0 ? amount : undefined,
        includeInAssets: occurrence.includeInAssets, tagIds: tagIds.length > 0 ? tagIds : undefined,
        note: occurrence.note, occurredAtMs: occurredAtMs, localDate: localDate,
        timezone: timezone, offsetMinutes: offsetMinutes };
      await this.ledger.writeRecord(db, new IncomeRecord(command).settlement, 'income');
      return;
    }
    const command: ExpenseCommand = { id: transactionId, bookId: bookId, categoryId: occurrence.categoryId,
      gross: amount, discount: Money.fromMinor(BigInt(0), amount.currency), bookPaid: bookPaid, bookFx: cross,
      accountId: accountId.length > 0 ? accountId : undefined,
      accountPaid: accountId.length > 0 ? amount : undefined,
      includeInAssets: occurrence.includeInAssets, includeInBudget: occurrence.includeInBudget,
      spendingNatureId: occurrence.spendingNatureId.length > 0 ? occurrence.spendingNatureId : undefined,
      tagIds: tagIds.length > 0 ? tagIds : undefined,
      note: occurrence.note, occurredAtMs: occurredAtMs, localDate: localDate,
      timezone: timezone, offsetMinutes: offsetMinutes };
    await this.ledger.writeRecord(db, new ExpenseRecord(command), 'expense');
  }

  private async postTransfer(db: relationalStore.RdbStore, bookId: string, occurrence: RecurringOccurrenceView,
    transactionId: string, amount: Money, accountId: string, localDate: string, occurredAtMs: number,
    timezone: string, offsetMinutes: number, tagIds: string[], bookFx: FxConversion | undefined): Promise<void> {
    if (accountId.length === 0 || occurrence.counterAccountId.length === 0) {
      throw new Error('RECURRING_RULE_TRANSFER_ACCOUNTS_REQUIRED');
    }
    await this.requireAccountCurrency(db, accountId, occurrence.currencyId);
    await this.requireAccountCurrency(db, occurrence.counterAccountId, occurrence.currencyId);
    const bookPaid = this.resolveBookPaid(occurrence, amount, bookFx);
    const command: TransferCommand = { id: transactionId, bookId: bookId, fromAccountId: accountId,
      toAccountId: occurrence.counterAccountId, amount: amount, received: amount, bookAmount: bookPaid,
      bookFx: occurrence.currencyId !== occurrence.bookCurrencyId ? bookFx : undefined,
      includeInAssets: occurrence.includeInAssets, tagIds: tagIds.length > 0 ? tagIds : undefined,
      note: occurrence.note, occurredAtMs: occurredAtMs, localDate: localDate,
      timezone: timezone, offsetMinutes: offsetMinutes };
    await this.transfers.writeInStore(db, new TransferRecord(command));
  }
}
