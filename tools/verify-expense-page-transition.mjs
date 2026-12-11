import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';
import { TYPESCRIPT_PATH } from './host-env.mjs';

const ts = createRequire(import.meta.url)(TYPESCRIPT_PATH);
const source = readFileSync('entry/src/main/ets/pages/Index.ets', 'utf8').replace('struct Index', 'class Index');
const tree = ts.createSourceFile('Index.ts', source, ts.ScriptTarget.Latest, true);
const index = tree.statements.find(node => ts.isClassDeclaration(node) && node.name?.text === 'Index');
assert.ok(index);
const methods = ['expenseSaved', 'closeEditor'].map(name => {
  const method = index.members.find(node => ts.isMethodDeclaration(node) && node.name.getText(tree) === name);
  assert.ok(method, `missing Index.${name}`);
  return method.getText(tree);
});

const Index = vm.runInNewContext(
  ts.transpileModule(`(class { ${methods.join('\n')} });`, { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText,
  { MonthlyBudget: { monthForDate: date => date.slice(0, 7) }, LedgerKind: { All: 'all' } },
);
const page = new Index();
let finishReload;
let scrolls = 0;
Object.assign(page, {
  expenseSlidesVertically: true,
  selectedTab: 4,
  showExpense: true,
  loadLedger: () => new Promise(resolve => { finishReload = resolve; }),
  switchTab: () => assert.fail('saving a new entry should not play a horizontal tab animation'),
  bodyScroller: { scrollTo: () => { scrolls++; } },
});

const saving = page.expenseSaved('2026-12-11');
assert.equal(page.selectedTab, 0);
assert.equal(page.selectedMonth, '2026-12');
assert.equal(page.showExpense, true, 'keep the editor visible until the ledger is ready');
page.closeEditor();
assert.equal(page.showExpense, true, 'a second back action must not interrupt the saved exit');
finishReload();
await saving;
assert.equal(page.showExpense, false);
assert.equal(scrolls, 1);

assert.match(source, /\.transition\(this\.expensePageTransition\(\)\)/);
assert.match(source, /translate\(\{ y: '100%' \}\)\.animation\(\{ duration: NEW_EXPENSE_ENTER_MS, curve: Curve\.EaseOut \}\)/);
assert.match(source, /translate\(\{ y: '100%' \}\)\.animation\(\{ duration: NEW_EXPENSE_EXIT_MS, curve: Curve\.EaseIn \}\)/);
assert.match(source, /this\.expenseSlidesVertically = !fromPrepaid/);
assert.match(source, /this\.expenseSlidesVertically = false;\s*this\.editingEntry = this\.detail/);
console.log('PASS expense page transition: vertical new-entry flow, save sequencing and editor routing');
