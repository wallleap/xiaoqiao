import { FxEntrySnapshot } from './FxEntrySnapshot';
import { BudgetNatureLine } from './SpendingNature';
import { LedgerAttachmentDraft } from './LedgerAttachment';
import { LedgerLocation } from './LedgerLocation';

export interface ExpenseCategory {
  id: string;
  name: string;
  parentId: string;
  iconKey: string;
}

export interface SpendingNatureChoice {
  id: string;
  name: string;
  colorKey: string;
}

export interface TagChoice {
  id: string;
  name: string;
  colorKey: string;
  groupName: string;
}

export interface LedgerAccount {
  id: string;
  name: string;
  currencyId: string;
  kind?: string;
}

export interface SavedLedgerEntry {
  prepaidId?: string;
  prepaidKind?: string;
  prepaidStatus?: string;
  fx?: FxEntrySnapshot;
  id: string;
  note: string;
  category: string;
  iconKey: string;
  account: string;
  accountId?: string;
  date: string;
  occurredAtMs: number;
  offsetMinutes: number;
  income: boolean;
  transfer?: boolean;
  toAccount?: string;
  expenseMinor?: string;
  transferFeeMinor?: string;
  transferCouponMinor?: string;
  minor: string;
  grossMinor: string;
  discountMinor: string;
  tagIds?: string[];
  tagNames?: string[];
  merchantId?: string;
  merchant?: string;
  address?: string;
  location?: LedgerLocation;
  recoveryKind?: string;
  originalEntryId?: string;
  reimbursementPending?: boolean;
  pendingReimbursementMinor?: string;
  recoveredMinor?: string;
  reimbursedMinor?: string;
  refundedMinor?: string;
  hasShare?: boolean;
  hasInstallment?: boolean;
  hasRecurring?: boolean;
  /** 拆分类明细行数；未拆分为 0。 */
  splitLineCount?: number;
  /** 拆分类明细的分类名，仅首页本地筛选使用；搜索页由 SQL 匹配。 */
  splitCategoryNames?: string[];
  includeInBudget?: boolean;
  spendingNatureName?: string;
  spendingNatureColor?: string;
  transferPurpose?: string;
  feeInBudget?: boolean;
  attachments?: LedgerAttachmentDraft[];
  /** 导入来源平台原始标识；仅导入账目有值，导出「来源平台」列使用。 */
  sourceProvider?: string;
  /** 可证明的原始交易单号（导入行 sourceId，非行号回填）；字符串保留前导零。 */
  sourceId?: string;
  /** 预计报销金额（原币最小单位整数文本）；仅支出设置后存在，导出「预计报销金额/待报销金额」列使用。 */
  expectedReimbursementMinor?: string;
  /** 凭证类型：unspecified/receipt/invoice/other；仅支出有值。 */
  voucherType?: string;
  /** 凭证编号；空字符串表示未填写，字符串保留前导零。 */
  voucherNumber?: string;
}

/** 各类型最近一笔已入账流水使用的账户；新建账目时作为默认账户，无历史或账户已删除时为空字符串。 */
export interface RecentAccountIds {
  expense: string;
  income: string;
  transferFrom: string;
  transferTo: string;
}

export interface LedgerSnapshot {
  currencyId?: string; monthStartDay?: number; periodStart?: string; periodEndExclusive?: string;
  bookId: string;
  bookName: string;
  categories: ExpenseCategory[];
  incomeCategories: ExpenseCategory[];
  spendingNatures: SpendingNatureChoice[];
  tags: TagChoice[];
  budgetNatureLines: BudgetNatureLine[];
  accounts: LedgerAccount[];
  entries: SavedLedgerEntry[];
  incomeMinor: string;
  expenseMinor: string;
  budgetTotalMinor: string;
  budgetUsedMinor: string;
  recentAccountIds: RecentAccountIds;
}

/** All posted user transactions across books; recovery receipts are not separate entries. */
export interface LedgerUsageSummary { firstEntryDate: string; entryCount: string; }
