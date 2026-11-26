import { FxConversion, validateConversion } from '../../core/money/FxConversion';
import { LedgerLocation } from './LedgerLocation';
import { Money } from '../../core/money/Money';
import { CurrencyUnit } from '../../core/money/CurrencyUnit';
import { ExpenseRecord } from './ExpenseRecord';
import { LedgerAttachmentDraft } from './LedgerAttachment';
import { I18nText } from '../../utils/I18nText';

export interface TransferPurpose { key: string; label: string; repayment: boolean; }
export const TRANSFER_PURPOSES: TransferPurpose[] = [
  { key: 'transfer', label: '普通转账', repayment: false },
  { key: 'credit_repayment', label: '信用卡还款', repayment: true },
  { key: 'loan_repayment', label: '借款还款', repayment: true },
  { key: 'topup', label: '充值', repayment: false },
  { key: 'withdrawal', label: '提现', repayment: false },
  { key: 'borrow', label: '借入', repayment: false },
  { key: 'lend', label: '借出', repayment: false },
  { key: 'external_receipt', label: '单边收款', repayment: false }
];
export function canOmitTransferAccount(purpose: string, outgoing: boolean): boolean {
  switch (purpose) {
    case 'credit_repayment':
    case 'loan_repayment':
    case 'topup':
    case 'withdrawal':
      return true;
    case 'borrow':
    case 'external_receipt':
      return outgoing;
    case 'lend':
      return !outgoing;
    default:
      return false;
  }
}

export function validTransferAccounts(purpose: string, from: string, to: string): boolean {
  if (from === to) { return false; }
  if (!from) { return canOmitTransferAccount(purpose, true); }
  if (!to) { return canOmitTransferAccount(purpose, false); }
  return true;
}

export function transferPurposeLabel(key: string): string {
  switch (key) {
    case 'credit_repayment': return I18nText.get($r('app.string.seed_purpose_credit_repayment'));
    case 'loan_repayment': return I18nText.get($r('app.string.seed_purpose_loan_repayment'));
    case 'topup': return I18nText.get($r('app.string.seed_purpose_topup'));
    case 'withdrawal': return I18nText.get($r('app.string.seed_purpose_withdrawal'));
    case 'borrow': return I18nText.get($r('app.string.seed_purpose_borrow'));
    case 'lend': return I18nText.get($r('app.string.seed_purpose_lend'));
    case 'external_receipt': return I18nText.get($r('app.string.seed_purpose_external_receipt'));
    default: return I18nText.get($r('app.string.seed_purpose_transfer'));
  }
}

export interface TransferCommand {
  id: string;
  bookId: string;
  fromAccountId: string;
  toAccountId: string;
  amount: Money;
  received?: Money;
  bookAmount?: Money;
  bookFee?: Money;
  bookFx?: FxConversion;
  settlementFx?: FxConversion;
  purpose?: string;
  fee?: Money;
  coupon?: Money;
  feeInBudget?: boolean;
  includeInAssets: boolean;
  tagIds?: string[];
  attachments?: LedgerAttachmentDraft[];
  /** Undefined preserves existing text on update; empty text clears it. */
  merchantName?: string;
  addressText?: string;
  /** Undefined preserves coordinates; null clears them. */
  location?: LedgerLocation | null;
  note: string;
  occurredAtMs: number;
  localDate: string;
  timezone: string;
  offsetMinutes: number;
}

export class TransferRecord {
  readonly command: TransferCommand;
  readonly outgoing: Money;
  readonly fee: Money;
  readonly coupon: Money;
  readonly received: Money;
  readonly bookAmount: Money;
  readonly bookFee: Money;
  readonly purpose: string;
  readonly feeInExpense: boolean;
  readonly feeInBudget: boolean;
  constructor(command: TransferCommand) {
    const from = command.fromAccountId.trim();
    const to = command.toAccountId.trim();
    const purpose = TRANSFER_PURPOSES.find((value: TransferPurpose) => value.key === (command.purpose || 'transfer'));
    if (purpose === undefined) { throw new Error('INVALID_TRANSFER_PURPOSE'); }
    if (!validTransferAccounts(purpose.key, from, to)) { throw new Error('INVALID_TRANSFER_ACCOUNTS'); }
    this.received = to ? command.received || command.amount : command.amount;
    this.bookAmount = command.bookAmount || command.amount;
    if (to) { validateConversion(command.amount, this.received, command.settlementFx); }
    validateConversion(command.amount, this.bookAmount, command.bookFx);
    if (this.received.minor <= BigInt(0)) { throw new Error('INVALID_TRANSFER_EXTRAS'); }
    this.received.toSafeMinorNumber(); this.bookAmount.toSafeMinorNumber();
    // Reuse exact positive amount, persistence-boundary and captured-local-date validation.
    const validated = new ExpenseRecord({ id: command.id, bookId: command.bookId, categoryId: 'transfer',
      gross: command.amount, discount: Money.fromMinorText('0', command.amount.currency), bookPaid: command.amount,
      includeInAssets: command.includeInAssets, includeInBudget: false, tagIds: command.tagIds, note: command.note,
      attachments: command.attachments, merchantName: command.merchantName, addressText: command.addressText, location: command.location,
      occurredAtMs: command.occurredAtMs, localDate: command.localDate, timezone: command.timezone, offsetMinutes: command.offsetMinutes }).command;
    this.purpose = purpose.key;
    this.fee = command.fee || Money.fromMinorText('0', command.amount.currency);
    this.coupon = command.coupon || Money.fromMinorText('0', command.amount.currency);
    if (this.fee.minor < BigInt(0) || this.coupon.minor < BigInt(0) || this.coupon.minor > command.amount.minor ||
      (this.coupon.minor > BigInt(0) && !purpose.repayment)) { throw new Error('INVALID_TRANSFER_EXTRAS'); }
    this.outgoing = command.amount.add(this.fee).subtract(this.coupon);
    if (!to && this.outgoing.minor <= BigInt(0)) { throw new Error('INVALID_TRANSFER_EXTRAS'); }
    this.fee.toSafeMinorNumber(); this.coupon.toSafeMinorNumber(); this.outgoing.toSafeMinorNumber();
    this.bookFee = command.bookFee || this.fee;
    if (this.fee.minor > BigInt(0)) { validateConversion(this.fee, this.bookFee, command.bookFx); }
    else if (this.bookFee.minor !== BigInt(0)) { throw new Error('INVALID_TRANSFER_EXTRAS'); }
    this.bookFee.toSafeMinorNumber();
    this.feeInExpense = true;
    this.feeInBudget = this.feeInExpense && command.feeInBudget !== false;
    this.command = { id: validated.id, bookId: validated.bookId, fromAccountId: from,
      toAccountId: to, amount: validated.gross,
      received: this.received, bookAmount: this.bookAmount, bookFee: this.bookFee, bookFx: command.bookFx, settlementFx: to ? command.settlementFx : undefined, purpose: this.purpose, fee: this.fee, coupon: this.coupon,
      feeInBudget: this.feeInBudget, includeInAssets: validated.includeInAssets,
      tagIds: validated.tagIds,
      attachments: validated.attachments,
      merchantName: validated.merchantName, addressText: validated.addressText, location: validated.location,
      note: validated.note, occurredAtMs: validated.occurredAtMs, localDate: validated.localDate,
      timezone: validated.timezone, offsetMinutes: validated.offsetMinutes };
  }
}
