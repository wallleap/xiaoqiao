/**
 * 预算支出的基础口径：本人分摊、退款/报销冲减和转账手续费。
 * 分期按周期计入口径在读取该基础结果后由 LedgerInstallmentBudget 调整，避免改动数据库结构。
 */
export const BUDGET_EXPENSE_FLOWS = "WITH budget_expense_flows AS (" +
  "SELECT f.* FROM v_budget_expense_flows f WHERE f.book_id=? AND f.local_date>=? AND f.local_date<? " +
  "AND (f.amount_minor<=0 OR NOT EXISTS (SELECT 1 FROM expense_category_lines l " +
  "JOIN expense_share_members m ON m.transaction_id=l.transaction_id AND m.book_id=l.book_id AND m.is_self=1 " +
  "LEFT JOIN expense_share_allocations a ON a.line_id=l.id AND a.member_id=m.id AND a.book_id=l.book_id " +
  "WHERE l.transaction_id=f.id AND l.book_id=f.book_id AND l.category_id=f.category_id AND a.id IS NULL)) " +
  ") ";
