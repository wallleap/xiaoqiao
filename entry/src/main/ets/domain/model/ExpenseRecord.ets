import { FxConversion, validateConversion } from '../../core/money/FxConversion';
import { LedgerLocation, validateLedgerLocation } from './LedgerLocation';
import { Money } from '../../core/money/Money';
import { LedgerAttachmentDraft, validateAttachmentDrafts } from './LedgerAttachment';
import { ExpenseLineInput, validateExpenseLineInputs } from './ExpenseLine';
import { ExpenseShareMemberInput, validateShareMembers } from './ExpenseShare';

/** New manual expense. Imports use a separate batch command, not this entry point. */
export interface ExpenseCommand {
  readonly id: string;
  readonly bookId: string;
  readonly categoryId: string;
  readonly gross: Money;
  readonly discount: Money;
  readonly bookPaid: Money;
  readonly bookFx?: FxConversion;
  readonly accountFx?: FxConversion;
  readonly accountId?: string;
  readonly accountPaid?: Money;
  readonly includeInAssets: boolean;
  readonly includeInBudget: boolean;
  readonly reimbursementPending?: boolean;
  /** 预计报销金额（最小单位整数文本）：undefined 不修改；null 显式清空；非空字符串设置，须为 1..gross。 */
  readonly expectedReimbursementMinor?: string | null;
  /** 凭证类型：undefined 不修改；unspecified/receipt/invoice/other。 */
  readonly voucherType?: string;
  /** 凭证编号：undefined 不修改；字符串（空串表示清空），保留前导零。 */
  readonly voucherNumber?: string;
  /** 拆分类明细：undefined 不修改（创建时表示不拆分）；数组为整套替换，空数组表示清除；首行分类须等于主分类。 */
  readonly categoryLines?: ExpenseLineInput[];
  /** 多人分摊成员：undefined 不修改（创建时表示不分摊）；数组为整套替换（含恰一名本人），空数组表示清除；两列合计须等于实付。 */
  readonly shareMembers?: ExpenseShareMemberInput[];
  readonly spendingNatureId?: string;
  readonly tagIds?: string[];
  readonly attachments?: LedgerAttachmentDraft[];
  /** Undefined preserves existing text on update; empty text clears it. */
  readonly merchantName?: string;
  readonly addressText?: string;
  /** Undefined preserves coordinates; null clears them. */
  readonly location?: LedgerLocation | null;
  readonly note: string;
  readonly occurredAtMs: number;
  readonly localDate: string;
  readonly timezone: string;
  readonly offsetMinutes: number;
}

/** 凭证类型固定枚举；UI 展示走 $r 资源映射，导出列值使用中文 label。 */
export interface VoucherTypeOption { key: string; label: string; }
export const VOUCHER_TYPES: VoucherTypeOption[] = [
  { key: 'unspecified', label: '未指定' },
  { key: 'receipt', label: '小票' },
  { key: 'invoice', label: '发票' },
  { key: 'other', label: '其他' }
];
export function voucherTypeLabel(key: string): string {
  return VOUCHER_TYPES.find((item: VoucherTypeOption): boolean => item.key === key)?.label || '未指定';
}

/** 凭证类型的本地化展示；未识别的键回退「未指定」。 */
export function voucherTypeResource(key: string): Resource {
  switch (key) {
    case 'receipt': return $r('app.string.voucher_5');
    case 'invoice': return $r('app.string.voucher_6');
    case 'other': return $r('app.string.voucher_7');
    default: return $r('app.string.voucher_4');
  }
}

export function validateTagIds(tagIds?: string[]): string[] | undefined {  if (tagIds === undefined) { return undefined; }
  const values: string[] = [];
  const seen: Set<string> = new Set();
  for (const id of tagIds) {
    const value = id.trim();
    if (value.length === 0 || seen.has(value)) { throw new Error('INVALID_TAG'); }
    seen.add(value);
    values.push(value);
  }
  if (values.length > 20) { throw new Error('INVALID_TAG'); }
  return values;
}

export class ExpenseRecord {
  readonly command: ExpenseCommand;
  readonly paid: Money;

  constructor(command: ExpenseCommand) {
    if (command.id.trim().length === 0 || command.bookId.trim().length === 0 ||
      command.categoryId.trim().length === 0 || !Number.isSafeInteger(command.occurredAtMs) ||
      !/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(command.localDate) || command.timezone.trim().length === 0 ||
      !Number.isInteger(command.offsetMinutes) || command.offsetMinutes < -840 || command.offsetMinutes > 840) {
      throw new Error('INVALID_EXPENSE');
    }
    if (command.gross.minor <= BigInt(0) || command.discount.minor < BigInt(0)) {
      throw new Error('INVALID_EXPENSE_AMOUNT');
    }
    this.paid = command.gross.subtract(command.discount);
    if (this.paid.minor <= BigInt(0) || command.bookPaid.minor < BigInt(0)) {
      throw new Error('INVALID_EXPENSE_AMOUNT');
    }
    if ((command.accountId === undefined) !== (command.accountPaid === undefined) ||
      (command.accountId !== undefined && command.accountId.trim().length === 0) ||
      (command.accountPaid !== undefined && command.accountPaid.minor <= BigInt(0))) {
      throw new Error('INVALID_SETTLEMENT');
    }
    if (command.spendingNatureId !== undefined && command.spendingNatureId.trim().length === 0) {
      throw new Error('INVALID_SPENDING_NATURE');
    }
    if (command.expectedReimbursementMinor !== undefined && command.expectedReimbursementMinor !== null) {
      const expected = command.expectedReimbursementMinor;
      if (!/^\d+$/.test(expected) || BigInt(expected) <= BigInt(0) || BigInt(expected) > command.gross.minor) {
        throw new Error('INVALID_EXPECTED_REIMBURSEMENT');
      }
    }
    if (command.voucherType !== undefined && !['unspecified', 'receipt', 'invoice', 'other'].includes(command.voucherType)) {
      throw new Error('INVALID_VOUCHER');
    }
    if (command.voucherNumber !== undefined && command.voucherNumber.length > 100) {
      throw new Error('INVALID_VOUCHER');
    }
    const location = validateLedgerLocation(command.location);
    if (location !== undefined && location !== null && command.addressText !== undefined && command.addressText.trim().length === 0) {
      throw new Error('INVALID_LEDGER_LOCATION');
    }
    const tagIds = validateTagIds(command.tagIds);
    const attachments = validateAttachmentDrafts(command.attachments);
    const categoryLines = validateExpenseLineInputs(command.categoryLines);
    if (categoryLines !== undefined && categoryLines.length > 0) {
      if (categoryLines[0].categoryId !== command.categoryId) { throw new Error('EXPENSE_LINE_CATEGORY_MISMATCH'); }
      let amountSum = BigInt(0);
      let bookSum = BigInt(0);
      const sameCurrency = this.paid.currency.id === command.bookPaid.currency.id;
      for (const line of categoryLines) {
        amountSum += BigInt(line.amountMinor);
        bookSum += BigInt(line.bookMinor);
        if (sameCurrency && line.amountMinor !== line.bookMinor) { throw new Error('INVALID_EXPENSE_LINES'); }
      }
      if (amountSum !== this.paid.minor || bookSum !== command.bookPaid.minor) { throw new Error('EXPENSE_LINE_SUM_MISMATCH'); }
    }
    let shareMembers = command.shareMembers;
    if (shareMembers !== undefined && shareMembers.length > 0) {
      shareMembers = validateShareMembers(shareMembers);
      let shareSum = BigInt(0);
      let bookShareSum = BigInt(0);
      for (const member of shareMembers) {
        shareSum += BigInt(member.shareMinor);
        bookShareSum += BigInt(member.bookShareMinor);
      }
      if (shareSum !== this.paid.minor || bookShareSum !== command.bookPaid.minor) { throw new Error('SHARE_MEMBER_SUM_MISMATCH'); }
    }
    validateConversion(this.paid, command.bookPaid, command.bookFx);
    if (command.accountPaid !== undefined) { validateConversion(this.paid, command.accountPaid, command.accountFx); }
    command.gross.toSafeMinorNumber();
    command.discount.toSafeMinorNumber();
    command.bookPaid.toSafeMinorNumber();
    if (command.accountPaid !== undefined) {
      command.accountPaid.toSafeMinorNumber();
    }
    const localDay = new Date(command.occurredAtMs + command.offsetMinutes * 60000);
    if (!Number.isFinite(localDay.getTime()) || localDay.toISOString().substring(0, 10) !== command.localDate) {
      throw new Error('INVALID_LOCAL_DATE');
    }
    this.command = {
      id: command.id, bookId: command.bookId, categoryId: command.categoryId,
      gross: command.gross, discount: command.discount, bookPaid: command.bookPaid,
      accountId: command.accountId, accountPaid: command.accountPaid, bookFx: command.bookFx, accountFx: command.accountFx,
      includeInAssets: command.includeInAssets, includeInBudget: command.includeInBudget, reimbursementPending: command.reimbursementPending,
      expectedReimbursementMinor: command.expectedReimbursementMinor,
      voucherType: command.voucherType, voucherNumber: command.voucherNumber?.trim(),
      categoryLines: categoryLines,
      shareMembers: shareMembers,
      spendingNatureId: command.spendingNatureId,
      tagIds: tagIds,
      attachments: attachments,
      merchantName: command.merchantName?.trim(), addressText: command.addressText?.trim(), location: location,
      note: command.note, occurredAtMs: command.occurredAtMs, localDate: command.localDate,
      timezone: command.timezone, offsetMinutes: command.offsetMinutes
    };
  }
}
