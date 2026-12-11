/**
 * Host tests for the animated month-shift flow extracted from production BillDetailsPage methods
 * (beginMonthShift/finishMonthShift/applyMonthShift/cancelMonthDrag/shift/selectDay), plus static
 * wiring checks for the Index page transitions. Device acceptance still owns real animations.
 *
 *   node tools/verify-bill-shift-animation.mjs
 */
import { TYPESCRIPT_PATH, hostText } from './host-env.mjs';
import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { createLoader, ETS_BASE } from './host-loader.mjs';

const requireTs = createRequire(import.meta.url);
const ts = requireTs(TYPESCRIPT_PATH);
const { billCalendarDays } = createLoader()(ETS_BASE + '/presentation/ledger/BillCalendar.ets');

const billSource = fs.readFileSync('entry/src/main/ets/components/BillDetailsPage.ets', 'utf8')
  .replace('export struct BillDetailsPage', 'class BillDetailsPage');
const billTree = ts.createSourceFile('bill.ts', billSource, ts.ScriptTarget.Latest, true);
const billClass = billTree.statements.find(node => ts.isClassDeclaration(node) && node.name?.text === 'BillDetailsPage');
const methodNames = ['shift', 'emptyCalendarCells', 'beginMonthShift', 'finishMonthShift', 'applyMonthShift', 'cancelMonthDrag', 'selectDay'];
const methods = methodNames.map(name => {
  const method = billClass.members.find(member => ts.isMethodDeclaration(member) && member.name.getText(billTree) === name);
  assert.ok(method, `missing method ${name}`);
  return method.getText(billTree);
}).join('\n');
const fieldNames = ['monthAnimating', 'pendingSelectedDate'];
const fields = fieldNames.map(name => {
  const field = billClass.members.find(member => ts.isPropertyDeclaration(member) && member.name.getText(billTree) === name);
  assert.ok(field, `missing field ${name}`);
  return field.getText(billTree);
}).join('\n');

function createPage() {
  const finishes = [];
  const context = {
    exports: {},
    $r: value => value,
    I18nText: { get: hostText },
    billCalendarDays,
    shiftBillMonthKey: (key, offset) => {
      const parts = key.split('-');
      const date = new Date(Number(parts[0]), Number(parts[1]) - 1 + offset, 1);
      return date.getFullYear().toString() + '-' + (date.getMonth() + 1).toString().padStart(2, '0');
    },
    MonthlyBudget: { monthForDate: () => '2026-03' },
    Curve: { EaseInOut: 'ease-in-out', EaseOut: 'ease-out' },
    MONTH_SLIDE_MS: 200,
  };
  vm.runInNewContext(
    ts.transpileModule('class Page{' + fields + methods + '}exports.Page=Page;',
      { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText, context);
  const page = new context.exports.Page();
  Object.assign(page, {
    month: '2026-01', targetMonth: '', targetCells: [], calendarDragX: 0, calendarWidth: 350,
    entries: ['old'], selectedDate: '', flowRange: 2,
    workspace: { monthStartDay: 1 },
    isFlow: () => false,
    emptyCalendarCells: page.emptyCalendarCells.bind(page),
    rebuildCalendarCalls: 0, reloadCalls: 0, scrollCalls: 0, tagCountCalls: 0,
    rebuildCalendar() { page.rebuildCalendarCalls++; },
    reload() { page.reloadCalls++; },
    refreshTagBatchCount() { page.tagCountCalls++; },
    scroller: { scrollTo() { page.scrollCalls++; } },
    getUIContext: () => ({ animateTo: (options, apply) => { finishes.push(options.onFinish); apply(); } }),
    finishes,
  });
  return page;
}

// Arrow shift commits an animated flip toward the next month.
{
  const page = createPage();
  page.shift(1);
  assert.equal(page.targetMonth, '2026-02');
  assert.equal(page.monthAnimating, true);
  assert.equal(page.calendarDragX, -350);
  assert.equal(page.month, '2026-01');
  // Target cells are zero-amount grids for the target month.
  assert.ok(page.targetCells.length >= 35);
  assert.ok(page.targetCells.every(cell => cell.incomeMinor === '0' && cell.expenseMinor === '0'));
  // A second input mid-animation is ignored.
  page.shift(1);
  assert.equal(page.targetMonth, '2026-02');
  // Finish commits the month, reloads once and resets selection and offsets.
  page.finishes[0]();
  assert.equal(page.month, '2026-02');
  assert.equal(page.monthAnimating, false);
  assert.equal(page.targetMonth, '');
  assert.equal(page.calendarDragX, 0);
  assert.equal(page.selectedDate, '');
  assert.equal(page.entries.length, 0);
  assert.equal(page.reloadCalls, 1);
  assert.equal(page.scrollCalls, 1);
}

// Previous-month direction slides content to the right.
{
  const page = createPage();
  page.shift(-1);
  assert.equal(page.targetMonth, '2025-12');
  assert.equal(page.calendarDragX, 350);
}

// Adjacent-period day tap animates and keeps the tapped day selected after commit.
{
  const page = createPage();
  page.selectDay({ date: '2025-12-30', day: 30, inMonth: false, secondary: '', festival: false });
  assert.equal(page.targetMonth, '2026-03');
  assert.equal(page.pendingSelectedDate, '2025-12-30');
  assert.equal(page.month, '2026-01');
  page.finishes[0]();
  assert.equal(page.selectedDate, '2025-12-30');
  assert.equal(page.pendingSelectedDate, '');
}

// Same-month day tap still toggles the selection without shifting.
{
  const page = createPage();
  page.selectDay({ date: '2026-01-15', day: 15, inMonth: true, secondary: '', festival: false });
  assert.equal(page.selectedDate, '2026-01-15');
  assert.equal(page.targetMonth, '');
  assert.equal(page.reloadCalls, 0);
  page.selectDay({ date: '2026-01-15', day: 15, inMonth: true, secondary: '', festival: false });
  assert.equal(page.selectedDate, '');
}

// Cancel bounces back without committing a month change.
{
  const page = createPage();
  page.targetMonth = '2026-02';
  page.targetCells = [1];
  page.calendarDragX = -20;
  page.cancelMonthDrag();
  assert.equal(page.calendarDragX, 0);
  page.finishes[0]();
  assert.equal(page.targetMonth, '');
  assert.equal(page.targetCells.length, 0);
  assert.equal(page.month, '2026-01');
  assert.equal(page.reloadCalls, 0);
}

// Static wiring: Index subpage branches carry the slide transition, tabs have a duration,
// and covered layers use the delayed-hide helper.
const indexSource = fs.readFileSync('entry/src/main/ets/pages/Index.ets', 'utf8');
assert.match(indexSource, /animationDuration\(HOME_TAB_SWITCH_MS\)/);
assert.match(indexSource, /private coveredVisibility\(covered: boolean\)/);
assert.match(indexSource, /private syncTransitionSettled\(\)/);
const slidePattern = /TransitionEffect\.asymmetric\(TransitionEffect\.translate\(\{ x: '100%' \}\), TransitionEffect\.translate\(\{ x: '100%' \}\)\)/g;
const slideCount = (indexSource.match(slidePattern) || []).length;
assert.ok(slideCount >= 12, `expected at least 12 slide transition sites, found ${slideCount}`);
// A receipt must have one matching source, even while other detail layers are mounted underneath.
const entryDetailSource = fs.readFileSync('entry/src/main/ets/components/EntryDetailPage.ets', 'utf8');
assert.match(entryDetailSource, /\.geometryTransition\(this\.sharedReceiptId\)/);
assert.match(indexSource, /sharedReceiptId: this\.detailReceiptId\(source\)/);
for (const [prefix, source] of [
  ['home', indexSource],
  ['bill', billSource],
  ['search', fs.readFileSync('entry/src/main/ets/components/LedgerSearchPage.ets', 'utf8')],
  ['account', fs.readFileSync('entry/src/main/ets/components/AccountDetailPage.ets', 'utf8')],
]) {
  assert.ok(source.includes(`'${prefix}-receipt-' + `), `missing card ID for ${prefix}`);
  assert.ok(indexSource.includes(`this.detailLayer('${prefix}-receipt-')`), `missing receipt layer for ${prefix}`);
}
assert.match(indexSource, /\.transition\(this\.detailReceiptId\(source\)\.length > 0 \? TransitionEffect\.IDENTITY/);
assert.match(indexSource, /animateTo\([\s\S]*?this\.detailSharedId = sharedId;\s*this\.detailLoading = false;\s*this\.showDetail = true;/);
assert.match(indexSource, /onFinish: \(\) => \{\s*this\.detailSharedId = '';\s*this\.detail = undefined;\s*this\.detailClosing = false;\s*\} \}, \(\) => \{ this\.showDetail = false; \}\)/);
// The gesture wiring keeps the calendar drag-follow and velocity-aware commit.
assert.match(billSource, /\.onActionUpdate\(\(event: GestureEvent\)/);
assert.match(billSource, /billMonthShiftOutcome\(event\.offsetX, event\.velocityX, this\.calendarWidth\)/);
assert.match(billSource, /\.onActionCancel\(\(\) => \{/);

console.log('PASS bill calendar shift animation: direction, commit-on-finish, re-entry guard, cancel bounce, selection preservation, transition wiring');
