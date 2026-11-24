import { FxConversion } from '../../core/money/FxConversion';
import { I18nText } from '../../utils/I18nText';
export type RecoveryKind = 'refund' | 'reimbursement';

export interface ExpenseRecovery {
  id: string;
  transactionId: string;
  kind: RecoveryKind;
  amountMinor: string;
  currencyId?: string;
  bookMinor?: string;
  accountMinor?: string;
  accountCurrencyId?: string;
  accountFx?: FxConversion;
  accountId: string;
  accountName: string;
  localDate: string;
  occurredAtMs: number;
  offsetMinutes: number;
  note: string;
  revision: number;
  balanceMode: string;
}

export interface RecoveryCommand {
  id: string;
  transactionId: string;
  bookId: string;
  kind: RecoveryKind;
  amountMinor: string;
  currencyId?: string;
  bookMinor?: string;
  accountMinor?: string;
  accountCurrencyId?: string;
  accountFx?: FxConversion;
  accountId: string;
  occurredAtMs: number;
  localDate: string;
  offsetMinutes: number;
  note: string;
  expectedRevision?: number;
}

export function recoveryError(error: Error): string {
  const code = error.message || '';
  if (code.includes('PREPAID_LINKED_TRANSACTION')) { return I18nText.get($r('app.string.recoverym_1')); }
  if (code.includes('RECOVERY_EXCEEDS_PAID')) { return I18nText.get($r('app.string.recoverym_2')); }
  if (code.includes('EXPENSE_HAS_RECOVERIES')) { return I18nText.get($r('app.string.recoverym_3')); }
  if (code.includes('ACCOUNT_UNAVAILABLE')) { return I18nText.get($r('app.string.recoverym_4')); }
  if (code.includes('RECOVERY_SOURCE')) { return I18nText.get($r('app.string.recoverym_5')); }
  if (code.includes('RECOVERY_CHANGED') || code.includes('TRANSACTION_CHANGED')) { return I18nText.get($r('app.string.recoverym_6')); }
  if (code.includes('INVALID_RECOVERY')) { return I18nText.get($r('app.string.recoverym_7')); }
  return I18nText.get($r('app.string.recoverym_8'));
}
