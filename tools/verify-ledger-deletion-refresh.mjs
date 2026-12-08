/** Device-free regression checks for post-delete ledger row refresh and deletion feedback. */
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { TYPESCRIPT_PATH } from './host-env.mjs';

const require = createRequire(import.meta.url);
const ts = require(TYPESCRIPT_PATH);

const source = fs.readFileSync('entry/src/main/ets/pages/Index.ets', 'utf8');

test('ledger rows are observable state and ForEach renders that state directly', () => {
  assert.match(source, /@State private recordRows: LedgerRecordRow\[\] = \[\];/);
  assert.match(source, /this\.recordRows = this\.buildRecordRows\(\);/);
  assert.match(source, /ForEach\(this\.recordRows, \(row: LedgerRecordRow\) =>/);
  assert.doesNotMatch(source, /LedgerRecordSource|recordSource/);
});

test('delete feedback distinguishes stale rows and installment locks', () => {
  const start = source.indexOf('  private deleteErrorText(');
  const end = source.indexOf('  private async confirmDelete(', start);
  assert.notEqual(start, -1);
  assert.notEqual(end, -1);
  const method = source.slice(start, end);
  assert.match(method, /INSTALLMENT_SOURCE_LOCKED/);
  assert.match(method, /INSTALLMENT_REPAYMENT_LOCKED/);
  assert.match(method, /TRANSACTION_NOT_FOUND/);
  assert.match(method, /idx_62/);
  const confirm = source.slice(end, source.indexOf('  private budgetProgress()', end));
  assert.match(confirm, /this\.deleteErrorText\(error as Error\)/);
});


function resultRows(rows) {
  let at = -1;
  return {
    goToFirstRow() { at = 0; return rows.length > 0; },
    getLong(index) { return Number(rows[at][index]); },
    getString(index) { return rows[at][index] === null ? '' : String(rows[at][index]); },
    isColumnNull(index) { return rows[at][index] === null; },
    close() {}
  };
}

function deletionHarness(scenario) {
  const source = fs.readFileSync('entry/src/main/ets/data/rdb/LedgerWorkspace.ets', 'utf8');
  const tree = ts.createSourceFile('workspace.ts', source, ts.ScriptTarget.Latest, true);
  const workspaceClass = tree.statements.find((node) => ts.isClassDeclaration(node) && node.name?.text === 'LedgerWorkspace');
  const method = workspaceClass.members.find((node) => ts.isMethodDeclaration(node) && node.name.getText(tree) === 'deleteEntry').getText(tree);
  class Predicates {
    constructor(table) { this.table = table; }
    equalTo() { return this; }
    isNull() { return this; }
  }
  const context = {
    exports: {},
    RdbRecoveryRepository: { remove: async () => { throw new Error('unexpected recovery deletion'); } },
    relationalStore: { RdbPredicates: Predicates }
  };
  vm.runInNewContext(ts.transpileModule('class Harness {' + method + '}\nexports.Harness=Harness;',
    { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText, context);
  let updates = 0;
  const db = {
    async querySql(sql) {
      if (sql.includes('FROM v_expense_recoveries')) { return resultRows([]); }
      if (sql.includes('FROM expense_recoveries WHERE transaction_id=?')) { return resultRows([]); }
      if (sql.startsWith('SELECT revision,kind,group_id FROM transactions')) { return resultRows([[1, 'expense', null]]); }
      if (sql.includes('FROM installment_plans')) { return resultRows(scenario.sourceRows); }
      if (sql.includes('FROM installment_payment_allocations')) { return resultRows(scenario.repaymentRows); }
      throw new Error('unexpected query: ' + sql);
    },
    async update() { updates++; return 1; }
  };
  const workspace = new context.exports.Harness();
  workspace.session = { write: (operation) => operation(db) };
  workspace.activeBookFromMeta = async () => 'b1';
  return { workspace, updates: () => updates };
}

test('deleteEntry reports installment locks before touching the transaction', async () => {
  const source = deletionHarness({ sourceRows: [[1]], repaymentRows: [] });
  await assert.rejects(source.workspace.deleteEntry('tx'), /^Error: INSTALLMENT_SOURCE_LOCKED$/);
  assert.equal(source.updates(), 0);

  const repayment = deletionHarness({ sourceRows: [], repaymentRows: [[1]] });
  await assert.rejects(repayment.workspace.deleteEntry('tx'), /^Error: INSTALLMENT_REPAYMENT_LOCKED$/);
  assert.equal(repayment.updates(), 0);

  const unlocked = deletionHarness({ sourceRows: [], repaymentRows: [] });
  await unlocked.workspace.deleteEntry('tx');
  assert.equal(unlocked.updates(), 1);
});

console.log('PASS ledger deletion refresh and feedback checks');
