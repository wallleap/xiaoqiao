/** 对账状态筛选：全部、未核对（含从未核对与需重新核对）、已核对。 */
export type AccountReconcileFilter = 'all' | 'unreconciled' | 'reconciled';

/** 筛选日期口径：交易日或银行入账日；缺少入账日的记录仅在不限入账日时显示。 */
export type AccountStatementDateKind = 'transaction' | 'bank';

/** 单条流水的对账状态：none 表示从未核对。 */
export type AccountReconcileStatus = 'none' | 'reconciled' | 'needs_recheck';

/** 账户详情中的账户级流水：只读查询，金额均为该账户币种的小数单位。 */
export interface AccountStatementQuery {
  accountId: string;
  /** 空字符串表示不限；否则为 yyyy-MM-dd，含当天。 */
  startDate: string;
  /** 空字符串表示不限；否则为排他日期 yyyy-MM-dd。 */
  endDateExclusive: string;
  reconcileStatus: AccountReconcileFilter;
  dateKind: AccountStatementDateKind;
}

export interface AccountStatementCursor {
  occurredAtMs: number;
  id: string;
}

export type AccountStatementKind = 'expense' | 'income' | 'transfer_out' | 'transfer_in' |
  'recovery_refund' | 'recovery_reimbursement' | 'prepaid_fund' | 'prepaid_refund' |
  'adjustment_opening' | 'adjustment_calibration' | 'share_received' | 'share_returned';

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
  /** 交易所属账本；非交易行为空字符串。标签批量操作只允许当前活动账本。 */
  transactionBookId: string;
  /** 分类名、转账用途、预付款项目名、调整原因或分摊成员名；展示时按 kind 二次本地化。 */
  title: string;
  note: string;
  counterparty: string;
  iconKey: string;
  /** 预付款项目 id，用于从流水行跳转预付款页；其余类型为空字符串。 */
  projectId: string;
  /** 对账状态；余额调整恒为 none。 */
  reconcileStatus: AccountReconcileStatus;
  /** 银行入账日 yyyy-MM-dd；未填写为空字符串。 */
  bankPostedDate: string;
  /** 对账记录 id；未核对为空字符串。 */
  reconciliationId: string;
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
