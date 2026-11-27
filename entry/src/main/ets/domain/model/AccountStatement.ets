/** 账户详情中的账户级流水：只读查询，金额均为该账户币种的小数单位。 */
export interface AccountStatementQuery {
  accountId: string;
  /** 空字符串表示不限；否则为 yyyy-MM-dd，含当天。 */
  startDate: string;
  /** 空字符串表示不限；否则为排他日期 yyyy-MM-dd。 */
  endDateExclusive: string;
}

export interface AccountStatementCursor {
  occurredAtMs: number;
  id: string;
}

export type AccountStatementKind = 'expense' | 'income' | 'transfer_out' | 'transfer_in' |
  'recovery_refund' | 'recovery_reimbursement' | 'prepaid_fund' | 'prepaid_refund' |
  'adjustment_opening' | 'adjustment_calibration';

export interface AccountStatementItem {
  id: string;
  occurredAtMs: number;
  date: string;
  offsetMinutes: number;
  kind: AccountStatementKind;
  deltaMinor: string;
  /** 该笔入账后的账户余额（按时间正序累计，与账户当前余额同一口径）。 */
  balanceAfterMinor: string;
  /** 保留余额的导入记录：只在账户明细展示，不计入运行余额、区间合计和账户余额。 */
  balancePreserved: boolean;
  transactionId: string;
  /** 分类名、转账用途、预付款项目名或调整原因；展示时按 kind 二次本地化。 */
  title: string;
  note: string;
  counterparty: string;
  iconKey: string;
  /** 预付款项目 id，用于从流水行跳转预付款页；其余类型为空字符串。 */
  projectId: string;
}

export interface AccountStatementTotals {
  inflowMinor: string;
  outflowMinor: string;
}

export interface AccountStatementPage {
  items: AccountStatementItem[];
  totals: AccountStatementTotals;
  hasMore: boolean;
  nextCursor?: AccountStatementCursor;
}
