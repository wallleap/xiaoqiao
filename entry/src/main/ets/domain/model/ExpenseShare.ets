import { I18nText } from '../../utils/I18nText';

/** 分摊成员上限：与拆分行一致，避免成员数失控；sort_order 0..N-1。 */
export const MAX_SHARE_MEMBERS: number = 20;

/** 分摊成员写入指令；本人份额可为 0（代付场景），他人份额须为正。 */
export interface ExpenseShareMemberInput {
  name: string;
  isSelf: boolean;
  /** 原币份额：非负整数文本；本人可为 0，他人须为正。 */
  shareMinor: string;
  /** 本位币份额：非负整数文本。 */
  bookShareMinor: string;
}

/** 详情／管理页展示的分摊成员及其收款状态。 */
export interface ExpenseShareMemberView {
  id: string;
  name: string;
  isSelf: boolean;
  /** 原币份额（最小单位整数文本）。 */
  shareMinor: string;
  /** 本位币份额（最小单位整数文本）。 */
  bookShareMinor: string;
  /** 已被存活退款映射冲减的原币金额（最小单位整数文本）。 */
  refundedMinor: string;
  /** 存活结算净收原币金额（最小单位整数文本）。 */
  netReceivedMinor: string;
  /** 待收原币金额（最小单位整数文本）。 */
  pendingMinor: string;
  /** 超收原币金额（最小单位整数文本）。 */
  overpaidMinor: string;
  sortOrder: number;
}

/** 结算方向：received 他人归还进来，returned 超收部分退回。 */
export type ShareSettlementDirection = 'received' | 'returned';

/** 记一笔成员结算。 */
export interface ExpenseShareSettlementInput {
  memberId: string;
  direction: ShareSettlementDirection;
  accountId: string;
  /** 原币金额：正整数文本。 */
  amountMinor: string;
  /** 本位币金额：非负整数文本；同币种时须与原币一致。 */
  bookMinor: string;
  occurredAtMs: number;
  localDate: string;
  /** 选填说明；空串表示无。 */
  note?: string;
}

/** 结算历史回看。 */
export interface ExpenseShareSettlementView {
  id: string;
  memberId: string;
  memberName: string;
  direction: string;
  accountId: string;
  accountName: string;
  currencyId: string;
  amountMinor: string;
  bookMinor: string;
  occurredAtMs: number;
  localDate: string;
  note: string;
  deleted: boolean;
  /** 乐观锁版本号；撤销时须匹配。 */
  version: number;
}

/** 退款在成员间的映射指令。 */
export interface ShareRefundAllocationInput {
  memberId: string;
  /** 原币金额：正整数文本。 */
  amountMinor: string;
  /** 本位币金额：非负整数文本。 */
  bookMinor: string;
}

/** 已保存退款成员映射的回看（编辑回款时回填）。 */
export interface ShareRefundAllocationView {
  memberId: string;
  amountMinor: string;
  bookMinor: string;
}

/** 记一笔成员结算的工作区命令；bookMinor 缺省时同币种取原币、跨币种按份额比例预填。 */
export interface ShareSettlementCommand {
  memberId: string;
  direction: ShareSettlementDirection;
  accountId: string;
  amountMinor: string;
  bookMinor?: string;
  occurredAtMs: number;
  localDate: string;
  offsetMinutes: number;
  note?: string;
}

/** 成员×明细行矩阵单元；lineId 为空串表示未拆分类的单行分配。 */
export interface ShareMemberAllocationInput {
  memberId: string;
  /** expense_category_lines 行 ID；未拆分类支出传空串（写库时转 NULL）。 */
  lineId: string;
  amountMinor: string;
  bookMinor: string;
}

/** 「我的 → 多人分摊」账目行汇总（当前账本）。 */
export interface ShareEntrySummary {
  id: string;
  currencyId: string;
  currencyCode: string;
  currencySymbol: string;
  /** 商家快照或分类名。 */
  title: string;
  localDate: string;
  occurredAtMs: number;
  paidMinor: string;
  /** 全员待收合计（原币，最小单位整数文本）。 */
  pendingMinor: string;
  memberCount: number;
  /** 已结清成员数（含本人）。 */
  settledCount: number;
}

/** 结算历史行（跨账目聚合，最新在前）。 */
export interface ShareSettlementHistoryItem {
  id: string;
  transactionId: string;
  memberName: string;
  /** 'received' | 'returned'。 */
  direction: string;
  currencyId: string;
  currencyCode: string;
  currencySymbol: string;
  amountMinor: string;
  localDate: string;
  occurredAtMs: number;
  accountName: string;
  entryTitle: string;
}

const MINOR_PATTERN: RegExp = /^\d+$/;
const MAX_MINOR: bigint = BigInt('9007199254740991');

function parseMinor(text: string, allowZero: boolean, code: string): bigint {
  if (!MINOR_PATTERN.test(text)) { throw new Error(code); }
  const value = BigInt(text);
  if (value > MAX_MINOR || (!allowZero && value <= BigInt(0))) { throw new Error(code); }
  return value;
}

/** 校验分摊成员集合：至少两人、恰一名本人、名称与金额形态合法；返回规范化副本。 */
export function validateShareMembers(members: ExpenseShareMemberInput[]): ExpenseShareMemberInput[] {
  if (members.length < 2 || members.length > MAX_SHARE_MEMBERS) { throw new Error('INVALID_EXPENSE_SHARE'); }
  const seen: Set<string> = new Set();
  let selfCount = 0;
  const result: ExpenseShareMemberInput[] = [];
  for (const member of members) {
    const name = member.name.trim();
    if (name.length === 0 || name.length > 40 || seen.has(name)) { throw new Error('INVALID_EXPENSE_SHARE'); }
    seen.add(name);
    if (member.isSelf) { selfCount++; }
    parseMinor(member.shareMinor, member.isSelf, 'INVALID_EXPENSE_SHARE');
    parseMinor(member.bookShareMinor, true, 'INVALID_EXPENSE_SHARE');
    result.push({ name: name, isSelf: member.isSelf, shareMinor: member.shareMinor, bookShareMinor: member.bookShareMinor });
  }
  if (selfCount !== 1) { throw new Error('SHARE_SELF_MISSING'); }
  return result;
}

/** 校验结算指令；返回规范化副本。 */
export function validateShareSettlement(input: ExpenseShareSettlementInput): ExpenseShareSettlementInput {
  const memberId = input.memberId.trim();
  const accountId = input.accountId.trim();
  if (memberId.length === 0 || accountId.length === 0 ||
    (input.direction !== 'received' && input.direction !== 'returned')) { throw new Error('INVALID_SHARE_SETTLEMENT'); }
  parseMinor(input.amountMinor, false, 'INVALID_SHARE_SETTLEMENT');
  parseMinor(input.bookMinor, true, 'INVALID_SHARE_SETTLEMENT');
  const note = (input.note || '').trim();
  if (note.length > 100) { throw new Error('INVALID_SHARE_SETTLEMENT'); }
  return { memberId: memberId, direction: input.direction, accountId: accountId, amountMinor: input.amountMinor,
    bookMinor: input.bookMinor, occurredAtMs: input.occurredAtMs, localDate: input.localDate, note: note };
}

/** 校验退款成员映射集合；返回规范化副本。 */
export function validateShareRefundAllocations(inputs: ShareRefundAllocationInput[]): ShareRefundAllocationInput[] {
  if (inputs.length === 0 || inputs.length > MAX_SHARE_MEMBERS) { throw new Error('INVALID_SHARE_REFUND'); }
  const seen: Set<string> = new Set();
  const result: ShareRefundAllocationInput[] = [];
  for (const input of inputs) {
    const memberId = input.memberId.trim();
    if (memberId.length === 0 || seen.has(memberId)) { throw new Error('INVALID_SHARE_REFUND'); }
    seen.add(memberId);
    parseMinor(input.amountMinor, false, 'INVALID_SHARE_REFUND');
    parseMinor(input.bookMinor, true, 'INVALID_SHARE_REFUND');
    result.push({ memberId: memberId, amountMinor: input.amountMinor, bookMinor: input.bookMinor });
  }
  return result;
}

/** 校验成员×明细行矩阵单元集合；返回规范化副本。 */
export function validateShareMemberAllocations(inputs: ShareMemberAllocationInput[]): ShareMemberAllocationInput[] {
  if (inputs.length === 0 || inputs.length > MAX_SHARE_MEMBERS * 20) { throw new Error('INVALID_EXPENSE_SHARE'); }
  const seen: Set<string> = new Set();
  const result: ShareMemberAllocationInput[] = [];
  for (const input of inputs) {
    const memberId = input.memberId.trim();
    const lineId = input.lineId.trim();
    if (memberId.length === 0 || seen.has(memberId + '\u0000' + lineId)) { throw new Error('INVALID_EXPENSE_SHARE'); }
    seen.add(memberId + '\u0000' + lineId);
    parseMinor(input.amountMinor, true, 'INVALID_EXPENSE_SHARE');
    parseMinor(input.bookMinor, true, 'INVALID_EXPENSE_SHARE');
    result.push({ memberId: memberId, lineId: lineId, amountMinor: input.amountMinor, bookMinor: input.bookMinor });
  }
  return result;
}

/** 分摊与结算相关错误的用户可读提示；未识别错误回退通用文案。 */
export function expenseShareError(error: Error): string {
  const code = error.message || '';
  if (code.includes('SHARE_MEMBER_SUM_MISMATCH')) { return I18nText.get($r('app.string.share_err_sum')); }
  if (code.includes('SHARE_SELF_MISSING')) { return I18nText.get($r('app.string.share_err_self_missing')); }
  if (code.includes('SHARE_MEMBER_EXCEEDS_PAID')) { return I18nText.get($r('app.string.share_err_exceeds')); }
  if (code.includes('SHARE_MEMBER_AMOUNT_LOCKED') || code.includes('SHARE_MEMBER_LOCKED') ||
    code.includes('SHARE_ALLOCATION_LOCKED')) { return I18nText.get($r('app.string.share_err_member_locked')); }
  if (code.includes('SHARE_MEMBER_RECOVERY_CONFLICT')) { return I18nText.get($r('app.string.share_err_recovery_conflict')); }
  if (code.includes('SHARE_SETTLEMENT_EXCEEDS_PENDING')) { return I18nText.get($r('app.string.share_err_settlement_exceeds')); }
  if (code.includes('SHARE_SETTLEMENT_CHANGED')) { return I18nText.get($r('app.string.share_err_changed')); }
  if (code.includes('SHARE_ACCOUNT_UNAVAILABLE')) { return I18nText.get($r('app.string.share_err_account')); }
  if (code.includes('SHARE_RETURN_EXCEEDS_RECEIVED')) { return I18nText.get($r('app.string.share_err_return_exceeds')); }
  if (code.includes('SHARE_SETTLEMENT_CURRENCY_MISMATCH')) { return I18nText.get($r('app.string.share_err_currency')); }
  if (code.includes('SHARE_SETTLEMENT_IMMUTABLE') || code.includes('SHARE_REFUND_IMMUTABLE') ||
    code.includes('SHARE_ALLOCATION_IMMUTABLE')) { return I18nText.get($r('app.string.share_err_immutable')); }
  if (code.includes('SHARE_ALLOCATION_INCOMPLETE') || code.includes('SHARE_REFUND_INCOMPLETE')) {
    return I18nText.get($r('app.string.share_err_incomplete'));
  }
  if (code.includes('SHARE_REFUND_EXCEEDS_SHARE') || code.includes('SHARE_REFUND_EXCEEDS_RECOVERY') ||
    code.includes('SHARE_ALLOCATION_EXCEEDS_LINE') || code.includes('SHARE_ALLOCATION_EXCEEDS_MEMBER')) {
    return I18nText.get($r('app.string.share_err_allocation_exceeds'));
  }
  if (code.includes('EXPENSE_HAS_SHARE_SETTLEMENTS')) { return I18nText.get($r('app.string.share_err_expense_settled')); }
  if (code.includes('INVALID_SHARE_SETTLEMENT') || code.includes('INVALID_SHARE_REFUND') ||
    code.includes('INVALID_EXPENSE_SHARE')) { return I18nText.get($r('app.string.share_err_invalid')); }
  return I18nText.get($r('app.string.share_err_invalid'));
}
