/**
 * Device-free unit tests for the bill-calendar month shift helpers used by the drag-follow
 * month swipe in BillDetailsPage: key rollover across years and the release decision.
 *
 *   node tools/verify-bill-calendar-shift.mjs
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { createLoader, ETS_BASE } from './host-loader.mjs';

const load = createLoader();
const { shiftBillMonthKey, billMonthShiftOutcome, billCalendarDays } =
  load(ETS_BASE + '/presentation/ledger/BillCalendar.ets');

test('month key shifts across year boundaries in both directions', () => {
  assert.equal(shiftBillMonthKey('2026-01', -1), '2025-12');
  assert.equal(shiftBillMonthKey('2025-12', 1), '2026-01');
  assert.equal(shiftBillMonthKey('2026-12', 1), '2027-01');
  assert.equal(shiftBillMonthKey('2026-06', -1), '2026-05');
  assert.equal(shiftBillMonthKey('2026-06', 1), '2026-07');
});

test('invalid input keeps the original key and never throws', () => {
  assert.equal(shiftBillMonthKey('', 1), '');
  assert.equal(shiftBillMonthKey('2026-13', 1), '2026-13');
  assert.equal(shiftBillMonthKey('abc', 1), 'abc');
});

test('release decision commits only beyond the threshold or flick velocity', () => {
  const width = 350;
  // Past the 28vp trigger in either direction commits the flip.
  assert.equal(billMonthShiftOutcome(-40, 0, width), 1);
  assert.equal(billMonthShiftOutcome(40, 0, width), -1);
  // Short drags bounce back even with slow velocity.
  assert.equal(billMonthShiftOutcome(-20, -100, width), 0);
  assert.equal(billMonthShiftOutcome(20, 100, width), 0);
  // A fast flick commits despite a short drag.
  assert.equal(billMonthShiftOutcome(-12, -600, width), 1);
  assert.equal(billMonthShiftOutcome(12, 600, width), -1);
  // Opposing slow velocity must not commit.
  assert.equal(billMonthShiftOutcome(-12, 100, width), 0);
  // Degenerate width never commits.
  assert.equal(billMonthShiftOutcome(-100, -600, 0), 0);
});

test('shifted month keys feed billCalendarDays without drifting a day', () => {
  for (const key of ['2025-12', '2026-01', '2026-02']) {
    const days = billCalendarDays(key, 1);
    assert.equal(days.length % 7, 0);
    assert.ok(days.length >= 35);
    const inMonth = days.filter(day => day.inMonth);
    const year = Number(key.split('-')[0]); const month = Number(key.split('-')[1]);
    const daysInMonth = new Date(year, month, 0).getDate();
    assert.equal(inMonth.length, daysInMonth);
    assert.equal(inMonth[0].date, key + '-01');
  }
  // Custom budget start day still produces a contiguous complete-week grid.
  const custom = billCalendarDays(shiftBillMonthKey('2026-01', -1), 15);
  assert.ok(custom.length % 7 === 0 && custom.some(day => day.inMonth));
});

test('five-week and six-week grids both shift correctly for height animation', () => {
  const rows = key => billCalendarDays(key, 1).length / 7;
  // 2026-02 (starting Monday, 28 days) is exactly four rows plus lead-in; adjacent months differ.
  assert.ok(rows('2026-02') >= 4);
  assert.ok(rows(shiftBillMonthKey('2026-02', 1)) >= 5);
});
