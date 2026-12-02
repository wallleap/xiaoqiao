import { I18nText } from '../../utils/I18nText';

/** 拆分类明细上限：与标签一致，避免行数失控；sort_order 0..N-1。 */
export const MAX_EXPENSE_LINES: number = 20;

/** 小票／编辑器展示的一条分类明细；旧账隐式单行的 id 为空字符串。 */
export interface ExpenseLineView {
  /** expense_category_lines 行 ID；未拆分旧账的隐式单行为空字符串。 */
  id: string;
  categoryId: string;
  categoryName: string;
  /** 原币实付份额（最小单位整数文本）。 */
  amountMinor: string;
  /** 本位币份额（最小单位整数文本）。 */
  bookMinor: string;
  /** 该行已被存活回款分配冲减的原币金额（最小单位整数文本）。 */
  refundedMinor: string;
  note: string;
  sortOrder: number;
}

/** 写入一行分类明细；排序由数组顺序决定，首行分类即父交易主分类。 */
export interface ExpenseLineInput {
  categoryId: string;
  /** 原币份额：正整数文本。 */
  amountMinor: string;
  /** 本位币份额：非负整数文本；同币种时须与原币一致。 */
  bookMinor: string;
  /** 选填说明；空串表示无。 */
  note?: string;
}

/** 回款在某条分类明细上的分配（详情回看）。 */
export interface RecoveryLineAllocationView {
  lineId: string;
  categoryId: string;
  categoryName: string;
  amountMinor: string;
  bookMinor: string;
}

/** 回款分配合令：lineId 必须属于同一笔支出的明细行。 */
export interface RecoveryLineAllocationInput {
  lineId: string;
  /** 分配原币金额：正整数文本。 */
  amountMinor: string;
  /** 分配本位币金额：非负整数文本。 */
  bookMinor: string;
}

/** 校验写入的明细行集合；返回规范化副本。undefined 原样透传（更新时表示不改）；空数组表示清除全部明细。 */
export function validateExpenseLineInputs(lines: ExpenseLineInput[] | undefined): ExpenseLineInput[] | undefined {
  if (lines === undefined) { return undefined; }
  if (lines.length > MAX_EXPENSE_LINES) { throw new Error('INVALID_EXPENSE_LINES'); }
  const seen: Set<string> = new Set();
  const result: ExpenseLineInput[] = [];
  for (const line of lines) {
    const categoryId = line.categoryId.trim();
    if (categoryId.length === 0 || seen.has(categoryId)) { throw new Error('INVALID_EXPENSE_LINES'); }
    seen.add(categoryId);
    if (!/^\d+$/.test(line.amountMinor) || !/^\d+$/.test(line.bookMinor) ||
      BigInt(line.amountMinor) <= BigInt(0) || BigInt(line.amountMinor) > BigInt('9007199254740991') ||
      BigInt(line.bookMinor) > BigInt('9007199254740991')) {
      throw new Error('INVALID_EXPENSE_LINES');
    }
    const note = (line.note || '').trim();
    if (note.length > 100) { throw new Error('INVALID_EXPENSE_LINES'); }
    result.push({ categoryId: categoryId, amountMinor: line.amountMinor, bookMinor: line.bookMinor, note: note });
  }
  return result;
}

/** 校验回款分配合令；返回规范化副本。 */
export function validateRecoveryLineAllocations(inputs: RecoveryLineAllocationInput[] | undefined):
  RecoveryLineAllocationInput[] | undefined {
  if (inputs === undefined) { return undefined; }
  if (inputs.length === 0 || inputs.length > MAX_EXPENSE_LINES) { throw new Error('INVALID_RECOVERY_ALLOCATION'); }
  const seen: Set<string> = new Set();
  const result: RecoveryLineAllocationInput[] = [];
  for (const input of inputs) {
    const lineId = input.lineId.trim();
    if (lineId.length === 0 || seen.has(lineId)) { throw new Error('INVALID_RECOVERY_ALLOCATION'); }
    seen.add(lineId);
    if (!/^\d+$/.test(input.amountMinor) || !/^\d+$/.test(input.bookMinor) ||
      BigInt(input.amountMinor) <= BigInt(0) || BigInt(input.amountMinor) > BigInt('9007199254740991') ||
      BigInt(input.bookMinor) > BigInt('9007199254740991')) {
      throw new Error('INVALID_RECOVERY_ALLOCATION');
    }
    result.push({ lineId: lineId, amountMinor: input.amountMinor, bookMinor: input.bookMinor });
  }
  return result;
}

/** 拆分类与回款分配相关错误的用户可读提示；未识别错误回退通用文案。 */
export function expenseLineError(error: Error): string {
  const code = error.message || '';
  if (code.includes('EXPENSE_LINE_RECOVERY_CONFLICT')) { return I18nText.get($r('app.string.split_err_recovery_conflict')); }
  if (code.includes('EXPENSE_LINE_HAS_ALLOCATIONS') || code.includes('RECOVERY_ALLOCATION_PENDING')) {
    return I18nText.get($r('app.string.split_err_recovery_pending'));
  }
  if (code.includes('EXPENSE_LINE_CATEGORY_DELETED')) { return I18nText.get($r('app.string.split_err_category_deleted')); }
  if (code.includes('EXPENSE_LINE_CATEGORY_MISMATCH')) { return I18nText.get($r('app.string.split_err_category_mismatch')); }
  if (code.includes('EXPENSE_LINE_SUM_MISMATCH')) { return I18nText.get($r('app.string.split_err_sum')); }
  if (code.includes('EXPENSE_LINE_EXCEEDS_PAID')) { return I18nText.get($r('app.string.split_err_exceeds')); }
  if (code.includes('RECOVERY_ALLOCATION_INCOMPLETE')) { return I18nText.get($r('app.string.split_err_allocation_incomplete')); }
  if (code.includes('ALLOCATION_EXCEEDS_LINE') || code.includes('ALLOCATION_EXCEEDS_RECOVERY')) {
    return I18nText.get($r('app.string.split_err_allocation_exceeds'));
  }
  if (code.includes('INVALID_RECOVERY_ALLOCATION')) { return I18nText.get($r('app.string.split_err_allocation_incomplete')); }
  if (code.includes('INVALID_EXPENSE_LINES')) { return I18nText.get($r('app.string.split_err_invalid')); }
  return I18nText.get($r('app.string.split_err_invalid'));
}
