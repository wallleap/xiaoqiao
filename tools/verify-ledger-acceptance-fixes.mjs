import { TYPESCRIPT_PATH } from './host-env.mjs';
// Exercise production workspace and page methods with no native database or device.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';

const require = createRequire(import.meta.url);
const ts = require(TYPESCRIPT_PATH);
const root = new URL('../entry/src/main/ets/', import.meta.url);

function loadMethods(path, owner, names, globals = {}) {
  const source = readFileSync(new URL(path, root), 'utf8').replace(/(?:export )?struct /, 'class ');
  const tree = ts.createSourceFile(path, source, ts.ScriptTarget.Latest, true);
  const declaration = tree.statements.find(node => ts.isClassDeclaration(node) && node.name?.text === owner);
  const methods = names.map(name =>
    declaration.members.find(node => ts.isMethodDeclaration(node) && node.name.getText(tree) === name).getText(tree)
  );
  const code = ts.transpileModule(`exports.TestClass = class { ${methods.join('\n')} }`,
    { compilerOptions: { target: ts.ScriptTarget.ES2020 }, reportDiagnostics: true });
  assert.equal(code.diagnostics.length, 0);
  const context = { exports: {}, ...globals };
  vm.runInNewContext(code.outputText, context);
  return context.exports.TestClass;
}

let inserts = [];
let seals = 0;
let plan = { planState: 'active', remainingMinor: '500000', deleted: false };
let periods = [
  { periodId: 'paid', remainingMinor: '0' },
  { periodId: 'partial', remainingMinor: '50000' },
  { periodId: 'remaining', remainingMinor: '450000' },
];
let funds = 500000n;
const installment = {
  planById: async () => plan,
  listPeriods: async () => periods,
  insertAllocations: async (_db, book, repayment, entries, operationId) => {
    const total = entries.reduce((value, row) => value + BigInt(row.amountMinor), 0n);
    if (total > funds) throw Error('INSTALLMENT_REPAYMENT_OVERALLOCATED');
    inserts.push({ book, repayment, entries: JSON.parse(JSON.stringify(entries)), operationId });
  },
  seal: async () => { seals++; },
};
const occurrence = { occurrenceRevision: 3, currencyId: 'CNY', counterAccountId: 'destination', status: 'pending' };
let adjustment;
let postCount = 0;
const recurrence = {
  occurrenceById: async () => occurrence,
  setOccurrenceAdjustments: async (_db, ...args) => { adjustment = args.slice(0, 5); return 1; },
};
const storeGlobals = { RdbInstallmentPlans: installment, RdbRecurringRules: recurrence,
  currencyUnit: code => code, isValidLocalDate: value => value === '2026-12-03',
  Money: { fromMinorText: value => ({ toSafeMinorNumber: () => Number(value) }) } };
// LedgerWorkspace forwards these to its installment and recurring stores; exercise the store methods directly.
const Workspace = loadMethods('data/rdb/LedgerInstallmentStore.ets', 'LedgerInstallmentStore', ['settleInstallmentPlan'], storeGlobals);
const Recurring = loadMethods('data/rdb/LedgerRecurringStore.ets', 'LedgerRecurringStore',
  ['adjustRecurringOccurrence', 'confirmRecurringOccurrence'], storeGlobals);
const workspace = new Workspace();
workspace.adjustRecurringOccurrence = Recurring.prototype.adjustRecurringOccurrence;
workspace.confirmRecurringOccurrence = Recurring.prototype.confirmRecurringOccurrence;
workspace.scope = { session: { write: work => work({ querySql: async (_sql, args) => ({
  goToFirstRow: () => args[0] === 'cash' || args[0] === 'usd',
  getString: () => args[0] === 'usd' ? 'USD' : 'CNY', close() {},
}) }) }, activeBookFromMeta: async () => 'book-a' };
workspace.requireInstallmentPlanBook = async (_db, id, book) => { assert.equal(id + book, 'planbook-a'); };
workspace.requireInstallmentRepaymentBook = async (_db, repayment, book) => {
  if (repayment !== 'repayment' || book !== 'book-a') throw Error('LEDGER_BOOK_CHANGED');
};
workspace.requireOccurrenceBook = async (_db, id, book) => { assert.equal(id + book, 'occbook-a'); };
workspace.scope.recurringPoster = { post: async () => { postCount++; return 'tx'; } };

await assert.rejects(workspace.settleInstallmentPlan('plan', 'repayment', '600000', 'old-preview'), /INSTALLMENT_PLAN_CHANGED/);
await assert.rejects(workspace.settleInstallmentPlan('plan', 'other-book', '500000', 'wrong-book'), /LEDGER_BOOK_CHANGED/);
funds = 499999n;
await assert.rejects(workspace.settleInstallmentPlan('plan', 'repayment', '500000', 'insufficient'), /INSTALLMENT_REPAYMENT_OVERALLOCATED/);
assert.equal(inserts.length, 0);
assert.equal(seals, 0);
funds = 500000n;
await workspace.settleInstallmentPlan('plan', 'repayment', '500000', 'success');
assert.deepEqual(inserts[0], { book: 'book-a', repayment: 'repayment', operationId: 'success',
  entries: [{ periodId: 'partial', amountMinor: '50000', note: '' }, { periodId: 'remaining', amountMinor: '450000', note: '' }] });
assert.equal(seals, 1);
plan = { ...plan, planState: 'settled', remainingMinor: '0' };
await assert.rejects(workspace.settleInstallmentPlan('plan', 'repayment', '500000', 'second'), /INSTALLMENT_PLAN_CHANGED/);

await assert.rejects(workspace.adjustRecurringOccurrence('occ', '250', '2026-12-03', 'cash', 2), /RECURRING_OCCURRENCE_CHANGED/);
await assert.rejects(workspace.adjustRecurringOccurrence('occ', '250', '2026-02-31', 'cash', 3), /INVALID_RECURRING_RULE/);
await assert.rejects(workspace.adjustRecurringOccurrence('occ', '250', '2026-12-03', 'usd', 3), /RECURRING_ACCOUNT_CURRENCY/);
await assert.rejects(workspace.adjustRecurringOccurrence('occ', '250', '2026-12-03', 'destination', 3), /RECURRING_RULE_TRANSFER_ACCOUNTS_REQUIRED/);
assert.equal(adjustment, undefined);
await workspace.adjustRecurringOccurrence('occ', '250', '2026-12-03', 'cash', 3);
assert.deepEqual(Array.from(adjustment), ['occ', '250', '2026-12-03', 'cash', 3]);
occurrence.occurrenceRevision = 4;
await assert.rejects(workspace.confirmRecurringOccurrence('occ', undefined, 3), /RECURRING_OCCURRENCE_CHANGED/);
assert.equal(postCount, 0);
assert.equal(await workspace.confirmRecurringOccurrence('occ', undefined, 4), 'tx');

const RecurrencePage = loadMethods('components/RecurrenceManagePage.ets', 'RecurrenceManagePage',
  ['openAdjustment', 'saveAdjustment', 'handleBack'],
  { ExpenseAmountInput: { nonnegative: value => ({ minor: BigInt(value), toSafeMinorNumber: () => Number(value) }) },
    currencyUnit: code => code, $r: key => key, I18nText: { get: key => key } });
const page = Object.assign(new RecurrencePage(), { workspace, workingId: '', occurrenceAmount: () => '250',
  reload: async () => {}, toast: () => {} });
page.openAdjustment({ ...occurrence, occurrenceId: 'occ', paidMinor: '200', accountId: 'cash',
  actualLocalDate: '2026-12-03', scheduledLocalDate: '2026-12-01' });
assert.equal(page.showAdjustment, true);
await page.saveAdjustment();
assert.equal(page.showAdjustment, false);
assert.deepEqual(Array.from(adjustment), ['occ', '250', '2026-12-03', 'cash', 4]);
console.log('PASS real workspace and page methods: settlement guards, complete allocations, per-occurrence overrides and stale confirmation');

const settlementRequests = [];
const InstallmentPage = loadMethods('components/InstallmentDetailPage.ets', 'InstallmentDetailPage',
  ['confirmSettle', 'confirmSettlementLink', 'attemptClose', 'loadCandidates',
    'finishWorking', 'finishLinking', 'flushPendingRefresh'],
  { $r: key => key, I18nText: { get: key => key }, util: { generateRandomUUID: () => 'settle-operation' } });
const settlementPage = Object.assign(new InstallmentPage(), {
  planId: 'plan', plan: { planState: 'active', accountId: 'credit' }, request: 0, working: false, linking: false,
  candidateRequest: 0, refreshPending: false, refreshing: false,
  load: async () => {}, toast: () => {}, onClose: () => assert.fail('Back from the sheet must keep the parent page'),
  workspace: {
    installmentSettlementPreview: async () => ({ remainingMinor: '500000', openPeriodCount: 5 }),
    installmentRepaymentCandidates: async () => [
      { transactionId: 'under', remainingMinor: '499999' }, { transactionId: 'full', remainingMinor: '500000' },
    ],
    settleInstallmentPlan: async (...args) => { settlementRequests.push(args); },
  },
});
const loadCandidates = settlementPage.loadCandidates.bind(settlementPage);
let candidateLoad;
settlementPage.loadCandidates = () => { candidateLoad = loadCandidates(); };
await settlementPage.confirmSettle();
await candidateLoad;
assert.equal(settlementPage.showLinkSheet, true);
assert.equal(settlementRequests.length, 0);
assert.equal(settlementPage.candidates.length, 1);
assert.equal(settlementPage.candidates[0].transactionId, 'full');
assert.equal(settlementPage.attemptClose(), true);
assert.equal(settlementPage.showLinkSheet, false);
assert.equal(settlementRequests.length, 0);
await settlementPage.confirmSettle();
await candidateLoad;
await settlementPage.confirmSettlementLink(settlementPage.workspace, settlementPage.candidates[0]);
assert.deepEqual(settlementRequests, [['plan', 'full', '500000', 'settle-operation']]);

const quoteDates = [];
const QuoteWorkspace = loadMethods('data/rdb/LedgerRecurringStore.ets', 'LedgerRecurringStore', ['quoteForOccurrence'], {
  OfficialExchangeRates: { quote: async (_from, _to, date) => { quoteDates.push(date); return { rate: '7', date }; } },
});
const quoteWorkspace = new QuoteWorkspace();
const original = { currencyId: 'USD', bookCurrencyId: 'CNY', bookMinor: '7000',
  scheduledLocalDate: '2026-12-01', actualLocalDate: '', amountMinor: '' };
await quoteWorkspace.quoteForOccurrence(original);
await quoteWorkspace.quoteForOccurrence({ ...original, actualLocalDate: '2026-12-03' });
assert.deepEqual(quoteDates, ['2026-12-01', '2026-12-03']);
const Poster = loadMethods('data/rdb/RecurringPoster.ets', 'RecurringPoster', ['resolveBookPaid'], {
  Money: { fromMinorText: value => BigInt(value) }, currencyUnit: code => code,
  ExchangeRate: class { constructor(_from, _to, rate) { this.rate = BigInt(rate); }
    convert(amount) { return amount.minor * this.rate; } },
});
const poster = new Poster();
const changedAmount = { ...original, amountMinor: '2000' };
assert.equal(poster.resolveBookPaid(original, { minor: 1000n, currency: 'USD' }, { rate: '7' }), 7000n);
assert.equal(poster.resolveBookPaid(changedAmount, { minor: 2000n, currency: 'USD' }, { rate: '7' }), 14000n);
console.log('PASS settlement sheet excludes underfunded repayment and cancels safely; occurrence FX uses actual date and changed amount');

const recurringPath = 'domain/model/RecurringEntry.ets';
const recurringModule = ts.transpileModule(readFileSync(new URL(recurringPath, root), 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
});
const calendar = { exports: {}, require: () => ({}) };
vm.runInNewContext(recurringModule.outputText, calendar);
const { recurringDateInZone, recurringOccurrenceDue, recurringPostingTime } = calendar.exports;
const sameInstant = Date.parse('2026-12-01T00:01:00Z');
assert.equal(recurringDateInZone(sameInstant, 'Asia/Shanghai'), '2026-12-01');
assert.equal(recurringDateInZone(sameInstant, 'America/Los_Angeles'), '2026-11-30');
const due = { scheduledLocalDate: '2026-12-01', actualLocalDate: '' };
assert.equal(recurringOccurrenceDue({ ...due, timezoneId: 'Asia/Shanghai' }, sameInstant), true);
assert.equal(recurringOccurrenceDue({ ...due, timezoneId: 'America/Los_Angeles' }, sameInstant), false);
assert.equal(recurringOccurrenceDue({ ...due, timezoneId: 'Asia/Shanghai', actualLocalDate: '2026-12-02' }, sameInstant), false);
assert.equal(recurringPostingTime('2026-03-07', 'America/Los_Angeles').offsetMinutes, -480);
assert.equal(recurringPostingTime('2026-03-08', 'America/Los_Angeles').offsetMinutes, -420);
const india = recurringPostingTime('2026-12-01', 'Asia/Kolkata');
assert.equal(india.offsetMinutes, 330);
assert.equal(india.occurredAtMs, Date.parse('2026-12-01T06:30:00Z'));

const MainPage = loadMethods('pages/Index.ets', 'Index', ['refreshRecurringOnShow']);
let count = 0;
let reloads = 0;
let activeBook = 'book-a';
let finishSync;
const foreground = Object.assign(new MainPage(), { loading: false, loadError: '', backupBusy: true,
  loadLedger: async () => { reloads++; }, workspace: {
    bookId: () => activeBook,
    syncRecurringOccurrences: () => { count++; return new Promise(resolve => { finishSync = resolve; }); },
  },
});
await foreground.refreshRecurringOnShow();
assert.equal(count, 0);
foreground.backupBusy = false;
const started = foreground.refreshRecurringOnShow();
await foreground.refreshRecurringOnShow();
assert.equal(count, 1);
finishSync(2);
await started;
assert.equal(reloads, 1);
const switched = foreground.refreshRecurringOnShow();
activeBook = 'book-b';
finishSync(1);
await switched;
assert.equal(reloads, 1);
assert.equal(foreground.syncingRecurring, false);
console.log('PASS rule timezone, DST, postponed dates, foreground resync and stale book refresh protection');
