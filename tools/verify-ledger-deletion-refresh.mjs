/** Device-free regression checks for post-delete ledger row refresh and deletion feedback. */
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';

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

console.log('PASS ledger deletion refresh and feedback checks');
