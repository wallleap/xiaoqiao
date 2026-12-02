import { FxConversion } from '../../core/money/FxConversion';
import { ExpenseRecovery } from './ExpenseRecovery';
import { ExpenseLineView } from './ExpenseLine';
import { ExpenseShareMemberView, ExpenseShareSettlementView } from './ExpenseShare';
import { LedgerLocation } from './LedgerLocation';
import { TagChoice } from './LedgerSnapshot';
import { LedgerAttachment } from './LedgerAttachment';

/** 导入账目的「交易来源」只读信息：仅展示文件名、工作表、行号和可证明的原始编号。 */
export interface EntryImportSource {
  /** 来源平台原始标识，展示前经 importSourceName 本地化。 */
  provider: string;
  /** 原始交易单号：仅当导入行 normalized_json 的 sourceId 非空时作为编号证据，前导零按字符串保留。 */
  sourceId: string;
  fileName: string;
  /** 工作表名，可能为空字符串。 */
  sheetName: string;
  /** 文件行号；旧记录缺失时为 0。 */
  rowNumber: number;
}

/** Saved record snapshot used by receipt and edit screens; all money remains integer text. */
export interface EntryDetail {
  id: string;
  bookId: string;
  bookName: string;
  kind: string;
  revision: number;
  categoryId: string;
  categoryName: string;
  categoryPath: string;
  iconKey: string;
  spendingNatureId?: string;
  spendingNatureName?: string;
  spendingNatureColor?: string;
  tags?: TagChoice[];
  attachments?: LedgerAttachment[];
  merchantName?: string;
  addressText?: string;
  location?: LedgerLocation;
  accountId: string;
  accountName: string;
  toAccountId?: string;
  toAccountName?: string;
  accountKind?: string;
  toAccountKind?: string;
  transferPurpose?: string;
  transferOutMinor?: string;
  transferInMinor?: string;
  transferFeeMinor?: string;
  transferCouponMinor?: string;
  feeInExpense?: boolean;
  feeInBudget?: boolean;
  currencyId: string;
  currencyCode: string;
  currencySymbol: string;
  currencyScale: number;
  grossMinor: string;
  discountMinor: string;
  paidMinor: string;
  bookMinor: string;
  bookCurrencyId?: string;
  bookFx?: FxConversion;
  accountFx?: FxConversion;
  accountCurrencyId?: string;
  accountMinor?: string;
  includeInBudget: boolean;
  includeInAssets: boolean;
  balanceMode: string;
  imported?: boolean;
  importSource?: string;
  importDetail?: EntryImportSource;
  occurredAtMs: number;
  localDate: string;
  timezone: string;
  offsetMinutes: number;
  note: string;
  reimbursementPending?: boolean;
  /** 预计报销金额（原币最小单位整数文本）；未设置时为 undefined，保存的值在关闭待报销后仍保留。 */
  expectedReimbursementMinor?: string;
  /** 凭证类型：unspecified/receipt/invoice/other，仅支出有值。 */
  voucherType?: string;
  /** 凭证编号，空字符串表示未填写。 */
  voucherNumber?: string;
  /** 拆分类明细（含旧账隐式单行）；仅支出有小票口径，编辑回填同源。 */
  expenseLines?: ExpenseLineView[];
  /** 多人分摊成员及收款状态；未分摊为 undefined。 */
  shareMembers?: ExpenseShareMemberView[];
  /** 分摊结算历史（含已撤销）；未分摊为 undefined。 */
  shareSettlements?: ExpenseShareSettlementView[];
  recoveries?: ExpenseRecovery[];
  canEdit: boolean;
  prepaidLinked?: boolean;
}
