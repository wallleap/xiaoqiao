/** Device-free checks for installment budget amount conservation and the SQL boundaries behind it. */
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createLoader, ETS_BASE } from './host-loader.mjs';

const load = createLoader();
const { splitInstallmentBudget } = load(ETS_BASE + '/domain/services/InstallmentBudget.ets');
const { INSTALLMENT_BUDGET_TARGET_ROWS, INSTALLMENT_BUDGET_SOURCE_TOTALS, INSTALLMENT_BUDGET_PLAN_ROWS, installmentBudgetUsage } =
  load(ETS_BASE + '/data/rdb/LedgerInstallmentBudget.ets');

const periods = (values) => values.map((value, index) => ({
  periodId: `p${index + 1}`, dueLocalDate: `2026-${String(index + 1).padStart(2, '0')}-10`, principalMinor: String(value)
}));

test('full installment moves the whole budget amount into periods without rounding loss', () => {
  const split = splitInstallmentBudget('25000', '5000', '5000', periods([1666, 1667, 1667]));
  assert.equal(split.originalMinor, '0');
  assert.equal(split.deferredMinor, '25000');
  assert.deepEqual(split.periods.map(row => row.amountMinor), ['8330', '8335', '8335']);
  assert.equal(split.periods.reduce((sum, row) => sum + BigInt(row.amountMinor), 0n), 25000n);
});

test('partial installment keeps the unfinanced share on the original purchase', () => {
  const split = splitInstallmentBudget('10001', '30000', '10000', periods([3334, 3333, 3333]));
  assert.equal(split.originalMinor, '6668');
  assert.equal(split.deferredMinor, '3333');
  assert.deepEqual(split.periods.map(row => row.amountMinor), ['1112', '1111', '1110']);
  assert.equal(BigInt(split.originalMinor) + split.periods.reduce((sum, row) => sum + BigInt(row.amountMinor), 0n), 10001n);
});

test('installment split rejects impossible amounts instead of producing negative budget rows', () => {
  assert.throws(() => splitInstallmentBudget('100', '99', '100', periods([100])), /INVALID_INSTALLMENT_BUDGET/);
  assert.throws(() => splitInstallmentBudget('100', '100', '100', []), /INVALID_INSTALLMENT_BUDGET/);
});

test('installment budget SQL keeps normal recovery/fee flows and reads only live planned periods', () => {
  const source = fs.readFileSync(ETS_BASE + '/data/rdb/LedgerInstallmentBudget.ets', 'utf8');
  assert.match(source, /JOIN v_posted_transactions t ON t\.id=f\.id AND t\.book_id=f\.book_id AND t\.kind='expense'/);
  assert.match(source, /q\.deleted_at_ms IS NULL/);
  assert.match(source, /p\.deleted_at_ms IS NULL AND t\.kind='expense' AND t\.include_in_budget=1/);
  assert.match(source, /GROUP BY f\.id,f\.spending_nature_id/);
  const workspace = fs.readFileSync(ETS_BASE + '/data/rdb/LedgerWorkspace.ets', 'utf8');
  assert.match(workspace, /InstallmentBudgetSettings\.enabled\(\)/);
  assert.match(workspace, /installmentBudgetUsage\(db, targetBookId, period\)/);
});

function resultSet(rows) {
  let index = -1;
  return { goToNextRow: () => ++index < rows.length,
    getString: column => rows[index][column] === null ? '' : String(rows[index][column]),
    getLong: column => Number(rows[index][column]), isColumnNull: column => rows[index][column] === null, close: () => {} };
}

test('production installment budget reader replaces the source purchase with the due period amount', async () => {
  const period = { start: '2026-12-01', endExclusive: '2027-01-01' };
  const db = { querySql: async (sql) => {
    if (sql === INSTALLMENT_BUDGET_TARGET_ROWS) {
      return resultSet([['card1', 'travel', '15000', '2026-10-05'], ['normal', 'food', '7000', '2026-12-03']]);
    }
    if (sql === INSTALLMENT_BUDGET_SOURCE_TOTALS) { return resultSet([['card1', '15000']]); }
    if (sql === INSTALLMENT_BUDGET_PLAN_ROWS) {
      return resultSet([
        ['p1', 'card1', 'active', 1, '15000', '2026-10-05', 'travel', 'q1', '2026-12-10', '5000'],
        ['p1', 'card1', 'active', 1, '15000', '2026-10-05', 'travel', 'q2', '2027-01-10', '5000'],
        ['p1', 'card1', 'active', 1, '15000', '2026-10-05', 'travel', 'q3', '2027-02-10', '5000']
      ]);
    }
    throw new Error('unexpected query');
  } };
  const usage = await installmentBudgetUsage(db, 'b1', period);
  assert.equal(usage.totalMinor, '12000');
  assert.equal(usage.natureUsed.get('travel'), '5000');
  assert.equal(usage.natureUsed.get('food'), '7000');
});

console.log('PASS installment budget splitting and SQL boundary checks');
