import { relationalStore } from '@kit.ArkData';
import { BudgetPeriod } from '../../domain/model/MonthlyBudget';
import { InstallmentBudgetPeriodInput, splitInstallmentBudget } from '../../domain/services/InstallmentBudget';
import { Diag } from '../Diag';
import { BUDGET_EXPENSE_FLOWS } from './BudgetExpenseFlowsSql';

export interface InstallmentBudgetUsage {
  totalMinor: string;
  natureUsed: Map<string, string>;
}

interface BudgetFlowRow {
  id: string;
  natureId: string;
  amountMinor: string;
  localDate: string;
}

interface InstallmentBudgetPlanRow {
  id: string;
  sourceTransactionId: string;
  status: string;
  createdAtMs: number;
  sourcePaidMinor: string;
  sourceLocalDate: string;
  natureId: string;
  periods: InstallmentBudgetPeriodInput[];
}

export const INSTALLMENT_BUDGET_TARGET_ROWS = BUDGET_EXPENSE_FLOWS +
  "SELECT f.id,COALESCE(f.spending_nature_id,''),CAST(SUM(f.amount_minor) AS TEXT),MAX(f.local_date) " +
  "FROM budget_expense_flows f GROUP BY f.id,f.spending_nature_id";

export const INSTALLMENT_BUDGET_SOURCE_TOTALS = BUDGET_EXPENSE_FLOWS +
  "SELECT f.id,CAST(SUM(f.amount_minor) AS TEXT) FROM budget_expense_flows f " +
  "JOIN v_posted_transactions t ON t.id=f.id AND t.book_id=f.book_id AND t.kind='expense' GROUP BY f.id";

export const INSTALLMENT_BUDGET_PLAN_ROWS =
  "SELECT p.id,p.source_transaction_id,p.status,p.created_at_ms," +
  "CAST(t.paid_minor AS TEXT),t.occurred_local_date,COALESCE(t.spending_nature_id,'')," +
  "q.id,q.due_local_date,CAST(q.principal_minor AS TEXT) " +
  "FROM installment_plans p JOIN v_posted_transactions t ON t.id=p.source_transaction_id AND t.book_id=p.book_id " +
  "LEFT JOIN installment_periods q ON q.plan_id=p.id AND q.book_id=p.book_id AND q.deleted_at_ms IS NULL " +
  "WHERE p.book_id=? AND p.deleted_at_ms IS NULL AND t.kind='expense' AND t.include_in_budget=1 " +
  "ORDER BY p.source_transaction_id,p.created_at_ms,p.id,q.period_index";

function addAmount(totals: Map<string, bigint>, natureId: string, amountMinor: string): void {
  const amount = BigInt(amountMinor);
  if (amount === BigInt(0)) { return; }
  totals.set(natureId, (totals.get(natureId) || BigInt(0)) + amount);
}

function within(date: string, period: BudgetPeriod): boolean {
  return date >= period.start && date < period.endExclusive;
}

function planScore(plan: InstallmentBudgetPlanRow): number {
  return (plan.status === 'active' ? 1 : 0) * 20000000000000 + plan.createdAtMs;
}

async function targetRows(db: relationalStore.RdbStore, bookId: string, period: BudgetPeriod): Promise<BudgetFlowRow[]> {
  const rows = await db.querySql(INSTALLMENT_BUDGET_TARGET_ROWS, [bookId, period.start, period.endExclusive]);
  const values: BudgetFlowRow[] = [];
  try {
    while (rows.goToNextRow()) {
      values.push({ id: rows.getString(0), natureId: rows.getString(1), amountMinor: rows.getString(2),
        localDate: rows.getString(3) });
    }
  } finally { rows.close(); }
  return values;
}

async function sourceTotals(db: relationalStore.RdbStore, bookId: string): Promise<Map<string, string>> {
  const rows = await db.querySql(INSTALLMENT_BUDGET_SOURCE_TOTALS, [bookId, '0000-01-01', '9999-99-99']);
  const values: Map<string, string> = new Map();
  try {
    while (rows.goToNextRow()) { values.set(rows.getString(0), rows.getString(1)); }
  } finally { rows.close(); }
  return values;
}

async function planRows(db: relationalStore.RdbStore, bookId: string): Promise<Map<string, InstallmentBudgetPlanRow>> {
  const rows = await db.querySql(INSTALLMENT_BUDGET_PLAN_ROWS, [bookId]);
  const byId: Map<string, InstallmentBudgetPlanRow> = new Map();
  try {
    while (rows.goToNextRow()) {
      const planId = rows.getString(0);
      let plan = byId.get(planId);
      if (plan === undefined) {
        plan = { id: planId, sourceTransactionId: rows.getString(1), status: rows.getString(2),
          createdAtMs: rows.getLong(3), sourcePaidMinor: rows.getString(4), sourceLocalDate: rows.getString(5),
          natureId: rows.getString(6), periods: [] };
        byId.set(planId, plan);
      }
      if (!rows.isColumnNull(7)) {
        plan.periods.push({ periodId: rows.getString(7), dueLocalDate: rows.getString(8),
          principalMinor: rows.getString(9) });
      }
    }
  } finally { rows.close(); }

  const selected: Map<string, InstallmentBudgetPlanRow> = new Map();
  byId.forEach((plan: InstallmentBudgetPlanRow): void => {
    if (plan.periods.length === 0) { return; }
    const current = selected.get(plan.sourceTransactionId);
    if (current === undefined || planScore(plan) > planScore(current)) { selected.set(plan.sourceTransactionId, plan); }
  });
  return selected;
}

/**
 * 分期按周期计入口径：基础预算流水先移除分期来源消费，再按原始预算额与分期本金的比例
 * 分摊到各期还款日。退款/报销和实际转账手续费保持原有发生日口径，避免重复计入。
 */
export async function installmentBudgetUsage(db: relationalStore.RdbStore, bookId: string,
  period: BudgetPeriod): Promise<InstallmentBudgetUsage> {
  try {
    const rows = await targetRows(db, bookId, period);
    const sources = await sourceTotals(db, bookId);
    const plans = await planRows(db, bookId);
    const totals: Map<string, bigint> = new Map();
    for (const row of rows) {
      if (plans.has(row.id)) { continue; }
      addAmount(totals, row.natureId, row.amountMinor);
    }
    plans.forEach((plan: InstallmentBudgetPlanRow, sourceTransactionId: string): void => {
      const sourceBudget = sources.get(sourceTransactionId) || '0';
      if (BigInt(sourceBudget) === BigInt(0)) { return; }
      let scheduledPrincipal = BigInt(0);
      for (const slice of plan.periods) { scheduledPrincipal += BigInt(slice.principalMinor); }
      if (scheduledPrincipal <= BigInt(0)) { return; }
      const split = splitInstallmentBudget(sourceBudget, plan.sourcePaidMinor, scheduledPrincipal.toString(), plan.periods);
      if (within(plan.sourceLocalDate, period)) { addAmount(totals, plan.natureId, split.originalMinor); }
      for (const slice of split.periods) {
        if (within(slice.dueLocalDate, period)) { addAmount(totals, plan.natureId, slice.amountMinor); }
      }
    });
    let total = BigInt(0);
    const natureUsed: Map<string, string> = new Map();
    totals.forEach((amount: bigint, natureId: string): void => {
      total += amount;
      natureUsed.set(natureId, amount.toString());
    });
    return { totalMinor: total.toString(), natureUsed: natureUsed };
  } catch (error) {
    Diag.error('LedgerInstallmentBudget.installmentBudgetUsage', error);
    throw error as Error;
  }
}
