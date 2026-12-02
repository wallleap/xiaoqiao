/** 信用卡分期：计划指令、期次生成与回看结构（V25）。 */

import { isValidLocalDate } from './RecurringEntry';
import { I18nText } from '../../utils/I18nText';

/** 手续费预览模式：免息、每期固定、一次性、按期手填。 */
export type InstallmentFeeMode = 'none' | 'per_period' | 'one_time' | 'manual';

/** 计划落库状态：启用中、已关闭。 */
export type InstallmentPlanStatus = 'active' | 'closed';

/** 计划展示状态：还款中、已还清（仍启用）、已关闭（v_installment_plans.plan_state）。 */
export type InstallmentPlanState = 'active' | 'settled' | 'closed';

/** 新建分期计划指令；来源消费、信用账户与币种须同属当前账本。 */
export interface InstallmentPlanInput {
  /** 已过账、计入余额的信用卡支出交易 ID。 */
  sourceTransactionId: string;
  /** 信用卡（liability）账户 ID。 */
  accountId: string;
  currencyId: string;
  /** 分期本金（最小单位正整数文本），须不大于来源支出金额。 */
  principalMinor: string;
  /** 期数 1..120；本金按最小单位均分，余数按固定顺序落到最前期次。 */
  totalPeriods: number;
  /** 首期还款日（YYYY-MM-DD）；月度锚点，短月塌缩到月末、后续回原还款日。 */
  firstDueLocalDate: string;
  feeMode: InstallmentFeeMode;
  /** 手续费（最小单位正整数文本）：none/manual 传空串；per_period/one_time 必填。仅作预览。 */
  feeMinor: string;
  /** 调整备注（银行调整后记录原因）。 */
  adjustmentNote: string;
}

/** 生成的期次切片（创建与调整重建共用）。 */
export interface InstallmentPeriodSlice {
  periodIndex: number;
  dueLocalDate: string;
  principalMinor: string;
  plannedFeeMinor: string;
}

/** 分期计划回看（v_installment_plans 单行）。 */
export interface InstallmentPlanView {
  id: string;
  bookId: string;
  sourceTransactionId: string;
  accountId: string;
  currencyId: string;
  principalMinor: string;
  totalPeriods: number;
  firstDueLocalDate: string;
  feeMode: InstallmentFeeMode;
  feeMinor: string;
  status: InstallmentPlanStatus;
  closedAtMs: number;
  adjustmentNote: string;
  createdAtMs: number;
  updatedAtMs: number;
  revision: number;
  allocatedMinor: string;
  remainingMinor: string;
  periodCount: number;
  paidPeriodCount: number;
  /** 最近未还清期次还款日；无则空串。 */
  nextDueLocalDate: string;
  /** 全部期次计划手续费合计（仅预览）。 */
  plannedFeeTotalMinor: string;
  planState: InstallmentPlanState;
  deleted: boolean;
}

/** 信用卡账户入口行：跨账本计划附账本标识（InstallmentPlanView + 账本名）。 */
export interface InstallmentAccountPlanView extends InstallmentPlanView {
  bookName: string;
  bookArchived: boolean;
}

/** 期次回看（v_installment_periods 单行）。 */
export interface InstallmentPeriodView {
  periodId: string;
  planId: string;
  periodIndex: number;
  dueLocalDate: string;
  periodPrincipalMinor: string;
  plannedFeeMinor: string;
  allocatedMinor: string;
  remainingMinor: string;
  periodRevision: number;
  planStatus: InstallmentPlanStatus;
  planState: InstallmentPlanState;
}

/** 还款分配回看（v_installment_allocations 单行）。 */
export interface InstallmentAllocationView {
  allocationId: string;
  planId: string;
  periodId: string;
  repaymentTransactionId: string;
  allocatedPrincipalMinor: string;
  operationId: string;
  note: string;
  allocationCreatedAtMs: number;
  periodIndex: number;
  dueLocalDate: string;
  repaymentOccurredAtMs: number;
  repaymentNote: string;
}

/** 提前结清预览：待还本金、未还清期次数与其计划费用。 */
export interface InstallmentSettlementPreview {
  remainingMinor: string;
  openPeriodCount: number;
  /** 未还清期次的计划手续费合计（未发生的计划费用）。 */
  openPlannedFeeMinor: string;
  nextDueLocalDate: string;
}

/** 分期详情「关联还款」候选：当前账本内已过账、转入该信用卡且尚有可分配金额的还款。 */
export interface InstallmentRepaymentCandidate {
  transactionId: string;
  occurredAtMs: number;
  note: string;
  /** 实际入卡金额（最小单位文本）。 */
  inMinor: string;
  /** 扣除已分配后剩余可分配金额（最小单位文本）。 */
  remainingMinor: string;
}

const MINOR_PATTERN: RegExp = /^\d+$/;
const MAX_MINOR: bigint = BigInt('9007199254740991');
const MAX_TOTAL_PERIODS: number = 120;

function parsePositiveMinor(text: string): bigint {
  if (!MINOR_PATTERN.test(text)) { throw new Error('INVALID_INSTALLMENT_PLAN'); }
  const value = BigInt(text);
  if (value <= BigInt(0) || value > MAX_MINOR) { throw new Error('INVALID_INSTALLMENT_PLAN'); }
  return value;
}

function toFeeMode(text: string): InstallmentFeeMode {
  if (text === 'per_period') { return 'per_period'; }
  if (text === 'one_time') { return 'one_time'; }
  if (text === 'manual') { return 'manual'; }
  return 'none';
}

export function toInstallmentFeeMode(text: string): InstallmentFeeMode {
  return toFeeMode(text);
}

export function toInstallmentPlanStatus(text: string): InstallmentPlanStatus {
  return text === 'closed' ? 'closed' : 'active';
}

export function toInstallmentPlanState(text: string): InstallmentPlanState {
  if (text === 'closed') { return 'closed'; }
  if (text === 'settled') { return 'settled'; }
  return 'active';
}

function daysInMonth(year: number, month: number): number {
  const table: number[] = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
  if (month < 1 || month > 12) { throw new Error('INVALID_INSTALLMENT_PLAN'); }
  if (month === 2 && (year % 4 === 0 && (year % 100 !== 0 || year % 400 === 0))) { return 29; }
  return table[month - 1];
}

function formatYmd(year: number, month: number, day: number): string {
  return (year < 10 ? '000' : year < 100 ? '00' : year < 1000 ? '0' : '') + year +
    '-' + (month < 10 ? '0' : '') + month + '-' + (day < 10 ? '0' : '') + day;
}

/** 第 index 期（1 起）还款日：自首期锚点按月步进，短月塌缩到月末、锚点日不变。 */
export function installmentDueDateAt(firstDueLocalDate: string, index: number): string {
  const anchorYear = Number(firstDueLocalDate.substring(0, 4));
  const anchorMonth = Number(firstDueLocalDate.substring(5, 7));
  const anchorDay = Number(firstDueLocalDate.substring(8, 10));
  const totalMonth = (anchorYear * 12 + anchorMonth - 1) + (index - 1);
  const year = Math.floor(totalMonth / 12);
  const month = totalMonth - year * 12 + 1;
  return formatYmd(year, month, Math.min(anchorDay, daysInMonth(year, month)));
}

/** 校验计划指令；返回规范化副本（去空白、金额形态、手续费模式组合）。 */
export function validateInstallmentPlan(input: InstallmentPlanInput): InstallmentPlanInput {
  const sourceTransactionId = input.sourceTransactionId.trim();
  const accountId = input.accountId.trim();
  const currencyId = input.currencyId.trim();
  if (sourceTransactionId.length === 0 || sourceTransactionId.length > 64 ||
    accountId.length === 0 || accountId.length > 64 ||
    currencyId.length === 0 || currencyId.length > 8) { throw new Error('INVALID_INSTALLMENT_PLAN'); }
  if (input.feeMode !== 'none' && input.feeMode !== 'per_period' &&
    input.feeMode !== 'one_time' && input.feeMode !== 'manual') {
    throw new Error('INVALID_INSTALLMENT_PLAN');
  }
  const totalPeriods = input.totalPeriods;
  if (!Number.isInteger(totalPeriods) || totalPeriods < 1 || totalPeriods > MAX_TOTAL_PERIODS) {
    throw new Error('INVALID_INSTALLMENT_PLAN');
  }
  const principal = parsePositiveMinor(input.principalMinor);
  if (principal < BigInt(totalPeriods)) { throw new Error('INVALID_INSTALLMENT_PLAN'); }
  const firstDueLocalDate = input.firstDueLocalDate.trim();
  if (!isValidLocalDate(firstDueLocalDate)) { throw new Error('INVALID_INSTALLMENT_PLAN'); }
  const feeMinor = input.feeMinor.trim();
  if (input.feeMode === 'none' || input.feeMode === 'manual') {
    if (feeMinor.length > 0) { throw new Error('INVALID_INSTALLMENT_PLAN'); }
  } else {
    parsePositiveMinor(feeMinor);
  }
  const adjustmentNote = input.adjustmentNote.trim();
  if (adjustmentNote.length > 500) { throw new Error('INVALID_INSTALLMENT_PLAN'); }
  return { sourceTransactionId: sourceTransactionId, accountId: accountId, currencyId: currencyId,
    principalMinor: input.principalMinor, totalPeriods: totalPeriods,
    firstDueLocalDate: firstDueLocalDate, feeMode: input.feeMode, feeMinor: feeMinor,
    adjustmentNote: adjustmentNote };
}

/** 生成全部期次切片：本金按最小单位均分，余数按固定顺序落到最前期次；手续费仅预览。 */
export function buildInstallmentPeriods(input: InstallmentPlanInput): InstallmentPeriodSlice[] {
  const plan = validateInstallmentPlan(input);
  const principal = BigInt(plan.principalMinor);
  const base = principal / BigInt(plan.totalPeriods);
  const remainder = Number(principal % BigInt(plan.totalPeriods));
  const result: InstallmentPeriodSlice[] = [];
  for (let index = 1; index <= plan.totalPeriods; index++) {
    const slicePrincipal = base + (index <= remainder ? BigInt(1) : BigInt(0));
    let plannedFee = BigInt(0);
    if (plan.feeMode === 'per_period') {
      plannedFee = BigInt(plan.feeMinor);
    } else if (plan.feeMode === 'one_time' && index === 1) {
      plannedFee = BigInt(plan.feeMinor);
    }
    result.push({ periodIndex: index, dueLocalDate: installmentDueDateAt(plan.firstDueLocalDate, index),
      principalMinor: slicePrincipal.toString(), plannedFeeMinor: plannedFee.toString() });
  }
  return result;
}

/** 分期相关错误码 → 用户可读文案；未知码原样返回。 */
export function installmentErrorText(code: string): string {
  const map: Record<string, Resource> = {
    'INVALID_INSTALLMENT_PLAN': $r('app.string.installment_error_invalid'),
    'INVALID_INSTALLMENT_ADJUSTMENT': $r('app.string.installment_error_adjustment_invalid'),
    'INVALID_INSTALLMENT_ALLOCATION': $r('app.string.installment_error_allocation_invalid'),
    'INSTALLMENT_PLAN_NOT_FOUND': $r('app.string.installment_error_plan_missing'),
    'INSTALLMENT_PLAN_CLOSED': $r('app.string.installment_error_plan_closed'),
    'INSTALLMENT_PLAN_CHANGED': $r('app.string.installment_error_plan_changed'),
    'INSTALLMENT_PLAN_HAS_PAYMENTS': $r('app.string.installment_error_plan_has_payments'),
    'INSTALLMENT_PERIOD_NOT_FOUND': $r('app.string.installment_error_period_missing'),
    'INSTALLMENT_ALLOCATION_NOT_FOUND': $r('app.string.installment_error_allocation_missing'),
    'INSTALLMENT_REPAYMENT_INVALID': $r('app.string.installment_error_repayment_invalid'),
    'INSTALLMENT_SOURCE_INVALID': $r('app.string.installment_error_source_invalid'),
    'INSTALLMENT_PRINCIPAL_EXCEEDS_SOURCE': $r('app.string.installment_error_principal_exceeds'),
    'INSTALLMENT_PLAN_ACCOUNT_INVALID': $r('app.string.installment_error_account_invalid'),
    'INSTALLMENT_SOURCE_ACCOUNT_MISMATCH': $r('app.string.installment_error_source_account_mismatch'),
    'INSTALLMENT_PLAN_IDENTITY_LOCKED': $r('app.string.installment_error_plan_locked'),
    'INSTALLMENT_PLAN_DELETED': $r('app.string.installment_error_plan_missing'),
    'INSTALLMENT_PERIOD_INDEX_EXCEEDED': $r('app.string.installment_error_invalid'),
    'INSTALLMENT_PERIOD_IDENTITY_LOCKED': $r('app.string.installment_error_period_locked'),
    'INSTALLMENT_PERIOD_BELOW_ALLOCATED': $r('app.string.installment_error_adjustment_invalid'),
    'INSTALLMENT_PERIOD_PLAN_MISSING': $r('app.string.installment_error_period_missing'),
    'INSTALLMENT_ALLOCATION_PLAN_UNAVAILABLE': $r('app.string.installment_error_plan_unavailable'),
    'INSTALLMENT_ALLOCATION_PERIOD_MISMATCH': $r('app.string.installment_error_period_mismatch'),
    'INSTALLMENT_REPAYMENT_ACCOUNT_MISMATCH': $r('app.string.installment_error_repayment_account_mismatch'),
    'INSTALLMENT_PERIOD_EXCEEDED': $r('app.string.installment_error_period_exceeded'),
    'INSTALLMENT_REPAYMENT_EXCEEDED': $r('app.string.installment_error_repayment_exceeded'),
    'INSTALLMENT_ALLOCATION_IMMUTABLE': $r('app.string.installment_error_allocation_immutable'),
    'INSTALLMENT_SOURCE_LOCKED': $r('app.string.installment_error_source_locked'),
    'INSTALLMENT_REPAYMENT_LOCKED': $r('app.string.installment_error_repayment_locked'),
    'INSTALLMENT_PERIOD_COUNT_MISMATCH': $r('app.string.installment_error_plan_changed'),
    'INSTALLMENT_PRINCIPAL_MISMATCH': $r('app.string.installment_error_plan_changed'),
    'LEDGER_BOOK_CHANGED': $r('app.string.installment_error_book_changed')
  };
  const resource = map[code];
  return resource !== undefined ? I18nText.get(resource) : code;
}
