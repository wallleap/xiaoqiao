import { FxConversion } from '../../core/money/FxConversion';
import { I18nText } from '../../utils/I18nText';
import { RecoveryLineAllocationInput, RecoveryLineAllocationView } from './ExpenseLine';
import { ShareRefundAllocationInput, ShareRefundAllocationView } from './ExpenseShare';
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
  /** 拆分类支出上该回款到各明细行的分配；未拆分支出为 undefined。 */
  lineAllocations?: RecoveryLineAllocationView[];
  /** 多人分摊支出上该回款的成员映射；非分摊支出为 undefined。 */
  shareRefunds?: ShareRefundAllocationView[];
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
  /** 拆分类支出上的行分配合令：undefined 时新建/编辑按剩余可退比例预填，显式数组须合计等于回款金额。 */
  lineAllocations?: RecoveryLineAllocationInput[];
  /** 多人分摊支出上的成员映射合令：undefined 时按成员剩余可退比例预填，显式数组须两列合计等于回款。 */
  shareMemberRefunds?: ShareRefundAllocationInput[];
}

export function recoveryError(error: Error): string {
  const code = error.message || '';
  if (code.includes('PREPAID_LINKED_TRANSACTION')) { return I18nText.get($r('app.string.recoverym_1')); }
  if (code.includes('RECOVERY_EXCEEDS_PAID')) { return I18nText.get($r('app.string.recoverym_2')); }
  if (code.includes('EXPENSE_HAS_RECOVERIES')) { return I18nText.get($r('app.string.recoverym_3')); }
  if (code.includes('ACCOUNT_UNAVAILABLE')) { return I18nText.get($r('app.string.recoverym_4')); }
  if (code.includes('RECOVERY_SOURCE')) { return I18nText.get($r('app.string.recoverym_5')); }
  if (code.includes('RECOVERY_CHANGED') || code.includes('TRANSACTION_CHANGED')) { return I18nText.get($r('app.string.recoverym_6')); }
  if (code.includes('RECOVERY_ALLOCATION_CONFLICT')) { return I18nText.get($r('app.string.recovery_allocation_conflict')); }
  if (code.includes('INVALID_RECOVERY')) { return I18nText.get($r('app.string.recoverym_7')); }
  return I18nText.get($r('app.string.recoverym_8'));
}
