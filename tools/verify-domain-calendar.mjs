/**
 * Device-free unit tests for recurring-schedule and installment calendar math, run against the
 * production modules (domain/model/RecurringEntry, InstallmentPlan). All inputs pin explicit dates
 * and timezone ids, so results are identical under any host TZ.
 *
 *   node tools/verify-domain-calendar.mjs
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { createLoader, ETS_BASE } from './host-loader.mjs';

const load = createLoader();
const {
  recurringAmountOnDate, recurringDatesFrom, recurringDatesUpTo, nextRecurringDates,
  recurringPostingTime, validateRecurringRule, isValidLocalDate,
} = load(ETS_BASE + '/domain/model/RecurringEntry.ets');
const { buildInstallmentPeriods, installmentDueDateAt, validateInstallmentPlan } =
  load(ETS_BASE + '/domain/model/InstallmentPlan.ets');

const spec = (extra = {}) => ({ freq: 'monthly', anchorLocalDate: '2024-01-31',
  endKind: 'never', endLocalDate: '', endCount: 0, ...extra });

test('monthly schedule collapses into short months then returns to the anchor day', () => {
  const dates = recurringDatesFrom(spec(), '2024-01-31', 5);
  assert.deepEqual(dates, ['2024-01-31', '2024-02-29', '2024-03-31', '2024-04-30', '2024-05-31']);
  // Non-leap February collapses to the 28th, March still returns to the 31st.
  const across = recurringDatesFrom(spec(), '2025-01-01', 3);
  assert.deepEqual(across, ['2025-01-31', '2025-02-28', '2025-03-31']);
});

test('leap-day yearly schedule collapses in common years and fires on leap years', () => {
  const dates = recurringDatesFrom(spec({ freq: 'yearly', anchorLocalDate: '2024-02-29' }), '2024-02-29', 5);
  assert.deepEqual(dates, ['2024-02-29', '2025-02-28', '2026-02-28', '2027-02-28', '2028-02-29']);
});

test('monthly and weekly schedules cross year boundaries', () => {
  assert.deepEqual(recurringDatesFrom(spec({ anchorLocalDate: '2024-11-30' }), '2024-11-30', 4),
    ['2024-11-30', '2024-12-30', '2025-01-30', '2025-02-28']);
  assert.deepEqual(recurringDatesFrom(spec({ freq: 'weekly', anchorLocalDate: '2024-12-30' }), '2024-12-30', 3),
    ['2024-12-30', '2025-01-06', '2025-01-13']);
});

test('end conditions bound the expansion inclusively', () => {
  const weekly = spec({ freq: 'weekly', anchorLocalDate: '2026-01-05' });
  assert.deepEqual(recurringDatesFrom({ ...weekly, endKind: 'count', endCount: 2 }, '2026-01-05', 10),
    ['2026-01-05', '2026-01-12']);
  // until_date includes the end date itself.
  assert.deepEqual(recurringDatesFrom({ ...weekly, endKind: 'until_date', endLocalDate: '2026-01-12' }, '2026-01-05', 10),
    ['2026-01-05', '2026-01-12']);
  assert.deepEqual(recurringDatesUpTo({ ...weekly, endKind: 'count', endCount: 3 }, '2026-12-31', 10),
    ['2026-01-05', '2026-01-12', '2026-01-19']);
});

test('next occurrence preview is strictly after the reference date', () => {
  const weekly = spec({ freq: 'weekly', anchorLocalDate: '2026-01-05' });
  assert.deepEqual(nextRecurringDates(weekly, '2026-01-05', 2), ['2026-01-12', '2026-01-19']);
  assert.deepEqual(nextRecurringDates(weekly, '2026-01-06', 1), ['2026-01-12']);
});

test('posting time resolves local noon with the zone offset in minutes', () => {
  const shanghai = recurringPostingTime('2026-01-15', 'Asia/Shanghai');
  assert.equal(shanghai.offsetMinutes, 480);
  assert.equal(new Date(shanghai.occurredAtMs).toISOString(), '2026-01-15T04:00:00.000Z');
});

test('posting time tracks DST transitions at noon in America/New_York', () => {
  // Winter: UTC-5. Summer after 2025-03-09 spring-forward: UTC-4. Noon exists on both sides.
  assert.equal(recurringPostingTime('2025-03-08', 'America/New_York').offsetMinutes, -300);
  assert.equal(recurringPostingTime('2025-03-09', 'America/New_York').offsetMinutes, -240);
  // Fall-back 2025-11-02: back to UTC-5.
  assert.equal(recurringPostingTime('2025-11-01', 'America/New_York').offsetMinutes, -240);
  assert.equal(recurringPostingTime('2025-11-02', 'America/New_York').offsetMinutes, -300);
});

test('amount preview picks the latest segment effective on or before the date', () => {
  const segments = [
    { effectiveLocalDate: '2026-03-01', amountMinor: '2000' },
    { effectiveLocalDate: '2026-01-15', amountMinor: '1500' },
  ];
  assert.equal(recurringAmountOnDate('1000', segments, '2026-01-14'), '1000');
  assert.equal(recurringAmountOnDate('1000', segments, '2026-01-15'), '1500');
  assert.equal(recurringAmountOnDate('1000', segments, '2026-02-28'), '1500');
  assert.equal(recurringAmountOnDate('1000', segments, '2026-03-01'), '2000');
  assert.equal(recurringAmountOnDate('1000', [], '2026-03-01'), '1000');
});

test('local date validation rejects impossible calendar days', () => {
  assert.equal(isValidLocalDate('2024-02-29'), true);
  for (const bad of ['2025-02-29', '2026-04-31', '2026-13-01', '2026-00-10', '2026-01-00', '2026-1-5', '']) {
    assert.equal(isValidLocalDate(bad), false);
  }
});

const ruleInput = (extra = {}) => ({
  name: '房租', kind: 'expense', categoryId: 'housing', currencyId: 'CNY', paidMinor: '300000',
  bookCurrencyId: 'CNY', bookMinor: '300000', accountId: 'cash', counterAccountId: '',
  spendingNatureId: '', includeInBudget: true, includeInAssets: true, balanceMode: 'apply',
  note: '', freq: 'monthly', anchorLocalDate: '2026-01-31', timezoneId: 'Asia/Shanghai',
  autoPost: true, endKind: 'never', endLocalDate: '', endCount: 0, tagIds: [], ...extra,
});

test('rule validation normalizes whitespace and keeps valid input intact', () => {
  const input = ruleInput({ name: '  房租  ', note: '  备注  ' });
  const validated = validateRecurringRule(input);
  assert.equal(validated.name, '房租');
  assert.equal(validated.note, '备注');
  assert.equal(validated.anchorLocalDate, '2026-01-31');
});

test('rule validation rejects inconsistent end conditions', () => {
  assert.throws(() => validateRecurringRule(ruleInput({ endKind: 'until_date', endLocalDate: '2026-01-30' })),
    /RECURRING_RULE_END_BEFORE_ANCHOR/);
  assert.throws(() => validateRecurringRule(ruleInput({ endKind: 'until_date', endLocalDate: '2026-02-30' })),
    /RECURRING_END_DATE_INVALID/);
  assert.throws(() => validateRecurringRule(ruleInput({ endLocalDate: '2026-06-01' })), /RECURRING_END_DATE_UNEXPECTED/);
  assert.throws(() => validateRecurringRule(ruleInput({ endKind: 'count', endCount: 0 })), /RECURRING_END_COUNT_INVALID/);
  assert.throws(() => validateRecurringRule(ruleInput({ endKind: 'count', endCount: 1001 })), /RECURRING_END_COUNT_INVALID/);
  // count endCount is normalized away for non-count rules.
  assert.equal(validateRecurringRule(ruleInput({ endCount: 5 })).endCount, 0);
});

test('rule validation enforces amount, transfer and tag constraints', () => {
  assert.throws(() => validateRecurringRule(ruleInput({ bookMinor: '299999' })), /RECURRING_RULE_BOOK_MISMATCH/);
  // Cross-currency rules may leave the book amount open for the posting-time rate snapshot.
  assert.equal(validateRecurringRule(ruleInput({ currencyId: 'USD', bookMinor: '' })).bookMinor, '');
  assert.throws(() => validateRecurringRule(ruleInput({ paidMinor: '0' })), /RECURRING_AMOUNT_INVALID/);
  assert.throws(() => validateRecurringRule(ruleInput({ kind: 'transfer', counterAccountId: '' })),
    /RECURRING_TRANSFER_ACCOUNTS_INVALID/);
  assert.throws(() => validateRecurringRule(ruleInput({ kind: 'transfer', counterAccountId: 'cash' })),
    /RECURRING_TRANSFER_ACCOUNTS_INVALID/);
  assert.throws(() => validateRecurringRule(ruleInput({ counterAccountId: 'other' })), /RECURRING_COUNTER_ACCOUNT_UNEXPECTED/);
  assert.throws(() => validateRecurringRule(ruleInput({ tagIds: ['t1', 't1'] })), /RECURRING_TAG_INVALID/);
  assert.throws(() => validateRecurringRule(ruleInput({ anchorLocalDate: '2026-02-30' })), /RECURRING_ANCHOR_DATE_INVALID/);
});

const planInput = (extra = {}) => ({
  sourceTransactionId: 'tx-1', accountId: 'credit-card', currencyId: 'CNY', principalMinor: '10000',
  totalPeriods: 3, firstDueLocalDate: '2024-01-31', feeMode: 'none', feeMinor: '', adjustmentNote: '', ...extra,
});

test('installment principal remainder lands on the earliest periods and sums exactly', () => {
  const periods = buildInstallmentPeriods(planInput());
  assert.deepEqual(periods.map(p => p.principalMinor), ['3334', '3333', '3333']);
  assert.equal(periods.reduce((sum, p) => sum + BigInt(p.principalMinor), BigInt(0)).toString(), '10000');
  // Even split: no remainder padding anywhere.
  assert.deepEqual(buildInstallmentPeriods(planInput({ principalMinor: '9999' })).map(p => p.principalMinor),
    ['3333', '3333', '3333']);
});

test('installment due dates collapse into short months then return to the anchor day', () => {
  const periods = buildInstallmentPeriods(planInput());
  assert.deepEqual(periods.map(p => p.dueLocalDate), ['2024-01-31', '2024-02-29', '2024-03-31']);
  assert.equal(installmentDueDateAt('2024-01-31', 13), '2025-01-31');
  assert.equal(installmentDueDateAt('2024-01-31', 14), '2025-02-28');
  // Anchor on the 30th never drifts to the 31st in long months.
  assert.equal(installmentDueDateAt('2024-04-30', 2), '2024-05-30');
});

test('fee modes only shape the preview amounts', () => {
  const perPeriod = buildInstallmentPeriods(planInput({ feeMode: 'per_period', feeMinor: '150' }));
  assert.deepEqual(perPeriod.map(p => p.plannedFeeMinor), ['150', '150', '150']);
  const oneTime = buildInstallmentPeriods(planInput({ feeMode: 'one_time', feeMinor: '450' }));
  assert.deepEqual(oneTime.map(p => p.plannedFeeMinor), ['450', '0', '0']);
  for (const mode of ['none', 'manual']) {
    assert.deepEqual(buildInstallmentPeriods(planInput({ feeMode: mode })).map(p => p.plannedFeeMinor), ['0', '0', '0']);
  }
});

test('plan validation rejects inconsistent shape before any period is built', () => {
  assert.throws(() => validateInstallmentPlan(planInput({ totalPeriods: 0 })), /INVALID_INSTALLMENT_PLAN/);
  assert.throws(() => validateInstallmentPlan(planInput({ totalPeriods: 121 })), /INVALID_INSTALLMENT_PLAN/);
  // Every period must get at least one minor unit of principal.
  assert.throws(() => validateInstallmentPlan(planInput({ principalMinor: '2' })), /INVALID_INSTALLMENT_PLAN/);
  assert.throws(() => validateInstallmentPlan(planInput({ firstDueLocalDate: '2024-02-30' })), /INVALID_INSTALLMENT_PLAN/);
  assert.throws(() => validateInstallmentPlan(planInput({ feeMode: 'per_period', feeMinor: '' })), /INVALID_INSTALLMENT_PLAN/);
  assert.throws(() => validateInstallmentPlan(planInput({ feeMode: 'none', feeMinor: '100' })), /INVALID_INSTALLMENT_PLAN/);
  assert.throws(() => validateInstallmentPlan(planInput({ principalMinor: '0' })), /INVALID_INSTALLMENT_PLAN/);
});
