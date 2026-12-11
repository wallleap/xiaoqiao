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
const load = createLoader();
const { billCalendarDays } = load(ETS_BASE + '/presentation/ledger/BillCalendar.ets');
const { shiftedRange, parseLocalDate, localDate } = load(ETS_BASE + '/presentation/statistics/StatisticsPeriod.ets');

const billSource = fs.readFileSync('entry/src/main/ets/components/BillDetailsPage.ets', 'utf8')
  .replace('export struct BillDetailsPage', 'class BillDetailsPage');
const billTree = ts.createSourceFile('bill.ts', billSource, ts.ScriptTarget.Latest, true);
const billClass = billTree.statements.find(node => ts.isClassDeclaration(node) && node.name?.text === 'BillDetailsPage');
const methodNames = [
  'shift', 'emptyCalendarCells', 'beginMonthShift', 'finishMonthShift', 'applyMonthShift', 'cancelMonthDrag', 'selectDay',
  'canMoveFlowPeriod', 'flowRangeName', 'shiftedFlowPeriod', 'flowPeriodPageX', 'updateFlowPeriodDrag',
  'endFlowPeriodDrag', 'settleFlowPeriod', 'resetFlowPeriodMotion', 'resetFlow', 'viewChanged',
  'selectFlowRange', 'pickCustomStart', 'tagBackHandler', 'beginSwitch',
];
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
    billCalendarDays, shiftedRange, parseLocalDate, localDate,
    shiftBillMonthKey: (key, offset) => {
      const parts = key.split('-');
      const date = new Date(Number(parts[0]), Number(parts[1]) - 1 + offset, 1);
      return date.getFullYear().toString() + '-' + (date.getMonth() + 1).toString().padStart(2, '0');
    },
    MonthlyBudget: { monthForDate: () => '2026-03' },
    Curve: { EaseInOut: 'ease-in-out', EaseOut: 'ease-out' },
    MONTH_SLIDE_MS: 200, FLOW_PERIOD_SLIDE_MS: 200, FLOW_PERIOD_FLING_SPEED: 400,
  };
  vm.runInNewContext(
    ts.transpileModule('class Page{' + fields + methods + '}exports.Page=Page;',
      { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText, context);
  const page = new context.exports.Page();
  Object.assign(page, {
    month: '2026-01', targetMonth: '', targetCells: [], calendarDragX: 0, calendarWidth: 350,
    entries: ['old'], selectedDate: '', flowRange: 2, viewSelection: [1], switchReveal: 1, switchDirection: 1,
    workspace: { monthStartDay: 1 },
    isFlow: () => false,
    emptyCalendarCells: page.emptyCalendarCells.bind(page),
    rebuildCalendarCalls: 0, reloadCalls: 0, scrollCalls: 0, tagCountCalls: 0,
    rebuildCalendar() { page.rebuildCalendarCalls++; },
    reload() { page.reloadCalls++; },
    refreshTagBatchCount() { page.tagCountCalls++; },
    scroller: { scrollTo() { page.scrollCalls++; } },
    getUIContext: () => ({ animateTo: (options, apply) => { if (options.onFinish) { finishes.push(options.onFinish); } apply(); } }),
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

// Flow dates and statement rows share one motion, with a single reload at settlement.
{
  const page = createPage();
  page.isFlow = () => true;
  page.flowRange = 3;
  page.flowPeriod = { startDate: '2026-12-28', endDateExclusive: '2027-01-04', bucketUnit: 'day' };
  page.flowNavigatorWidth = 320;
  page.flowAnimationVersion = 0;
  page.resetFlowPeriodMotion();
  page.draggingFlowPeriod = true;
  page.updateFlowPeriodDrag(-64);
  assert.equal(page.flowPeriodPageX(0), '-20%');
  assert.equal(page.flowPeriodPageX(1), '80%');
  page.endFlowPeriodDrag(-64, 0);
  page.finishes.shift()();
  assert.equal(page.reloadCalls, 0);
  assert.equal(page.flowPeriodPageX(0), '0%');

  page.draggingFlowPeriod = true;
  page.endFlowPeriodDrag(-80, 0);
  assert.equal(page.flowPeriod.startDate, '2026-12-28');
  assert.equal(page.flowPeriodPageX(1), '0%');
  page.shift(1);
  assert.equal(page.finishes.length, 1);
  page.finishes.shift()();
  assert.equal(page.flowPeriod.startDate, '2027-01-04');
  assert.equal(page.reloadCalls, 1);
  assert.equal(page.scrollCalls, 1);

  page.draggingFlowPeriod = true;
  page.endFlowPeriodDrag(32, 450);
  assert.equal(page.flowPeriodPageX(-1), '0%');
  page.finishes.shift()();
  assert.equal(page.flowPeriod.startDate, '2026-12-28');

  page.shift(1);
  page.isFlow = () => false;
  page.viewChanged();
  page.finishes.shift()();
  assert.equal(page.flowPeriod.startDate, '2026-12-28');
  assert.equal(page.reloadCalls, 3, 'switching to calendar invalidates the pending flow transition');

  page.isFlow = () => true;
  for (const range of [0, 4]) {
    page.flowRange = range;
    assert.equal(page.canMoveFlowPeriod(), false);
    page.shift(1);
    assert.equal(page.finishes.length, 0);
  }
}
const flowNavigator = billSource.slice(billSource.indexOf('private flowPeriodNavigator()'), billSource.indexOf('private fixedPeriodControls()'));
assert.match(flowNavigator, /PanGesture\(\{ direction: PanDirection.Horizontal/);
assert.equal((billSource.match(/\.translate\(\{ x: this\.flowPeriodPageX\(0\) \}\)/g) || []).length, 2);
assert.match(billSource, /\.translate\(\{ x: \(1 - this\.switchReveal\) \* 28 \* this\.switchDirection \}\)/, 'inner list carries the kind/view switch reveal offset');

// Opening and cancelling the custom-date sheet must leave the active flow range intact.
{
  const page = createPage();
  page.isFlow = () => true;
  page.flowRange = 1;
  page.flowPeriod = { startDate: '2030-01-01', endDateExclusive: '2031-01-01', bucketUnit: 'month' };
  page.flowAnimationVersion = 0;
  page.shift(1);
  page.selectFlowRange(4);
  assert.equal(page.showRangeSheet, true);
  assert.equal(page.draftStart, '2030-01-01');
  assert.equal(page.draftEnd, '2030-12-31');
  assert.equal(page.flowRange, 1);
  page.finishes.shift()();
  assert.equal(page.flowPeriod.startDate, '2030-01-01');
  assert.equal(page.tagBackHandler(), true);
  assert.equal(page.showRangeSheet, false);
  assert.equal(page.reloadCalls, 0);
}
assert.match(billSource, /Column\(\)\.width\(0\)\.height\(0\)\.hitTestBehavior\(HitTestMode\.None\)\s*\.bindSheet\(\$\$this\.showEntryTagSheet,/);
assert.match(billSource, /\.expandSafeArea\(\[SafeAreaType\.SYSTEM\], \[SafeAreaEdge\.TOP, SafeAreaEdge\.BOTTOM\]\)\s*\.bindSheet\(\$\$this\.showRangeSheet,/);

// Static wiring: Index subpage branches carry the slide transition, tabs have a duration,
// and covered layers use the delayed-hide helper.
const indexSource = fs.readFileSync('entry/src/main/ets/pages/Index.ets', 'utf8');
assert.match(indexSource, /animationDuration\(HOME_TAB_SWITCH_MS\)/);
assert.match(indexSource, /private coveredVisibility\(covered: boolean\)/);
assert.match(indexSource, /private syncTransitionSettled\(\)/);
const slidePattern = /TransitionEffect\.asymmetric\(TransitionEffect\.translate\(\{ x: '100%' \}\), TransitionEffect\.translate\(\{ x: '100%' \}\)\)/g;
const slideCount = (indexSource.match(slidePattern) || []).length;
assert.ok(slideCount >= 12, `expected at least 12 slide transition sites, found ${slideCount}`);
// Only the detail layer belonging to the tapped card may use its measured bounds.
const entryDetailSource = fs.readFileSync('entry/src/main/ets/components/EntryDetailPage.ets', 'utf8');
assert.match(entryDetailSource, /\.onAreaChange\(\(_old: Area, area: Area\) => \{ this\.onReceiptLayout\(area\); \}\)/);
assert.match(indexSource, /onReceiptLayout: \(area: Area\) => \{ this\.startEntryCardReveal\(source, area\); \}/);
assert.match(indexSource, /\.id\(entry\.id\)\.onClick\([^\n]*'home-receipt-' \+ entry\.id/);
assert.ok(indexSource.includes(".id('home-receipt-' + entry.id + '-amount')"));
assert.ok(indexSource.includes('.id(`ledger-category-disc-${entry.id}`)'));
assert.ok(indexSource.includes("this.detailLayer('home-receipt-')"));
for (const [prefix, source] of [
  ['bill', billSource],
  ['search', fs.readFileSync('entry/src/main/ets/components/LedgerSearchPage.ets', 'utf8')],
  ['account', fs.readFileSync('entry/src/main/ets/components/AccountDetailPage.ets', 'utf8')],
]) {
  assert.ok(source.includes(`.id('${prefix}-receipt-' + `), `missing card ID for ${prefix}`);
  for (const element of ['icon', 'amount', 'title']) {
    const item = prefix === 'account' ? 'item' : 'entry';
    assert.ok(source.includes(`.id('${prefix}-receipt-' + ${item}.id + '-${element}')`),
      `missing ${element} return target for ${prefix}`);
  }
  if (prefix !== 'account') {
    assert.ok(source.includes(`.id('${prefix}-receipt-' + entry.id + '-account-name')`));
  }
  assert.ok(indexSource.includes(`this.detailLayer('${prefix}-receipt-')`), `missing receipt layer for ${prefix}`);
}
assert.match(indexSource, /\.clipShape\(this\.entryRevealFor\(source\) \? this\.cardRevealClip\(this\.entryCardReveal, this\.entryRevealProgress\) : undefined\)/);
assert.match(indexSource, /\.transition\(this\.entryRevealFor\(source\) \? TransitionEffect\.IDENTITY/);
// The gesture wiring keeps the calendar drag-follow and velocity-aware commit.
assert.match(billSource, /\.onActionUpdate\(\(event: GestureEvent\)/);
assert.match(billSource, /billMonthShiftOutcome\(event\.offsetX, event\.velocityX, this\.calendarWidth\)/);
assert.match(billSource, /\.onActionCancel\(\(\) => \{/);

console.log('PASS bill calendar shift animation: direction, commit-on-finish, re-entry guard, cancel bounce, selection preservation, transition wiring');
