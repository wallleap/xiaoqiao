import { TYPESCRIPT_PATH } from './host-env.mjs';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';

const require = createRequire(import.meta.url);
const ts = require(TYPESCRIPT_PATH);
const ets = new URL('../entry/src/main/ets/', import.meta.url);
function source(file) {
  return ts.createSourceFile(file + '.ts', readFileSync(new URL(file, ets), 'utf8').replace('struct Index', 'class Index'),
    ts.ScriptTarget.Latest, true);
}
function method(tree, owner, name) {
  const declaration = tree.statements.find(node => ts.isClassDeclaration(node) && node.name?.text === owner);
  return declaration.members.find(member => ts.isMethodDeclaration(member) && member.name.getText(tree) === name).getText(tree);
}
function monthForDate() {
  const budget = source('domain/model/MonthlyBudget.ets');
  const names = ['monthForDate', 'period', 'boundary'];
  const declaration = budget.statements.find(node => ts.isClassDeclaration(node) && node.name?.text === 'MonthlyBudget');
  const methods = declaration.members.filter(member => ts.isMethodDeclaration(member) && names.includes(member.name.getText(budget)));
  return `class MonthlyBudget { ${methods.map(member => member.getText(budget)).join('\n')} }`;
}
const tree = source('pages/Index.ets');
const load = method(tree, 'Index', 'loadLedger');
const published = [];
const errors = [];
const books = [
  { id: 'home', monthStartDay: 1 },
  { id: 'travel', monthStartDay: 25 },
];
let active = 'home';
let delayed;
let waitForDelayed;
const workspace = {
  books: async () => books,
  bookId: () => active,
  snapshot: async month => ({ bookId: active, month, tags: [{ id: active + '-tag' }] }),
  transactionColors: book => {
    if (book === delayed) {
      return new Promise(resolve => { waitForDelayed = resolve; });
    }
    return Promise.resolve(book + '-colors');
  },
  prepaidProjects: async () => active === 'travel' ? [{ remainingMinor: '100' }] : [],
};
const context = {
  exports: {}, AppStorage: { get: () => undefined }, LedgerWorkspace: { open: async () => workspace },
  LedgerDataChange: { revision: () => 0 },
  LedgerKind: { All: 'all' }, TransactionColors: { publish: colors => published.push(colors) },
  Diag: { error: (...args) => errors.push(args) },
};
const code = `${monthForDate()}\nexports.Index = class { ${load} };`;
vm.runInNewContext(ts.transpileModule(code, { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText, context);
const page = Object.assign(new context.exports.Index(), {
  getUIContext: () => ({ getHostContext: () => ({}) }),
  hasLocalLedger: () => true,
  ledgerLoadRequest: 0, selectedMonth: '2026-09', ledger: { bookId: 'home' },
  kind: 'income', keyword: 'previous ledger', account: 'cash', selectedTagIds: ['home-tag'],
  pendingAccount: 'cash', pendingTagIds: ['home-tag'], activeSwipeId: 'old-entry',
  ledgerVersion: 0, todayText: () => '2026-11-20', bodyScroller: { scrollTo() {} },
  ledgerReloadTimer: 0, ledgerReloadScheduled: false,
  refreshAccountOverview: async () => undefined, refreshUsage: async () => undefined,
  exitTagBatch: () => undefined,
});
assert.equal(await page.loadLedger(), true);
assert.equal(page.ledger.month, '2026-09');
assert.equal(page.kind, 'income');
assert.equal(page.selectedTagIds.join(','), 'home-tag');

delayed = 'home';
const oldLoad = page.loadLedger();
while (!waitForDelayed) { await Promise.resolve(); }
active = 'travel';
assert.equal(await page.loadLedger(), true);
waitForDelayed('stale-colors');
assert.equal(await oldLoad, false, 'a superseded load must report that it did not apply');
assert.equal(page.ledger.bookId, 'travel');
assert.equal(page.ledger.month, '2026-10');
assert.equal(page.kind, 'all');
for (const name of ['keyword', 'account', 'pendingAccount', 'activeSwipeId']) { assert.equal(page[name], ''); }
assert.equal(page.selectedTagIds.length + page.pendingTagIds.length, 0);
assert.deepEqual(published, ['home-colors', 'travel-colors']);
assert.equal(page.pendingPrepaidCount, 1);
assert.equal(page.loading, false);
assert.equal(errors.length, 0);

active = 'home';
delayed = undefined;
books[0].monthStartDay = 25;
page.ledger = { bookId: 'home', monthStartDay: 1 };
page.selectedMonth = '2026-11';
assert.equal(await page.loadLedger(false), true);
assert.equal(page.ledger.month, '2026-11',
  'a normal same-book refresh must preserve the selected month');
page.ledger = { bookId: 'home', monthStartDay: 1 };
page.selectedMonth = '2026-11';
assert.equal(await page.loadLedger(true), true);
assert.equal(page.ledger.month, '2026-10',
  'restoring an older cycle must move a current-period view to the restored current cycle');
page.selectedMonth = '2026-08';
assert.equal(await page.loadLedger(true), true);
assert.equal(page.ledger.month, '2026-08',
  'restoring a backup must preserve a month the user deliberately browsed');
console.log('PASS book change resets filters and period; restore repositions only the current-period view');
