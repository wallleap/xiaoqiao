import { FxConversion } from '../../core/money/FxConversion';
import { OfficialExchangeRates } from '../exchange/OfficialExchangeRates';
import { currencyUnit } from '../../core/money/Currencies';
import { RecurringAmountSegment, RecurringOccurrenceView, RecurringRuleInput, RecurringRuleStatus, RecurringRuleView,
  isValidLocalDate, recurringDatesFrom, recurringOccurrenceDue } from '../../domain/model/RecurringEntry';
import { RdbRecurringRules } from './RdbRecurringRules';
import { relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { Money } from '../../core/money/Money';
import { Diag } from '../Diag';
import { LedgerScope } from './LedgerScope';

/** 周期记账规则、待处理期次与自动补记；由 LedgerWorkspace 转发调用。 */
export class LedgerRecurringStore {
  private readonly scope: LedgerScope;

  constructor(scope: LedgerScope) { this.scope = scope; }

  /** 只同步发起时的活跃账本。返回变化数供前台刷新。 */
  async syncRecurringOccurrences(): Promise<number> {
    const bookId = this.scope.bookId();
    let changed = 0;
    try {
      const now = Date.now();
      // The caller reloads explicitly when materialization changed rows; a no-op
      // sync must not wake every page on each foreground return.
      changed = await this.scope.session.write(async (db: relationalStore.RdbStore): Promise<number> => {
        if (await this.scope.activeBookFromMeta(db) !== bookId) { return 0; }
        const created = await RdbRecurringRules.materializeDueOccurrences(db, bookId, now);
        if (created > 0) { await RdbRecurringRules.seal(db); }
        return created;
      }, false);
      changed += await this.autoPostDueOccurrences(bookId, now);
    } catch (error) {
      Diag.error('LedgerRecurringStore.syncRecurringOccurrences', error as Error);
    }
    return changed;
  }

  /** 自动补记逐条独立提交，单批至多 30 条。 */
  private async autoPostDueOccurrences(bookId: string, now: number): Promise<number> {
    const due = await this.scope.session.read(async (db: relationalStore.RdbStore): Promise<RecurringOccurrenceView[]> => {
      if (await this.scope.activeBookFromMeta(db) !== bookId) { return []; }
      return RdbRecurringRules.listAutoPostDue(db, bookId, now, 30);
    });
    let changed = 0;
    for (const occurrence of due) {
      if (this.scope.bookId() !== bookId) { break; }
      try {
        await this.confirmRecurringOccurrence(occurrence.occurrenceId, await this.quoteForOccurrence(occurrence),
          occurrence.occurrenceRevision, true);
        changed++;
      } catch (error) {
        const failure = error as Error;
        if (LedgerRecurringStore.autoPostBlocked(failure)) { continue; }
        Diag.error('LedgerRecurringStore.autoPostDueOccurrences', failure);
        try {
          changed += await this.scope.session.write(async (db: relationalStore.RdbStore): Promise<number> => {
            if (await this.scope.activeBookFromMeta(db) !== bookId) { return 0; }
            const latest = await RdbRecurringRules.occurrenceById(db, occurrence.occurrenceId);
            if (latest === null || latest.occurrenceRevision !== occurrence.occurrenceRevision) { return 0; }
            const code = failure.message.length > 0 ? failure.message.slice(0, 40) : 'RECURRING_POST_FAILED';
            return RdbRecurringRules.markOccurrenceFailed(db, occurrence.occurrenceId, code, Date.now());
          }, false);
        } catch (markError) {
          Diag.error('LedgerRecurringStore.autoPostDueOccurrences.mark', markError as Error);
        }
      }
    }
    return changed;
  }

  /** 缺价、账户/分类不可用等可修复原因：保留待处理展示原因，不标记失败。 */
  private static autoPostBlocked(error: Error): boolean {
    return error.message === 'RECURRING_OCCURRENCE_CHANGED' || error.message === 'LEDGER_BOOK_CHANGED' ||
      error.message === 'OCCURRENCE_ALREADY_PROCESSED' || error.message === 'RECURRING_RATE_REQUIRED' || error.message === 'RECURRING_ACCOUNT_CURRENCY' ||
      error.message === 'RECURRING_COUNTER_CURRENCY' || error.message === 'RECURRING_CATEGORY_REQUIRED' ||
      error.message === 'ACCOUNT_UNAVAILABLE' || error.message === 'TAG_UNAVAILABLE';
  }

  /** 跨币种模板的入账报价（事务外获取）；失败返回 undefined，确认时提示缺价并保留待处理。 */
  private async quoteForOccurrence(occurrence: RecurringOccurrenceView): Promise<FxConversion | undefined> {
    if (occurrence.currencyId === occurrence.bookCurrencyId) { return undefined; }
    try {
      const quote = await OfficialExchangeRates.quote(occurrence.currencyId, occurrence.bookCurrencyId,
        (occurrence.actualLocalDate || occurrence.scheduledLocalDate));
      return { rate: quote.rate, source: quote.source, date: quote.date };
    } catch (error) {
      Diag.error('LedgerRecurringStore.quoteForOccurrence', error as Error);
      return undefined;
    }
  }

  private async requireRuleBook(db: relationalStore.RdbStore, ruleId: string, bookId: string): Promise<void> {
    try {
      const rows = await db.querySql('SELECT book_id,deleted_at_ms FROM recurring_rules WHERE id=?', [ruleId]);
      try {
        if (!rows.goToFirstRow()) { throw new Error('RECURRING_RULE_NOT_FOUND'); }
        if (rows.getString(0) !== bookId) { throw new Error('LEDGER_BOOK_CHANGED'); }
        if (!rows.isColumnNull(1)) { throw new Error('RECURRING_RULE_DELETED'); }
      } finally { rows.close(); }
    } catch (error) {
      Diag.error('LedgerRecurringStore.requireRuleBook', error);
      throw error as Error;
    }
  }

  private async requireOccurrenceBook(db: relationalStore.RdbStore, occurrenceId: string, bookId: string): Promise<void> {
    try {
      const rows = await db.querySql('SELECT r.book_id,r.deleted_at_ms FROM recurring_rules r ' +
        'JOIN recurring_occurrences o ON o.rule_id=r.id WHERE o.id=?', [occurrenceId]);
      try {
        if (!rows.goToFirstRow()) { throw new Error('OCCURRENCE_NOT_FOUND'); }
        if (rows.getString(0) !== bookId) { throw new Error('LEDGER_BOOK_CHANGED'); }
        if (!rows.isColumnNull(1)) { throw new Error('RECURRING_RULE_DELETED'); }
      } finally { rows.close(); }
    } catch (error) {
      Diag.error('LedgerRecurringStore.requireOccurrenceBook', error);
      throw error as Error;
    }
  }

  /** 新建周期规则。firstOccurrencePosted 且提供来源交易时，锚点期次直接绑定原交易（「本次即首期」）。 */
  async createRecurringRule(input: RecurringRuleInput, sourceTransactionId: string,
    firstOccurrencePosted: boolean): Promise<string> {
    return await this.scope.session.write(async (db: relationalStore.RdbStore): Promise<string> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      const now = Date.now();
      const ruleId = await RdbRecurringRules.insertRule(db, bookId, input, sourceTransactionId, now);
      if (firstOccurrencePosted && sourceTransactionId.length > 0) {
        await db.insert('recurring_occurrences', { id: util.generateRandomUUID(), rule_id: ruleId, book_id: bookId,
          scheduled_local_date: input.anchorLocalDate, status: 'posted', transaction_id: sourceTransactionId,
          processed_at_ms: now, created_at_ms: now, updated_at_ms: now });
      }
      await RdbRecurringRules.materializeDueOccurrences(db, bookId, now);
      await RdbRecurringRules.seal(db);
      return ruleId;
    });
  }

  /** 编辑规则模板/计划：删除未处理期次后按新计划重建，已处理期次保留。 */
  async updateRecurringRule(ruleId: string, input: RecurringRuleInput): Promise<void> {
    await this.scope.session.write(async (db: relationalStore.RdbStore): Promise<void> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      await this.requireRuleBook(db, ruleId, bookId);
      await RdbRecurringRules.updateRule(db, ruleId, input, Date.now());
      await RdbRecurringRules.deletePendingOccurrences(db, ruleId);
      await RdbRecurringRules.materializeDueOccurrences(db, bookId, Date.now());
      await RdbRecurringRules.seal(db);
    });
  }

  /** 金额独立生效，不重建期次，不覆盖单期输入。 */
  async saveRecurringAmountSegment(ruleId: string, segment: RecurringAmountSegment, expectedRevision: number): Promise<void> {
    if (!/^[1-9]\d*$/.test(segment.amountMinor) || !Number.isSafeInteger(Number(segment.amountMinor))) {
      throw new Error('RECURRING_AMOUNT_INVALID');
    }
    await this.scope.session.write(async (db: relationalStore.RdbStore): Promise<void> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      await this.requireRuleBook(db, ruleId, bookId);
      const rules = await RdbRecurringRules.listOverview(db, bookId);
      const rule = rules.find((item: RecurringRuleView): boolean => item.id === ruleId);
      if (rule === undefined || rule.revision !== expectedRevision || rule.status === 'ended') {
        throw new Error('RECURRING_RULE_CHANGED');
      }
      const date = segment.effectiveLocalDate;
      if (!isValidLocalDate(date) || recurringDatesFrom(rule, date, 1)[0] !== date) {
        throw new Error('RECURRING_AMOUNT_DATE_INVALID');
      }
      await RdbRecurringRules.saveAmountSegment(db, bookId, ruleId, segment, expectedRevision, Date.now());
    });
  }

  /** 规则生命周期：暂停/恢复/结束。恢复时补齐停用期间积压的到期期次。 */
  async setRecurringRuleStatus(ruleId: string, status: RecurringRuleStatus): Promise<void> {
    await this.scope.session.write(async (db: relationalStore.RdbStore): Promise<void> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      await this.requireRuleBook(db, ruleId, bookId);
      await RdbRecurringRules.setRuleStatus(db, ruleId, status, Date.now());
      if (status === 'active') {
        await RdbRecurringRules.materializeDueOccurrences(db, bookId, Date.now());
      }
      await RdbRecurringRules.seal(db);
    });
  }

  /** 软删除规则：先清除该规则全部期次（释放账目占用以支持删后重建），未处理期次不再执行。 */
  async deleteRecurringRule(ruleId: string): Promise<void> {
    await this.scope.session.write(async (db: relationalStore.RdbStore): Promise<void> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      await this.requireRuleBook(db, ruleId, bookId);
      await RdbRecurringRules.clearOccurrencesForRule(db, bookId, ruleId);
      const changed = await RdbRecurringRules.softDeleteRule(db, ruleId, Date.now());
      if (changed !== 1) { throw new Error('RECURRING_RULE_NOT_FOUND'); }
    });
  }

  /** 确认一期入账（待处理/失败 → 已入账）；跨币种须提供有效报价。返回新交易 ID。 */
  async confirmRecurringOccurrence(occurrenceId: string, bookFx: FxConversion | undefined,
    expectedRevision: number, automatic: boolean = false): Promise<string> {
    return await this.scope.session.write(async (db: relationalStore.RdbStore): Promise<string> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      await this.requireOccurrenceBook(db, occurrenceId, bookId);
      const occurrence = await RdbRecurringRules.occurrenceById(db, occurrenceId);
      if (occurrence === null || (occurrence.status !== 'pending' && occurrence.status !== 'failed')) {
        throw new Error('OCCURRENCE_ALREADY_PROCESSED');
      }
      if (occurrence.occurrenceRevision !== expectedRevision) { throw new Error('RECURRING_OCCURRENCE_CHANGED'); }
      const now = Date.now();
      if (automatic && (occurrence.ruleDeleted || occurrence.ruleStatus !== 'active' || !occurrence.autoPost ||
        !recurringOccurrenceDue(occurrence, now))) {
        throw new Error('RECURRING_OCCURRENCE_CHANGED');
      }
      return await this.scope.recurringPoster.post(db, bookId, occurrence, bookFx, now);
    }, !automatic);
  }

  /** UI 手动确认一期：跨币种时自动获取报价；缺价等可修复错误原样抛出，由界面映射提示。 */
  async confirmOccurrenceForUser(occurrenceId: string): Promise<string> {
    const occurrence = await this.scope.session.read(async (db: relationalStore.RdbStore): Promise<RecurringOccurrenceView | null> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      await this.requireOccurrenceBook(db, occurrenceId, bookId);
      return RdbRecurringRules.occurrenceById(db, occurrenceId);
    });
    if (occurrence === null || (occurrence.status !== 'pending' && occurrence.status !== 'failed')) {
      throw new Error('OCCURRENCE_ALREADY_PROCESSED');
    }
    const fx = await this.quoteForOccurrence(occurrence);
    if (fx === undefined && occurrence.currencyId !== occurrence.bookCurrencyId) {
      throw new Error('RECURRING_RATE_REQUIRED');
    }
    return await this.confirmRecurringOccurrence(occurrenceId, fx, occurrence.occurrenceRevision);
  }

  /** 跳过一期（待处理或失败 → 已跳过）。 */
  async skipRecurringOccurrence(occurrenceId: string): Promise<void> {
    await this.scope.session.write(async (db: relationalStore.RdbStore): Promise<void> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      await this.requireOccurrenceBook(db, occurrenceId, bookId);
      const changed = await RdbRecurringRules.skipOccurrence(db, occurrenceId, Date.now());
      if (changed !== 1) { throw new Error('OCCURRENCE_ALREADY_PROCESSED'); }
    });
  }

  /** 恢复已跳过的期次为待处理。 */
  async unskipRecurringOccurrence(occurrenceId: string): Promise<void> {
    await this.scope.session.write(async (db: relationalStore.RdbStore): Promise<void> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      await this.requireOccurrenceBook(db, occurrenceId, bookId);
      const changed = await RdbRecurringRules.unskipOccurrence(db, occurrenceId, Date.now());
      if (changed !== 1) { throw new Error('OCCURRENCE_NOT_SKIPPED'); }
    });
  }

  /** 单期调整（金额/实际入账日/账户）；空串清除该调整。仅未入账期次可改。 */
  async adjustRecurringOccurrence(occurrenceId: string, amountMinor: string,
    actualLocalDate: string, accountId: string, expectedRevision: number): Promise<void> {
    await this.scope.session.write(async (db: relationalStore.RdbStore): Promise<void> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      await this.requireOccurrenceBook(db, occurrenceId, bookId);
      const occurrence = await RdbRecurringRules.occurrenceById(db, occurrenceId);
      if (occurrence === null || occurrence.occurrenceRevision !== expectedRevision) {
        throw new Error('RECURRING_OCCURRENCE_CHANGED');
      }
      if (amountMinor.length > 0 &&
        Money.fromMinorText(amountMinor, currencyUnit(occurrence.currencyId)).toSafeMinorNumber() <= 0) {
        throw new Error('RECURRING_AMOUNT_INVALID');
      }
      if (actualLocalDate.length > 0 && !isValidLocalDate(actualLocalDate)) { throw new Error('INVALID_RECURRING_RULE'); }
      if (accountId.length > 0) {
        if (accountId === occurrence.counterAccountId) { throw new Error('RECURRING_RULE_TRANSFER_ACCOUNTS_REQUIRED'); }
        const accounts = await db.querySql('SELECT currency_id FROM accounts WHERE id=? AND deleted_at_ms IS NULL AND archived_at_ms IS NULL',
          [accountId]);
        try {
          if (!accounts.goToFirstRow()) { throw new Error('ACCOUNT_UNAVAILABLE'); }
          if (accounts.getString(0) !== occurrence.currencyId) { throw new Error('RECURRING_ACCOUNT_CURRENCY'); }
        } finally { accounts.close(); }
      }
      const changed = await RdbRecurringRules.setOccurrenceAdjustments(db, occurrenceId,
        amountMinor, actualLocalDate, accountId, expectedRevision, Date.now());
      if (changed !== 1) { throw new Error('OCCURRENCE_ALREADY_PROCESSED'); }
    });
  }

  /** 「我的 → 周期记账」管理页数据（不含已删除规则）。 */
  async recurringOverview(): Promise<RecurringRuleView[]> {
    return this.scope.session.read(async (db: relationalStore.RdbStore): Promise<RecurringRuleView[]> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      const rules = await RdbRecurringRules.listOverview(db, bookId);
      return rules.filter((rule: RecurringRuleView): boolean => !rule.deleted);
    });
  }

  /** 待处理与失败期次（「待确认」列表）。 */
  async openRecurringOccurrences(): Promise<RecurringOccurrenceView[]> {
    return this.scope.session.read(async (db: relationalStore.RdbStore): Promise<RecurringOccurrenceView[]> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      return RdbRecurringRules.listOpenOccurrences(db, bookId);
    });
  }

  /** 单条规则的期次历史（最新在后）。 */
  async recurringRuleOccurrences(ruleId: string): Promise<RecurringOccurrenceView[]> {
    return this.scope.session.read(async (db: relationalStore.RdbStore): Promise<RecurringOccurrenceView[]> =>
      RdbRecurringRules.listRuleOccurrences(db, ruleId));
  }

  /** 规则标签 ID 列表（编辑规则时原样回传，避免更新丢标签）。 */
  async recurringRuleTags(ruleId: string): Promise<string[]> {
    return this.scope.session.read(async (db: relationalStore.RdbStore): Promise<string[]> =>
      RdbRecurringRules.listRuleTags(db, ruleId));
  }

  /** 详情页：按交易查生成它的期次与规则。 */
  async recurringSourceForTransaction(transactionId: string): Promise<RecurringOccurrenceView | null> {
    return this.scope.session.read(async (db: relationalStore.RdbStore): Promise<RecurringOccurrenceView | null> =>
      RdbRecurringRules.occurrenceByTransaction(db, transactionId));
  }
}
