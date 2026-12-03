import { relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import {
  RecurringAmountSegment, RecurringEndKind, RecurringFreq, RecurringKind, RecurringOccurrenceStatus, RecurringOccurrenceView,
  RecurringRuleInput, RecurringRuleStatus, RecurringRuleView, RecurringScheduleSpec,
  recurringDateInZone, recurringDatesUpTo, recurringOccurrenceDue, validateRecurringRule
} from '../../domain/model/RecurringEntry';
import { Diag } from '../Diag';

function toKind(text: string): RecurringKind {
  if (text === 'income') { return 'income'; }
  if (text === 'transfer') { return 'transfer'; }
  return 'expense';
}

function toFreq(text: string): RecurringFreq {
  if (text === 'weekly') { return 'weekly'; }
  if (text === 'yearly') { return 'yearly'; }
  return 'monthly';
}

function toEndKind(text: string): RecurringEndKind {
  if (text === 'until_date') { return 'until_date'; }
  if (text === 'count') { return 'count'; }
  return 'never';
}

function toRuleStatus(text: string): RecurringRuleStatus {
  if (text === 'paused') { return 'paused'; }
  if (text === 'ended') { return 'ended'; }
  return 'active';
}

function toOccurrenceStatus(text: string): RecurringOccurrenceStatus {
  if (text === 'posted') { return 'posted'; }
  if (text === 'skipped') { return 'skipped'; }
  if (text === 'failed') { return 'failed'; }
  return 'pending';
}

interface RuleScheduleRow {
  id: string;
  spec: RecurringScheduleSpec;
  timezoneId: string;
}

/** 周期规则与期次的表内读写；调用方持有 RdbSession 写事务。 */
export class RdbRecurringRules {
  /** 写事务末尾的跨行封口：期次须在规则结束条件包络内。 */
  static async seal(db: relationalStore.RdbStore): Promise<void> {
    try {
      await db.executeSql('INSERT INTO recurring_check(id) VALUES(1)');
    } catch (error) {
      Diag.error('RdbRecurringRules.seal', error);
      throw error as Error;
    }
  }

  /** 新建规则（含模板标签）；返回规则 ID。 */
  static async insertRule(db: relationalStore.RdbStore, bookId: string, input: RecurringRuleInput,
    sourceTransactionId: string, now: number): Promise<string> {
    try {
      const rule = validateRecurringRule(input);
      const id = util.generateRandomUUID();
      await db.insert('recurring_rules', {
        id: id, book_id: bookId, name: rule.name, kind: rule.kind,
        category_id: rule.categoryId.length > 0 ? rule.categoryId : null,
        currency_id: rule.currencyId, paid_minor: Number(rule.paidMinor),
        book_currency_id: rule.bookCurrencyId,
        book_minor: rule.bookMinor.length > 0 ? Number(rule.bookMinor) : null,
        account_id: rule.accountId.length > 0 ? rule.accountId : null,
        counter_account_id: rule.counterAccountId.length > 0 ? rule.counterAccountId : null,
        spending_nature_id: rule.spendingNatureId.length > 0 ? rule.spendingNatureId : null,
        include_in_budget: rule.includeInBudget ? 1 : 0,
        include_in_assets: rule.includeInAssets ? 1 : 0,
        balance_mode: rule.balanceMode, note: rule.note,
        freq: rule.freq, anchor_local_date: rule.anchorLocalDate, timezone_id: rule.timezoneId,
        auto_post: rule.autoPost ? 1 : 0,
        end_kind: rule.endKind,
        end_local_date: rule.endKind === 'until_date' ? rule.endLocalDate : null,
        end_count: rule.endKind === 'count' ? rule.endCount : null,
        status: 'active',
        source_transaction_id: sourceTransactionId.length > 0 ? sourceTransactionId : null,
        created_at_ms: now, updated_at_ms: now
      });
      for (const tagId of rule.tagIds) {
        await db.insert('recurring_rule_tags', { rule_id: id, tag_id: tagId, book_id: bookId });
      }
      return id;
    } catch (error) {
      Diag.error('RdbRecurringRules.insertRule', error);
      throw error as Error;
    }
  }

  /** 编辑规则模板/计划/结束条件（仅未删除规则）；标签全量重建。 */
  static async updateRule(db: relationalStore.RdbStore, ruleId: string, input: RecurringRuleInput,
    now: number): Promise<void> {
    try {
      const rule = validateRecurringRule(input);
      await db.executeSql(
        'UPDATE recurring_rules SET name=?,kind=?,category_id=?,currency_id=?,paid_minor=?,' +
        'book_currency_id=?,book_minor=?,account_id=?,counter_account_id=?,spending_nature_id=?,' +
        'include_in_budget=?,include_in_assets=?,balance_mode=?,note=?,freq=?,anchor_local_date=?,' +
        'timezone_id=?,auto_post=?,end_kind=?,end_local_date=?,end_count=?,revision=revision+1,updated_at_ms=? ' +
        'WHERE id=? AND deleted_at_ms IS NULL',
        [rule.name, rule.kind, rule.categoryId.length > 0 ? rule.categoryId : null,
          rule.currencyId, Number(rule.paidMinor), rule.bookCurrencyId,
          rule.bookMinor.length > 0 ? Number(rule.bookMinor) : null,
          rule.accountId.length > 0 ? rule.accountId : null,
          rule.counterAccountId.length > 0 ? rule.counterAccountId : null,
          rule.spendingNatureId.length > 0 ? rule.spendingNatureId : null,
          rule.includeInBudget ? 1 : 0, rule.includeInAssets ? 1 : 0, rule.balanceMode, rule.note,
          rule.freq, rule.anchorLocalDate, rule.timezoneId, rule.autoPost ? 1 : 0, rule.endKind,
          rule.endKind === 'until_date' ? rule.endLocalDate : null,
          rule.endKind === 'count' ? rule.endCount : null, now, ruleId]);
      await db.executeSql('DELETE FROM recurring_rule_tags WHERE rule_id=?', [ruleId]);
      const book = await db.querySql('SELECT book_id FROM recurring_rules WHERE id=?', [ruleId]);
      let bookId = '';
      try { if (book.goToFirstRow()) { bookId = book.getString(0); } } finally { book.close(); }
      for (const tagId of rule.tagIds) {
        await db.insert('recurring_rule_tags', { rule_id: ruleId, tag_id: tagId, book_id: bookId });
      }
    } catch (error) {
      Diag.error('RdbRecurringRules.updateRule', error);
      throw error as Error;
    }
  }

  /** 规则生命周期：active/paused/ended 之间切换。 */
  static async setRuleStatus(db: relationalStore.RdbStore, ruleId: string,
    status: RecurringRuleStatus, now: number): Promise<void> {
    try {
      await db.executeSql('UPDATE recurring_rules SET status=?,revision=revision+1,updated_at_ms=? ' +
        'WHERE id=? AND deleted_at_ms IS NULL', [status, now, ruleId]);
    } catch (error) {
      Diag.error('RdbRecurringRules.setRuleStatus', error);
      throw error as Error;
    }
  }

  /** 软删除规则；调用方须先调用 clearOccurrencesForRule 清掉期次历史。 */
  static async softDeleteRule(db: relationalStore.RdbStore, ruleId: string, now: number): Promise<number> {
    try {
      const values: relationalStore.ValuesBucket = { deleted_at_ms: now, updated_at_ms: now };
      return await db.update(values, new relationalStore.RdbPredicates('recurring_rules')
        .equalTo('id', ruleId).isNull('deleted_at_ms'));
    } catch (error) {
      Diag.error('RdbRecurringRules.softDeleteRule', error);
      throw error as Error;
    }
  }

  /** 删除规则时清除该规则全部期次（含已处理），释放其占用的账目，
   *  使该账目可重新作为新规则的首期来源（「删后重建」）。
   *  必须在写事务内调用：写入短时上下文越过期次删除守卫，finally 清除上下文。 */
  static async clearOccurrencesForRule(db: relationalStore.RdbStore, bookId: string, ruleId: string): Promise<void> {
    try {
      await db.executeSql(
        'INSERT OR REPLACE INTO recurring_rule_deletion_context (book_id, rule_id) VALUES (?, ?)',
        [bookId, ruleId]);
      await db.executeSql('DELETE FROM recurring_occurrences WHERE book_id=? AND rule_id=?', [bookId, ruleId]);
    } catch (error) {
      Diag.error('RdbRecurringRules.clearOccurrencesForRule', error);
      throw error as Error;
    } finally {
      try {
        await db.executeSql('DELETE FROM recurring_rule_deletion_context WHERE book_id=? AND rule_id=?',
          [bookId, ruleId]);
      } catch (cleanupError) {
        Diag.error('RdbRecurringRules.clearOccurrencesForRule.cleanup', cleanupError);
      }
    }
  }

  /** 当前账本的规则概览（含已删除标记；调用方按需过滤）。 */
  static async listOverview(db: relationalStore.RdbStore, bookId: string): Promise<RecurringRuleView[]> {
    try {
      const segments = await RdbRecurringRules.loadAmountSegments(db, bookId);
      const rows = await db.querySql(
        "SELECT id,name,kind,freq,anchor_local_date,timezone_id,auto_post,end_kind," +
        "CASE WHEN end_local_date IS NULL THEN '' ELSE end_local_date END,COALESCE(end_count,0)," +
        "status,CAST(paid_minor AS TEXT),currency_id,book_currency_id," +
        "CASE WHEN book_minor IS NULL THEN '' ELSE CAST(book_minor AS TEXT) END," +
        "CASE WHEN category_id IS NULL THEN '' ELSE category_id END," +
        "CASE WHEN account_id IS NULL THEN '' ELSE account_id END," +
        "CASE WHEN counter_account_id IS NULL THEN '' ELSE counter_account_id END," +
        "CASE WHEN spending_nature_id IS NULL THEN '' ELSE spending_nature_id END," +
        "include_in_budget,include_in_assets,balance_mode,note," +
        "CASE WHEN source_transaction_id IS NULL THEN '' ELSE source_transaction_id END," +
        "pending_count,posted_count,skipped_count,failed_count," +
        "CASE WHEN earliest_open_date IS NULL THEN '' ELSE earliest_open_date END," +
        "CASE WHEN last_posted_date IS NULL THEN '' ELSE last_posted_date END," +
        "deleted_at_ms IS NOT NULL,revision FROM v_recurring_rule_overview WHERE book_id=? ORDER BY name,id",
        [bookId]);
      const result: RecurringRuleView[] = [];
      try {
        while (rows.goToNextRow()) {
          result.push({
            id: rows.getString(0), revision: rows.getLong(31), amountSegments: segments.get(rows.getString(0)) ?? [],
            name: rows.getString(1), kind: toKind(rows.getString(2)),
            freq: toFreq(rows.getString(3)), anchorLocalDate: rows.getString(4), timezoneId: rows.getString(5),
            autoPost: rows.getLong(6) !== 0, endKind: toEndKind(rows.getString(7)), endLocalDate: rows.getString(8),
            endCount: rows.getLong(9), status: toRuleStatus(rows.getString(10)), paidMinor: rows.getString(11),
            currencyId: rows.getString(12), bookCurrencyId: rows.getString(13), bookMinor: rows.getString(14),
            categoryId: rows.getString(15), accountId: rows.getString(16), counterAccountId: rows.getString(17),
            spendingNatureId: rows.getString(18), includeInBudget: rows.getLong(19) !== 0,
            includeInAssets: rows.getLong(20) !== 0, balanceMode: rows.getString(21), note: rows.getString(22),
            sourceTransactionId: rows.getString(23), pendingCount: rows.getLong(24), postedCount: rows.getLong(25),
            skippedCount: rows.getLong(26), failedCount: rows.getLong(27), earliestOpenDate: rows.getString(28),
            lastPostedDate: rows.getString(29), deleted: rows.getLong(30) !== 0
          });
        }
      } finally { rows.close(); }
      return result;
    } catch (error) {
      Diag.error('RdbRecurringRules.listOverview', error);
      throw error as Error;
    }
  }

  private static async loadAmountSegments(db: relationalStore.RdbStore, bookId: string):
    Promise<Map<string, RecurringAmountSegment[]>> {
    try {
      const rows = await db.querySql('SELECT rule_id,effective_local_date,CAST(amount_minor AS TEXT) FROM recurring_amount_segments ' +
        'WHERE book_id=? ORDER BY rule_id,effective_local_date', [bookId]);
      const result: Map<string, RecurringAmountSegment[]> = new Map();
      try {
        while (rows.goToNextRow()) {
          const id = rows.getString(0);
          const segments = result.get(id) ?? [];
          segments.push({ effectiveLocalDate: rows.getString(1), amountMinor: rows.getString(2) });
          result.set(id, segments);
        }
      } finally { rows.close(); }
      return result;
    } catch (error) {
      Diag.error('RdbRecurringRules.loadAmountSegments', error);
      throw error as Error;
    }
  }

  static async saveAmountSegment(db: relationalStore.RdbStore, bookId: string, ruleId: string,
    segment: RecurringAmountSegment, expectedRevision: number, now: number): Promise<void> {
    try {
      const changed = await db.update({ revision: expectedRevision + 1, updated_at_ms: now },
        new relationalStore.RdbPredicates('recurring_rules').equalTo('id', ruleId).equalTo('book_id', bookId)
          .equalTo('revision', expectedRevision).isNull('deleted_at_ms').notEqualTo('status', 'ended'));
      if (changed !== 1) { throw new Error('RECURRING_RULE_CHANGED'); }
      const date = segment.effectiveLocalDate;
      await db.executeSql('INSERT INTO recurring_amount_segments(rule_id,book_id,effective_local_date,amount_minor) VALUES(?,?,?,?) ' +
        'ON CONFLICT(rule_id,effective_local_date) DO UPDATE SET amount_minor=excluded.amount_minor',
        [ruleId, bookId, date, Number(segment.amountMinor)]);
      // 报价可能已在事务外开始。仅使本生效段内仍用默认金额的未入账期次的旧报价失效。
      await db.executeSql("UPDATE recurring_occurrences SET revision=revision+1,updated_at_ms=? " +
        "WHERE rule_id=? AND book_id=? AND status IN ('pending','failed') AND amount_minor IS NULL " +
        "AND scheduled_local_date>=? AND NOT EXISTS(SELECT 1 FROM recurring_amount_segments s WHERE s.rule_id=? " +
        "AND s.book_id=? AND s.effective_local_date>? AND s.effective_local_date<=recurring_occurrences.scheduled_local_date)",
        [now, ruleId, bookId, date, ruleId, bookId, date]);
    } catch (error) {
      Diag.error('RdbRecurringRules.saveAmountSegment', error);
      throw error as Error;
    }
  }

  /** 规则标签 ID 列表。 */
  static async listRuleTags(db: relationalStore.RdbStore, ruleId: string): Promise<string[]> {
    try {
      const rows = await db.querySql('SELECT tag_id FROM recurring_rule_tags WHERE rule_id=? ORDER BY tag_id',
        [ruleId]);
      const result: string[] = [];
      try { while (rows.goToNextRow()) { result.push(rows.getString(0)); } } finally { rows.close(); }
      return result;
    } catch (error) {
      Diag.error('RdbRecurringRules.listRuleTags', error);
      throw error as Error;
    }
  }

  /** 为账本内全部启用规则生成到期（含当日）期次；已有同计划日期次跳过，返回新建数。 */
  static async materializeDueOccurrences(db: relationalStore.RdbStore, bookId: string,
    now: number): Promise<number> {
    try {
      const rules = await db.querySql(
        "SELECT id,freq,anchor_local_date,end_kind," +
        "CASE WHEN end_local_date IS NULL THEN '' ELSE end_local_date END,COALESCE(end_count,0),timezone_id " +
        "FROM recurring_rules WHERE book_id=? AND status='active' AND deleted_at_ms IS NULL", [bookId]);
      const schedules: RuleScheduleRow[] = [];
      try {
        while (rules.goToNextRow()) {
          schedules.push({ id: rules.getString(0), timezoneId: rules.getString(6), spec: {
            freq: toFreq(rules.getString(1)), anchorLocalDate: rules.getString(2),
            endKind: toEndKind(rules.getString(3)), endLocalDate: rules.getString(4), endCount: rules.getLong(5)
          } });
        }
      } finally { rules.close(); }
      let created = 0;
      for (const schedule of schedules) {
        let today: string;
        try { today = recurringDateInZone(now, schedule.timezoneId); }
        catch (error) {
          Diag.error('RdbRecurringRules.materializeDueOccurrences.timezone', error);
          continue;
        }
        const due = recurringDatesUpTo(schedule.spec, today, 500);
        if (due.length === 0) { continue; }
        const existing = await db.querySql(
          'SELECT scheduled_local_date FROM recurring_occurrences WHERE rule_id=?', [schedule.id]);
        const seen: Set<string> = new Set();
        try { while (existing.goToNextRow()) { seen.add(existing.getString(0)); } } finally { existing.close(); }
        for (const date of due) {
          if (seen.has(date)) { continue; }
          await db.insert('recurring_occurrences', {
            id: util.generateRandomUUID(), rule_id: schedule.id, book_id: bookId,
            scheduled_local_date: date, status: 'pending', created_at_ms: now, updated_at_ms: now
          });
          created++;
        }
      }
      return created;
    } catch (error) {
      Diag.error('RdbRecurringRules.materializeDueOccurrences', error);
      throw error as Error;
    }
  }

  private static occurrenceViewRows(db: relationalStore.RdbStore, where: string,
    args: string[]): Promise<RecurringOccurrenceView[]> {
    return (async (): Promise<RecurringOccurrenceView[]> => {
      const rows = await db.querySql(
        "SELECT occurrence_id,rule_id,name,kind,scheduled_local_date,status," +
        "CASE WHEN error_code IS NULL THEN '' ELSE error_code END," +
        "CASE WHEN amount_minor IS NULL THEN '' ELSE CAST(amount_minor AS TEXT) END," +
        "CASE WHEN actual_local_date IS NULL THEN '' ELSE actual_local_date END," +
        "CASE WHEN account_id IS NULL THEN '' ELSE account_id END," +
        "CASE WHEN transaction_id IS NULL THEN '' ELSE transaction_id END," +
        "rule_status,freq,anchor_local_date,timezone_id,auto_post,end_kind," +
        "CASE WHEN end_local_date IS NULL THEN '' ELSE end_local_date END,COALESCE(end_count,0)," +
        "CAST(effective_paid_minor AS TEXT),currency_id,book_currency_id," +
        "CASE WHEN effective_book_minor IS NULL THEN '' ELSE CAST(effective_book_minor AS TEXT) END," +
        "CASE WHEN category_id IS NULL THEN '' ELSE category_id END," +
        "CASE WHEN rule_account_id IS NULL THEN '' ELSE rule_account_id END," +
        "CASE WHEN counter_account_id IS NULL THEN '' ELSE counter_account_id END," +
        "CASE WHEN spending_nature_id IS NULL THEN '' ELSE spending_nature_id END," +
        "include_in_budget,include_in_assets,balance_mode,note," +
        "CASE WHEN source_transaction_id IS NULL THEN '' ELSE source_transaction_id END," +
        "CASE WHEN rule_deleted_at_ms IS NULL THEN 0 ELSE 1 END,occurrence_revision " +
        'FROM v_recurring_amount_occurrences WHERE ' + where + ' ORDER BY scheduled_local_date,occurrence_id', args);
      const result: RecurringOccurrenceView[] = [];
      try {
        while (rows.goToNextRow()) {
          result.push({
            occurrenceId: rows.getString(0), occurrenceRevision: rows.getLong(33), ruleId: rows.getString(1), ruleName: rows.getString(2),
            kind: toKind(rows.getString(3)), scheduledLocalDate: rows.getString(4),
            status: toOccurrenceStatus(rows.getString(5)), errorCode: rows.getString(6),
            amountMinor: rows.getString(7), actualLocalDate: rows.getString(8), accountId: rows.getString(9),
            transactionId: rows.getString(10), ruleStatus: toRuleStatus(rows.getString(11)),
            freq: toFreq(rows.getString(12)), anchorLocalDate: rows.getString(13), timezoneId: rows.getString(14),
            autoPost: rows.getLong(15) !== 0, endKind: toEndKind(rows.getString(16)),
            endLocalDate: rows.getString(17), endCount: rows.getLong(18), paidMinor: rows.getString(19),
            currencyId: rows.getString(20), bookCurrencyId: rows.getString(21), bookMinor: rows.getString(22),
            categoryId: rows.getString(23), ruleAccountId: rows.getString(24), counterAccountId: rows.getString(25),
            spendingNatureId: rows.getString(26), includeInBudget: rows.getLong(27) !== 0,
            includeInAssets: rows.getLong(28) !== 0, balanceMode: rows.getString(29), note: rows.getString(30),
            sourceTransactionId: rows.getString(31), ruleDeleted: rows.getLong(32) !== 0
          });
        }
      } finally { rows.close(); }
      return result;
    })();
  }

  /** 待处理与失败期次（「待确认」列表）。 */
  static async listOpenOccurrences(db: relationalStore.RdbStore,
    bookId: string): Promise<RecurringOccurrenceView[]> {
    try {
      return await RdbRecurringRules.occurrenceViewRows(db, "book_id=? AND status IN ('pending','failed')", [bookId]);
    } catch (error) {
      Diag.error('RdbRecurringRules.listOpenOccurrences', error);
      throw error as Error;
    }
  }

  /** 自动补记只处理已到期且实际记账日未推迟到将来的期次。 */
  static async listAutoPostDue(db: relationalStore.RdbStore, bookId: string,
    now: number, limit: number): Promise<RecurringOccurrenceView[]> {
    try {
      const rows = await RdbRecurringRules.occurrenceViewRows(db,
        "book_id=? AND status='pending' AND auto_post=1 AND rule_status='active' " +
        'AND rule_deleted_at_ms IS NULL', [bookId]);
      const due: RecurringOccurrenceView[] = [];
      for (const occurrence of rows) {
        try {
          if (!recurringOccurrenceDue(occurrence, now)) { continue; }
          due.push(occurrence);
          if (due.length === limit) { break; }
        } catch (error) {
          Diag.error('RdbRecurringRules.listAutoPostDue.timezone', error);
        }
      }
      return due;
    } catch (error) {
      Diag.error('RdbRecurringRules.listAutoPostDue', error);
      throw error as Error;
    }
  }

  /** 单条规则的期次历史（入账/跳过/失败，最新在后）。 */
  static async listRuleOccurrences(db: relationalStore.RdbStore,
    ruleId: string): Promise<RecurringOccurrenceView[]> {
    try {
      const result = await RdbRecurringRules.occurrenceViewRows(db, 'rule_id=?', [ruleId]);
      result.reverse();
      return result;
    } catch (error) {
      Diag.error('RdbRecurringRules.listRuleOccurrences', error);
      throw error as Error;
    }
  }

  /** 按交易找期次（详情页显示来源）。 */
  static async occurrenceByTransaction(db: relationalStore.RdbStore,
    transactionId: string): Promise<RecurringOccurrenceView | null> {
    try {
      const rows = await RdbRecurringRules.occurrenceViewRows(db, 'transaction_id=?', [transactionId]);
      return rows.length > 0 ? rows[0] : null;
    } catch (error) {
      Diag.error('RdbRecurringRules.occurrenceByTransaction', error);
      throw error as Error;
    }
  }

  /** 单个期次（确认面板）。 */
  static async occurrenceById(db: relationalStore.RdbStore,
    occurrenceId: string): Promise<RecurringOccurrenceView | null> {
    try {
      const rows = await RdbRecurringRules.occurrenceViewRows(db, 'occurrence_id=?', [occurrenceId]);
      return rows.length > 0 ? rows[0] : null;
    } catch (error) {
      Diag.error('RdbRecurringRules.occurrenceById', error);
      throw error as Error;
    }
  }

  /** 跳过一期（待处理或失败 → 已跳过）。 */
  static async skipOccurrence(db: relationalStore.RdbStore, occurrenceId: string, now: number): Promise<number> {
    try {
      return await db.update({ status: 'skipped', error_code: null, updated_at_ms: now },
        new relationalStore.RdbPredicates('recurring_occurrences').equalTo('id', occurrenceId)
          .in('status', ['pending', 'failed']));
    } catch (error) {
      Diag.error('RdbRecurringRules.skipOccurrence', error);
      throw error as Error;
    }
  }

  /** 恢复已跳过的期次为待处理。 */
  static async unskipOccurrence(db: relationalStore.RdbStore, occurrenceId: string, now: number): Promise<number> {
    try {
      return await db.update({ status: 'pending', updated_at_ms: now },
        new relationalStore.RdbPredicates('recurring_occurrences').equalTo('id', occurrenceId)
          .equalTo('status', 'skipped'));
    } catch (error) {
      Diag.error('RdbRecurringRules.unskipOccurrence', error);
      throw error as Error;
    }
  }

  /** 失败期次重试前清除错误状态（失败 → 待处理）。 */
  static async clearOccurrenceFailure(db: relationalStore.RdbStore, occurrenceId: string, now: number): Promise<number> {
    try {
      return await db.update({ status: 'pending', error_code: null, updated_at_ms: now },
        new relationalStore.RdbPredicates('recurring_occurrences').equalTo('id', occurrenceId)
          .equalTo('status', 'failed'));
    } catch (error) {
      Diag.error('RdbRecurringRules.clearOccurrenceFailure', error);
      throw error as Error;
    }
  }

  /** 标记失败并记录原因码。 */
  static async markOccurrenceFailed(db: relationalStore.RdbStore, occurrenceId: string,
    errorCode: string, now: number): Promise<number> {
    try {
      return await db.update({ status: 'failed', error_code: errorCode, updated_at_ms: now },
        new relationalStore.RdbPredicates('recurring_occurrences').equalTo('id', occurrenceId)
          .in('status', ['pending']));
    } catch (error) {
      Diag.error('RdbRecurringRules.markOccurrenceFailed', error);
      throw error as Error;
    }
  }

  /** 单期调整（金额/实际入账日/账户）；空串清除该调整。仅未入账期次可改。 */
  static async setOccurrenceAdjustments(db: relationalStore.RdbStore, occurrenceId: string,
    amountMinor: string, actualLocalDate: string, accountId: string, expectedRevision: number, now: number): Promise<number> {
    try {
      return await db.update({
        amount_minor: amountMinor.length > 0 ? Number(amountMinor) : null,
        actual_local_date: actualLocalDate.length > 0 ? actualLocalDate : null,
        account_id: accountId.length > 0 ? accountId : null,
        revision: expectedRevision + 1, updated_at_ms: now
      },
        new relationalStore.RdbPredicates('recurring_occurrences').equalTo('id', occurrenceId).equalTo('revision', expectedRevision)
          .in('status', ['pending', 'failed']));
    } catch (error) {
      Diag.error('RdbRecurringRules.setOccurrenceAdjustments', error);
      throw error as Error;
    }
  }

  /** 删除规则的未处理期次（计划变更时由工作区在重建前调用）。 */
  static async deletePendingOccurrences(db: relationalStore.RdbStore, ruleId: string): Promise<number> {
    try {
      return await db.delete(new relationalStore.RdbPredicates('recurring_occurrences')
        .equalTo('rule_id', ruleId).equalTo('status', 'pending'));
    } catch (error) {
      Diag.error('RdbRecurringRules.deletePendingOccurrences', error);
      throw error as Error;
    }
  }

  /** 入账成功后绑定交易并封口（待处理/失败 → 已入账）。 */
  static async postOccurrence(db: relationalStore.RdbStore, occurrenceId: string,
    transactionId: string, now: number): Promise<number> {
    try {
      return await db.update({ status: 'posted', transaction_id: transactionId, error_code: null,
        processed_at_ms: now, updated_at_ms: now },
        new relationalStore.RdbPredicates('recurring_occurrences').equalTo('id', occurrenceId)
          .in('status', ['pending', 'failed']));
    } catch (error) {
      Diag.error('RdbRecurringRules.postOccurrence', error);
      throw error as Error;
    }
  }
}
