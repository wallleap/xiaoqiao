/** 周期记账：规则指令/回看结构与计划日展开契约（V24）。 */

import { I18nText } from '../../utils/I18nText';

/** 重复频率：每周、每月、每年。 */
export type RecurringFreq = 'weekly' | 'monthly' | 'yearly';

/** 结束方式：长期、截至日期、固定次数。 */
export type RecurringEndKind = 'never' | 'until_date' | 'count';

/** 规则生命周期：启用中、暂停、已结束。 */
export type RecurringRuleStatus = 'active' | 'paused' | 'ended';

/** 期次状态：待处理、已入账、已跳过、失败。 */
export type RecurringOccurrenceStatus = 'pending' | 'posted' | 'skipped' | 'failed';

/** 首版模板支持的账目类型：普通支出、收入、转账。 */
export type RecurringKind = 'expense' | 'income' | 'transfer';

/** 规则写入指令；bookMinor 跨币种时可传空串（入账时按汇率快照补齐）。 */
export interface RecurringRuleInput {
  name: string;
  kind: RecurringKind;
  /** 分类 ID；可为空串。 */
  categoryId: string;
  currencyId: string;
  /** 原币金额（最小单位正整数文本）。 */
  paidMinor: string;
  bookCurrencyId: string;
  /** 本位币金额（最小单位非负整数文本；同币种须与原币一致）。 */
  bookMinor: string;
  /** 结算账户 ID；可为空串（无账户收支）。 */
  accountId: string;
  /** 转账对方账户 ID；仅转账非空。 */
  counterAccountId: string;
  spendingNatureId: string;
  includeInBudget: boolean;
  includeInAssets: boolean;
  /** 'apply' | 'preserve'。 */
  balanceMode: string;
  note: string;
  freq: RecurringFreq;
  /** 首个计划日（YYYY-MM-DD）；月/年规则的日参数由它推导。 */
  anchorLocalDate: string;
  timezoneId: string;
  /** 到期执行方式：true 打开应用后自动补记，false 待我确认。 */
  autoPost: boolean;
  endKind: RecurringEndKind;
  endLocalDate: string;
  endCount: number;
  tagIds: string[];
}

/** 计划展开用的调度规格（规则行或编辑中表单均可构造）。 */
export interface RecurringScheduleSpec {
  freq: RecurringFreq;
  anchorLocalDate: string;
  endKind: RecurringEndKind;
  endLocalDate: string;
  endCount: number;
}

/** 「我的 → 周期记账」列表行；计数由 v_recurring_rule_overview 聚合。 */
export interface RecurringRuleView extends RecurringScheduleSpec {
  id: string;
  revision: number;
  amountSegments: RecurringAmountSegment[];
  name: string;
  kind: RecurringKind;
  timezoneId: string;
  autoPost: boolean;
  status: RecurringRuleStatus;
  currencyId: string;
  paidMinor: string;
  bookCurrencyId: string;
  bookMinor: string;
  categoryId: string;
  accountId: string;
  counterAccountId: string;
  spendingNatureId: string;
  includeInBudget: boolean;
  includeInAssets: boolean;
  balanceMode: string;
  note: string;
  sourceTransactionId: string;
  pendingCount: number;
  postedCount: number;
  skippedCount: number;
  failedCount: number;
  /** 最早未完成期次（待处理或失败）计划日；无则空串。 */
  earliestOpenDate: string;
  /** 最近已入账期次计划日；无则空串。 */
  lastPostedDate: string;
  deleted: boolean;
}

export interface RecurringAmountSegment {
  effectiveLocalDate: string;
  amountMinor: string;
}

/** 预览金额使用与数据库相同的规则：取不晚于计划日的最近一个生效段。 */
export function recurringAmountOnDate(base: string, segments: RecurringAmountSegment[], date: string): string {
  let effective = '';
  let amount = base;
  for (const segment of segments) {
    if (segment.effectiveLocalDate <= date && segment.effectiveLocalDate >= effective) {
      effective = segment.effectiveLocalDate;
      amount = segment.amountMinor;
    }
  }
  return amount;
}

/** 期次回看（v_recurring_occurrences 单行）；含确认面板所需模板快照。 */
export interface RecurringOccurrenceView {
  occurrenceId: string;
  occurrenceRevision: number;
  ruleId: string;
  ruleName: string;
  kind: RecurringKind;
  scheduledLocalDate: string;
  status: RecurringOccurrenceStatus;
  errorCode: string;
  /** 单期金额调整；无则空串。 */
  amountMinor: string;
  /** 单期实际入账日调整；无则空串。 */
  actualLocalDate: string;
  /** 单期账户调整；无则空串。 */
  accountId: string;
  transactionId: string;
  ruleStatus: RecurringRuleStatus;
  freq: RecurringFreq;
  anchorLocalDate: string;
  timezoneId: string;
  autoPost: boolean;
  endKind: RecurringEndKind;
  endLocalDate: string;
  endCount: number;
  /** 模板原币金额（最小单位整数文本）。 */
  paidMinor: string;
  currencyId: string;
  bookCurrencyId: string;
  bookMinor: string;
  categoryId: string;
  ruleAccountId: string;
  counterAccountId: string;
  spendingNatureId: string;
  includeInBudget: boolean;
  includeInAssets: boolean;
  balanceMode: string;
  note: string;
  sourceTransactionId: string;
  /** 规则是否已软删除：删除后未处理期次不再执行，仅保留历史。 */
  ruleDeleted: boolean;
}

const MINOR_PATTERN: RegExp = /^\d+$/;
const MAX_MINOR: bigint = BigInt('9007199254740991');
const DATE_PATTERN: RegExp = /^\d{4}-\d{2}-\d{2}$/;
const DAY_MS: number = 86400000;
/** 展开迭代上限：约 38 年周规则，防御死循环。 */
const SCHEDULE_ITERATION_CAP: number = 2000;

function parsePositiveMinor(text: string): bigint {
  if (!MINOR_PATTERN.test(text)) { throw new Error('RECURRING_AMOUNT_INVALID'); }
  const value = BigInt(text);
  if (value <= BigInt(0) || value > MAX_MINOR) { throw new Error('RECURRING_AMOUNT_INVALID'); }
  return value;
}

function parseNonNegativeMinor(text: string): bigint {
  if (!MINOR_PATTERN.test(text)) { throw new Error('RECURRING_BOOK_AMOUNT_INVALID'); }
  const value = BigInt(text);
  if (value > MAX_MINOR) { throw new Error('RECURRING_BOOK_AMOUNT_INVALID'); }
  return value;
}

/** 本地日期合法性：YYYY-MM-DD 且为真实日历日。 */
export function isValidLocalDate(text: string): boolean {
  if (!DATE_PATTERN.test(text)) { return false; }
  const year = Number(text.substring(0, 4));
  const month = Number(text.substring(5, 7));
  const day = Number(text.substring(8, 10));
  if (month < 1 || month > 12 || day < 1) { return false; }
  return day <= daysInMonth(year, month);
}

function recurringZonedWallTime(epochMs: number, timezoneId: string): string {
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone: timezoneId, year: 'numeric', month: '2-digit', day: '2-digit',
    hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23'
  }).formatToParts(new Date(epochMs));
  const values = new Map<string, string>();
  for (const part of parts) { values.set(part.type, part.value); }
  return (values.get('year') || '').padStart(4, '0') + '-' + values.get('month') + '-' + values.get('day') +
    'T' + values.get('hour') + ':' + values.get('minute') + ':' + values.get('second');
}

export function recurringDateInZone(epochMs: number, timezoneId: string): string {
  return recurringZonedWallTime(epochMs, timezoneId).slice(0, 10);
}

export function recurringOccurrenceDue(occurrence: RecurringOccurrenceView, epochMs: number): boolean {
  const today = recurringDateInZone(epochMs, occurrence.timezoneId);
  return occurrence.scheduledLocalDate <= today && occurrence.actualLocalDate <= today;
}

export interface RecurringPostingTime {
  occurredAtMs: number;
  offsetMinutes: number;
}

/** Resolve local noon in the rule's timezone. Noon avoids ordinary DST transitions. */
export function recurringPostingTime(localDate: string, timezoneId: string): RecurringPostingTime {
  const localNoon = localDate + 'T12:00:00';
  const nominalMs = Date.parse(localNoon + 'Z');
  let occurredAtMs = nominalMs;
  for (let attempt = 0; attempt < 3; attempt++) {
    const actual = recurringZonedWallTime(occurredAtMs, timezoneId);
    if (actual === localNoon) {
      const offsetMinutes = (nominalMs - occurredAtMs) / 60000;
      if (Number.isInteger(offsetMinutes) && Math.abs(offsetMinutes) <= 840) {
        return { occurredAtMs: occurredAtMs, offsetMinutes: offsetMinutes };
      }
      break;
    }
    occurredAtMs += nominalMs - Date.parse(actual + 'Z');
  }
  throw new Error('INVALID_RECURRING_RULE');
}

function daysInMonth(year: number, month: number): number {
  const table: number[] = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
  if (month < 1 || month > 12) { throw new Error('INVALID_RECURRING_RULE'); }
  if (month === 2 && (year % 4 === 0 && (year % 100 !== 0 || year % 400 === 0))) { return 29; }
  return table[month - 1];
}

function isoToOrd(text: string): number {
  const year = Number(text.substring(0, 4));
  const month = Number(text.substring(5, 7));
  const day = Number(text.substring(8, 10));
  return Math.floor(Date.UTC(year, month - 1, day) / DAY_MS);
}

function ordToIso(ord: number): string {
  const utc = new Date(ord * DAY_MS);
  const year = utc.getUTCFullYear();
  const month = utc.getUTCMonth() + 1;
  const day = utc.getUTCDate();
  return (year < 10 ? '000' : year < 100 ? '00' : year < 1000 ? '0' : '') + year +
    '-' + (month < 10 ? '0' : '') + month + '-' + (day < 10 ? '0' : '') + day;
}

/** 第 index 个计划日（index 0 = 锚点）：较短月份塌缩到月末、锚点日参数不变。 */
function scheduledDateAt(freq: RecurringFreq, anchorLocalDate: string, index: number): string {
  if (freq === 'weekly') { return ordToIso(isoToOrd(anchorLocalDate) + index * 7); }
  const anchorYear = Number(anchorLocalDate.substring(0, 4));
  const anchorMonth = Number(anchorLocalDate.substring(5, 7));
  const anchorDay = Number(anchorLocalDate.substring(8, 10));
  if (freq === 'yearly') {
    const year = anchorYear + index;
    return formatYmd(year, anchorMonth, Math.min(anchorDay, daysInMonth(year, anchorMonth)));
  }
  const totalMonth = (anchorYear * 12 + anchorMonth - 1) + index;
  const year = Math.floor(totalMonth / 12);
  const month = totalMonth - year * 12 + 1;
  return formatYmd(year, month, Math.min(anchorDay, daysInMonth(year, month)));
}

function formatYmd(year: number, month: number, day: number): string {
  return (year < 10 ? '000' : year < 100 ? '00' : year < 1000 ? '0' : '') + year +
    '-' + (month < 10 ? '0' : '') + month + '-' + (day < 10 ? '0' : '') + day;
}

/** 校验规则指令；返回规范化副本（去空白、金额形态、结束条件一致性）。 */
export function validateRecurringRule(input: RecurringRuleInput): RecurringRuleInput {
  const name = input.name.trim();
  if (name.length === 0) { throw new Error('RECURRING_NAME_REQUIRED'); }
  if (name.length > 40) { throw new Error('RECURRING_NAME_TOO_LONG'); }
  if (input.kind !== 'expense' && input.kind !== 'income' && input.kind !== 'transfer') {
    throw new Error('RECURRING_KIND_INVALID');
  }
  if (input.freq !== 'weekly' && input.freq !== 'monthly' && input.freq !== 'yearly') {
    throw new Error('RECURRING_FREQ_INVALID');
  }
  if (input.balanceMode !== 'apply' && input.balanceMode !== 'preserve') {
    throw new Error('RECURRING_BALANCE_MODE_INVALID');
  }
  const currencyId = input.currencyId.trim();
  const bookCurrencyId = input.bookCurrencyId.trim();
  if (currencyId.length === 0 || bookCurrencyId.length === 0) { throw new Error('RECURRING_CURRENCY_REQUIRED'); }
  const paid = parsePositiveMinor(input.paidMinor);
  const bookText = input.bookMinor.trim();
  if (currencyId === bookCurrencyId) {
    if (parseNonNegativeMinor(bookText) !== paid) { throw new Error('RECURRING_RULE_BOOK_MISMATCH'); }
  } else if (bookText.length > 0) {
    parseNonNegativeMinor(bookText);
  }
  const anchorLocalDate = input.anchorLocalDate.trim();
  if (!isValidLocalDate(anchorLocalDate)) { throw new Error('RECURRING_ANCHOR_DATE_INVALID'); }
  const timezoneId = input.timezoneId.trim();
  if (timezoneId.length === 0 || timezoneId.length > 64) { throw new Error('RECURRING_TIMEZONE_REQUIRED'); }
  const endLocalDate = input.endLocalDate.trim();
  if (input.endKind === 'until_date') {
    if (!isValidLocalDate(endLocalDate)) { throw new Error('RECURRING_END_DATE_INVALID'); }
    if (endLocalDate < anchorLocalDate) { throw new Error('RECURRING_RULE_END_BEFORE_ANCHOR'); }
  } else if (endLocalDate.length > 0) { throw new Error('RECURRING_END_DATE_UNEXPECTED'); }
  let endCount = input.endCount;
  if (input.endKind === 'count') {
    if (!Number.isInteger(endCount) || endCount < 1 || endCount > 1000) { throw new Error('RECURRING_END_COUNT_INVALID'); }
  } else { endCount = 0; }
  if (input.kind === 'transfer') {
    if (input.accountId.trim().length === 0 || input.counterAccountId.trim().length === 0 ||
      input.accountId.trim() === input.counterAccountId.trim()) { throw new Error('RECURRING_TRANSFER_ACCOUNTS_INVALID'); }
  } else if (input.counterAccountId.trim().length > 0) { throw new Error('RECURRING_COUNTER_ACCOUNT_UNEXPECTED'); }
  const note = input.note.trim();
  if (note.length > 500) { throw new Error('RECURRING_NOTE_TOO_LONG'); }
  const seen: Set<string> = new Set();
  const tagIds: string[] = [];
  for (const raw of input.tagIds) {
    const tagId = raw.trim();
    if (tagId.length === 0 || seen.has(tagId)) { throw new Error('RECURRING_TAG_INVALID'); }
    seen.add(tagId);
    tagIds.push(tagId);
  }
  return { name: name, kind: input.kind, categoryId: input.categoryId.trim(), currencyId: currencyId,
    paidMinor: input.paidMinor, bookCurrencyId: bookCurrencyId, bookMinor: bookText,
    accountId: input.accountId.trim(), counterAccountId: input.counterAccountId.trim(),
    spendingNatureId: input.spendingNatureId.trim(), includeInBudget: input.includeInBudget,
    includeInAssets: input.includeInAssets, balanceMode: input.balanceMode, note: note,
    freq: input.freq, anchorLocalDate: anchorLocalDate, timezoneId: timezoneId, autoPost: input.autoPost,
    endKind: input.endKind, endLocalDate: endLocalDate, endCount: endCount, tagIds: tagIds };
}

/** 期次是否落在结束条件内：count 按锚点起算的期序，until_date 含当日。 */
function withinEnd(spec: RecurringScheduleSpec, index: number, date: string): boolean {
  if (spec.endKind === 'count') { return index < spec.endCount; }
  if (spec.endKind === 'until_date') { return date <= spec.endLocalDate; }
  return true;
}

/** 自 fromLocalDate（含）起的计划日升序序列，至多 maxCount 个，须在结束条件内。 */
export function recurringDatesFrom(spec: RecurringScheduleSpec, fromLocalDate: string,
  maxCount: number): string[] {
  const result: string[] = [];
  for (let index = 0; index < SCHEDULE_ITERATION_CAP; index++) {
    const date = scheduledDateAt(spec.freq, spec.anchorLocalDate, index);
    if (date < fromLocalDate) { continue; }
    if (!withinEnd(spec, index, date)) { break; }
    result.push(date);
    if (result.length >= maxCount) { break; }
  }
  return result;
}

/** 自锚点（含）起、计划日不晚于 toLocalDate 的升序序列，至多 maxCount 个。 */
export function recurringDatesUpTo(spec: RecurringScheduleSpec, toLocalDate: string,
  maxCount: number): string[] {
  const result: string[] = [];
  for (let index = 0; index < SCHEDULE_ITERATION_CAP; index++) {
    const date = scheduledDateAt(spec.freq, spec.anchorLocalDate, index);
    if (date > toLocalDate) { break; }
    if (!withinEnd(spec, index, date)) { break; }
    result.push(date);
    if (result.length >= maxCount) { break; }
  }
  return result;
}

/** 未来预览：计划日严格晚于 afterLocalDate 的前 maxCount 个。 */
export function nextRecurringDates(spec: RecurringScheduleSpec, afterLocalDate: string,
  maxCount: number): string[] {
  const dates = recurringDatesFrom(spec, afterLocalDate, maxCount + 1);
  const result: string[] = [];
  for (const date of dates) {
    if (date > afterLocalDate) { result.push(date); }
    if (result.length >= maxCount) { break; }
  }
  return result;
}

/** 频率的可读描述：每周 / 每月 N 日 / 每年 M-D（与 transferPurposeLabel 同一模式）。 */
export function recurringFreqText(freq: RecurringFreq, anchorLocalDate: string): string {
  if (freq === 'weekly') { return I18nText.get($r('app.string.recurring_freq_weekly')); }
  const month = Number(anchorLocalDate.substring(5, 7));
  const day = Number(anchorLocalDate.substring(8, 10));
  return freq === 'yearly' ?
    I18nText.format($r('app.string.recurring_freq_yearly'), month, day) :
    I18nText.format($r('app.string.recurring_freq_monthly'), day);
}

/** 确认入账/规则操作失败码的本地化提示；未知码显示原码便于反馈。 */
export function recurringErrorText(code: string): string {
  const map: Record<string, Resource> = {
    'RECURRING_RATE_REQUIRED': $r('app.string.recurring_error_rate_required'),
    'RECURRING_ACCOUNT_CURRENCY': $r('app.string.recurring_error_account_currency'),
    'RECURRING_COUNTER_CURRENCY': $r('app.string.recurring_error_counter_currency'),
    'RECURRING_CATEGORY_REQUIRED': $r('app.string.recurring_error_category_required'),
    'RECURRING_RULE_TRANSFER_ACCOUNTS_REQUIRED': $r('app.string.recurring_error_transfer_accounts'),
    'ACCOUNT_UNAVAILABLE': $r('app.string.recurring_error_account_unavailable'),
    'TAG_UNAVAILABLE': $r('app.string.recurring_error_tag_unavailable'),
    'RECURRING_OCCURRENCE_CHANGED': $r('app.string.recurring_error_occurrence_changed'),
    'RECURRING_AMOUNT_DATE_INVALID': $r('app.string.recurring_amount_date_invalid'),
    'RECURRING_RULE_CHANGED': $r('app.string.recurring_amount_rule_changed'),
    'OCCURRENCE_ALREADY_PROCESSED': $r('app.string.recurring_error_processed'),
    'OCCURRENCE_NOT_SKIPPED': $r('app.string.recurring_error_not_skipped'),
    'OCCURRENCE_NOT_FOUND': $r('app.string.recurring_error_occurrence_missing'),
    'RECURRING_RULE_NOT_FOUND': $r('app.string.recurring_error_rule_missing'),
    'RECURRING_RULE_DELETED': $r('app.string.recurring_error_rule_deleted'),
    'RECURRING_RULE_BOOK_MISMATCH': $r('app.string.recurring_error_book_mismatch'),
    'RECURRING_RULE_END_BEFORE_ANCHOR': $r('app.string.recurring_error_end_before_anchor'),
    'RECURRING_NAME_REQUIRED': $r('app.string.recurring_error_name_required'),
    'RECURRING_NAME_TOO_LONG': $r('app.string.recurring_error_name_too_long'),
    'RECURRING_KIND_INVALID': $r('app.string.recurring_error_kind_invalid'),
    'RECURRING_FREQ_INVALID': $r('app.string.recurring_error_freq_invalid'),
    'RECURRING_BALANCE_MODE_INVALID': $r('app.string.recurring_error_balance_invalid'),
    'RECURRING_CURRENCY_REQUIRED': $r('app.string.recurring_error_currency_required'),
    'RECURRING_AMOUNT_INVALID': $r('app.string.recurring_error_amount_invalid'),
    'RECURRING_BOOK_AMOUNT_INVALID': $r('app.string.recurring_error_book_amount_invalid'),
    'RECURRING_ANCHOR_DATE_INVALID': $r('app.string.recurring_error_anchor_invalid'),
    'RECURRING_TIMEZONE_REQUIRED': $r('app.string.recurring_error_timezone_required'),
    'RECURRING_END_DATE_INVALID': $r('app.string.recurring_error_end_date_invalid'),
    'RECURRING_END_DATE_UNEXPECTED': $r('app.string.recurring_error_end_date_unexpected'),
    'RECURRING_END_COUNT_INVALID': $r('app.string.recurring_error_end_count'),
    'RECURRING_TRANSFER_ACCOUNTS_INVALID': $r('app.string.recurring_error_transfer_accounts'),
    'RECURRING_COUNTER_ACCOUNT_UNEXPECTED': $r('app.string.recurring_error_counter_unexpected'),
    'RECURRING_NOTE_TOO_LONG': $r('app.string.recurring_error_note_too_long'),
    'RECURRING_TAG_INVALID': $r('app.string.recurring_error_tag_invalid'),
    'INVALID_RECURRING_RULE': $r('app.string.recurring_error_invalid'),
    'LEDGER_BOOK_CHANGED': $r('app.string.recurring_error_book_changed')
  };
  const resource = map[code];
  if (resource !== undefined) { return I18nText.get(resource); }
  // 未知错误（含 SQLite 原始异常）不外泄技术细节；完整错误已在调用方写入 Diag 日志。
  return code.length === 0 ? '' : I18nText.get($r('app.string.recurring_error_save_failed'));
}
