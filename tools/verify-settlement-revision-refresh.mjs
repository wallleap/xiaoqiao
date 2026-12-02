import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';

const require = createRequire(import.meta.url);
const ts = require('/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor/node_modules/typescript/lib/typescript.js');
const ets = new URL(process.env.ETS_ROOT ?? '../entry/src/main/ets/', import.meta.url);
const file = 'data/rdb/RdbExpenseShares.ets';
const text = readFileSync(new URL(file, ets), 'utf8');
const tree = ts.createSourceFile(file + '.ts', text, ts.ScriptTarget.Latest, true);
const declaration = tree.statements.find(node => ts.isClassDeclaration(node) && node.name?.text === 'RdbExpenseShares');
function pick(name) {
  const member = declaration.members.find(node => ts.isMethodDeclaration(node) && node.name.getText(tree) === name);
  return member.getText(tree);
}

const context = {
  exports: {},
  util: { generateRandomUUID: () => 'uuid-1' },
  Diag: { error: () => {} },
  relationalStore: {
    RdbPredicates: class {
      constructor(table) { this.table = table; this.clauses = []; }
      equalTo(column, value) { this.clauses.push(['eq', column, value]); return this; }
      isNull(column) { this.clauses.push(['null', column]); return this; }
    }
  }
};
const code = `exports.shares = class { ${pick('insertSettlement')}\n${pick('undoSettlement')} };`;
vm.runInNewContext(ts.transpileModule(code, { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText, context);
const shares = context.exports.shares;

function resultSet(rows) {
  return { goToFirstRow: () => rows.length > 0, getString: (index) => rows[0][index], getLong: (index) => rows[0][index], close: () => {} };
}

function makeDb(calls, { bump = 1, update = 1, rows = [['t1', 4]], parentRows = [[4]] } = {}) {
  return {
    insert: async (table, values) => { calls.push(['insert', table, values]); return 1; },
    update: async (values, predicates) => {
      calls.push(['update', predicates.table, values, predicates]);
      return predicates.table === 'transactions' ? bump : update;
    },
    querySql: async (sql, params) => {
      calls.push(['querySql', sql, params]);
      if (sql.includes('SELECT s.transaction_id')) { return resultSet(rows); }
      if (sql.includes('SELECT revision FROM transactions')) { return resultSet(parentRows); }
      return resultSet([]);
    }
  };
}

function findBump(calls) {
  return calls.find((call) => call[0] === 'update' && call[1] === 'transactions' && call[2].revision !== undefined);
}

function assertClause(bump, column, value) {
  assert.ok(bump[3].clauses.some((clause) => clause[0] === 'eq' && clause[1] === column && clause[2] === value),
    `transactions 更新须按 ${column}=${value} 过滤`);
}

const settlement = { memberId: 'm1', transactionId: 't1', bookId: 'b1', direction: 'received', accountId: 'a1',
  currencyId: 'CNY', amountMinor: 6000n, bookMinor: 6000n, occurredAtMs: 1000, localDate: '2026-12-02', note: '' };

// 问题15回归：记结算落库后必须递增父账目 revision，使详情页 ForEach（键 id+':'+revision）重建刷新。
{
  const calls = [];
  const id = await shares.insertSettlement(makeDb(calls), settlement, 100);
  assert.equal(id, 'uuid-1');
  const insertAt = calls.findIndex((call) => call[0] === 'insert' && call[1] === 'expense_share_settlements');
  const parentRead = calls.find((call) => call[0] === 'querySql' && call[1].includes('SELECT revision FROM transactions'));
  const bump = findBump(calls);
  assert.ok(insertAt >= 0, '结算行必须落库');
  assert.ok(parentRead, '落库前须读父账目 revision');
  assert.ok(bump, '落库后必须递增父账目 revision（缺失即详情页分摊区不刷新）');
  assert.equal(bump[2].revision, 5, 'revision 须按读取值 +1');
  assert.equal(bump[2].updated_at_ms, 100);
  assert.ok(calls.indexOf(parentRead) < insertAt && calls.indexOf(bump) > insertAt, '顺序：读父 → 落库 → 递增');
  assertClause(bump, 'id', 't1');
  assertClause(bump, 'book_id', 'b1');
  assert.ok(bump[3].clauses.some((clause) => clause[0] === 'null' && clause[1] === 'deleted_at_ms'), '父账目须按未软删过滤');
}

// 父账目缺失（软删/跨账本）→ 明确失败，不得静默落库。
{
  const calls = [];
  await assert.rejects(() => shares.insertSettlement(makeDb(calls, { parentRows: [] }), settlement, 100),
    /SHARE_SETTLEMENT_PARENT_MISMATCH/);
  assert.ok(!calls.some((call) => call[0] === 'insert'), '父账目缺失时不得落库');
}

// 递增影响 0 行 → 回滚。
{
  const calls = [];
  await assert.rejects(() => shares.insertSettlement(makeDb(calls, { bump: 0 }), settlement, 100),
    /SHARE_SETTLEMENT_PARENT_MISMATCH/);
}

// 撤销结算：按 version 乐观锁联读父账目，软删后同样递增父 revision（撤销后待收回退需即时可见）。
{
  const calls = [];
  await shares.undoSettlement(makeDb(calls), 'b1', 's1', 3, 200);
  const query = calls.find((call) => call[0] === 'querySql');
  assert.ok(query && query[1].includes('SELECT s.transaction_id,t.revision'), '须按乐观锁联读结算行与父账目');
  assert.equal(query[2].length, 3);
  assert.equal(query[2][0], 's1');
  assert.equal(query[2][1], 'b1');
  assert.equal(query[2][2], 3);
  const softDelete = calls.find((call) => call[0] === 'update' && call[1] === 'expense_share_settlements');
  assert.ok(softDelete, '须软删结算行');
  assert.equal(softDelete[2].version, 4, 'version 乐观锁递增');
  assert.equal(softDelete[2].deleted_at_ms, 200);
  const bump = findBump(calls);
  assert.ok(bump, '撤销后必须递增父账目 revision');
  assert.equal(bump[2].revision, 5);
  assertClause(bump, 'id', 't1');
  assertClause(bump, 'book_id', 'b1');
}

// 撤销时结算行已被并发改动（读不到或乐观锁失败）→ SHARE_SETTLEMENT_CHANGED，且不得触碰父账目。
{
  await assert.rejects(() => shares.undoSettlement(makeDb([], { rows: [] }), 'b1', 's1', 3, 200), /SHARE_SETTLEMENT_CHANGED/);
  const calls = [];
  await assert.rejects(() => shares.undoSettlement(makeDb(calls, { update: 0 }), 'b1', 's1', 3, 200), /SHARE_SETTLEMENT_CHANGED/);
  assert.ok(!findBump(calls), '软删失败时不得递增父账目');
}

// 接线断言：详情页分摊面板仍以 id+':'+revision 作为重建键，revision 递增才会触发重建。
{
  const detail = readFileSync(new URL('components/EntryDetailPage.ets', ets), 'utf8');
  const panel = detail.substring(detail.indexOf('private sharePanel()'), detail.indexOf('private attachmentPreview()'));
  assert.ok(panel.includes('ExpenseSharePanel({ entry: item'), '分摊面板经 ForEach 注入 entry');
  assert.ok(panel.includes("item.id + ':' + item.revision"), 'ForEach 键须含 revision');
  const share = readFileSync(new URL('components/ExpenseSharePanel.ets', ets), 'utf8');
  assert.ok(share.includes('await workspace.saveShareSettlement(command);'), '保存路径存在');
  assert.ok(/await workspace\.saveShareSettlement\(command\);[\s\S]*?await this\.refresh\(\);/.test(share), '保存成功后须回调刷新');
}

console.log('verify-settlement-revision-refresh: PASS');
