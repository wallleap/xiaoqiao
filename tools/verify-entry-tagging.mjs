/**
 * Host checks for direct and batch transaction tagging: selection exceptions, atomic writes,
 * revision guards, cap behavior, soft-deleted tag removal and short-lived undo snapshots.
 *
 *   node tools/verify-entry-tagging.mjs
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import { TYPESCRIPT_PATH } from './host-env.mjs';
import { createRequire } from 'node:module';
import { createLoader, ETS_BASE } from './host-loader.mjs';

const require = createRequire(import.meta.url);
require(TYPESCRIPT_PATH);

class Predicates {
  constructor(table) { this.table = table; this.where = []; this.args = []; }
  equalTo(key, value) { this.where.push(key + '=?'); this.args.push(value); return this; }
  isNull(key) { this.where.push(key + ' IS NULL'); return this; }
}

const relationalStore = { RdbPredicates: Predicates };
const loadEts = createLoader({ '@kit.ArkData': { relationalStore } });
const { RdbTransactionTags } = loadEts(ETS_BASE + '/data/rdb/RdbTransactionTags.ets');
const { RdbLedgerSearch } = loadEts(ETS_BASE + '/data/rdb/RdbLedgerSearch.ets');
const { RdbAccountStatement } = loadEts(ETS_BASE + '/data/rdb/RdbAccountStatement.ets');
const { TagBatchSelection } = loadEts(ETS_BASE + '/presentation/ledger/TagBatchSelection.ets');

function rows(list) {
  let at = -1;
  return {
    goToFirstRow() { at = 0; return list.length > 0; },
    goToNextRow() { return ++at < list.length; },
    getString(i) { return String(Object.values(list[at])[i]); },
    getLong(i) { return Number(Object.values(list[at])[i]); },
    isColumnNull(i) { return Object.values(list[at])[i] === null; },
    close() {}
  };
}

function openDb(t) {
  const sqlite = new DatabaseSync(':memory:');
  t.after(() => sqlite.close());
  sqlite.exec(readFileSync(new URL('../docs/database/schema.sql', import.meta.url), 'utf8'));
  sqlite.exec("INSERT INTO currencies(id,code,name,symbol,minor_unit,valid_from,source_version) VALUES('CNY','CNY','CNY','¥',2,'2000-01-01','fixture')");
  sqlite.exec("INSERT INTO books(id,name,base_currency_id,timezone,created_at_ms,updated_at_ms) VALUES('b1','Book','CNY','Asia/Shanghai',1,1),('b2','Other','CNY','Asia/Shanghai',1,1)");
  sqlite.exec("INSERT INTO categories(id,book_id,kind,name,name_key,icon_key,created_at_ms,updated_at_ms) VALUES('c1','b1','expense','Food','Food','other',1,1)");
  sqlite.exec("INSERT INTO accounts(id,name,kind,currency_id,created_at_ms,updated_at_ms) VALUES('a1','Cash','asset','CNY',1,1)");
  sqlite.exec("INSERT INTO tags(id,book_id,name,name_key,color_token,sort_order,created_at_ms,updated_at_ms,revision,deleted_at_ms,group_name) VALUES" +
    "('t1','b1','One','One','brand',0,1,1,1,NULL,''),('t2','b1','Two','Two','neutral',1,1,1,1,NULL,'')," +
    "('t3','b1','Three','Three','neutral',2,1,1,1,NULL,''),('tdel','b1','Old','Old','neutral',3,1,1,1,2,'G')," +
    "('t2book','b2','Other','Other','neutral',0,1,1,1,NULL,'')");
  const tx = (id, withMovement = false) => {
    sqlite.exec('BEGIN');
    sqlite.prepare("INSERT INTO transactions(id,book_id,kind,category_id,currency_id,gross_minor,paid_minor,book_currency_id,book_minor," +
      "note,occurred_at_ms,occurred_local_date,occurred_timezone,occurred_offset_minutes,posting_state,created_at_ms,updated_at_ms,revision) " +
      "VALUES(?,'b1','expense','c1','CNY',100,100,'CNY',100,'',1,'2026-01-01','Asia/Shanghai',480,'draft',1,1,1)").run(id);
    if (withMovement) {
      sqlite.prepare("INSERT INTO account_movements(id,account_id,currency_id,transaction_id,leg,delta_minor,occurred_at_ms) " +
        "VALUES(?,'a1','CNY',?,'expense',-100,1)").run('m-' + id, id);
    }
    sqlite.prepare('UPDATE transactions SET posting_state=? WHERE id=?').run('posted', id);
    sqlite.exec('COMMIT');
  };
  tx('tx1'); tx('tx2'); tx('tx3'); tx('tx4', true);
  const db = {
    async querySql(sql, args = []) { return rows(sqlite.prepare(sql).all(...args)); },
    async executeSql(sql, args = []) { sqlite.prepare(sql).run(...args); },
    async insert(table, values) {
      const keys = Object.keys(values);
      return Number(sqlite.prepare(`INSERT INTO ${table}(${keys}) VALUES(${keys.map(() => '?')})`).run(...Object.values(values)).lastInsertRowid);
    },
    async update(values, p) {
      const keys = Object.keys(values);
      return Number(sqlite.prepare(`UPDATE ${p.table} SET ${keys.map(k => k + '=?')} WHERE ${p.where.join(' AND ')}`)
        .run(...Object.values(values), ...p.args).changes);
    }
  };
  const write = async fn => {
    sqlite.exec('BEGIN');
    try { const value = await fn(db); sqlite.exec('COMMIT'); return value; }
    catch (error) { sqlite.exec('ROLLBACK'); throw error; }
  };
  return { sqlite, db, write };
}

const links = sqlite => sqlite.prepare('SELECT tag_id FROM transaction_tags WHERE transaction_id=? ORDER BY tag_id').all('tx1').map(row => row.tag_id);
const revision = (sqlite, id) => sqlite.prepare('SELECT revision FROM transactions WHERE id=?').get(id).revision;
const linkCount = (sqlite, id) => sqlite.prepare('SELECT COUNT(*) AS count FROM transaction_tags WHERE transaction_id=?').get(id).count;

test('selection model supports dynamic filter exceptions and manual supplements', () => {
  const selection = new TagBatchSelection();
  selection.reset('manual');
  assert.deepEqual(selection.resolve(['a', 'b']), ['manual']);
  selection.toggleAll();
  assert.deepEqual(selection.resolve(['a', 'b']), ['a', 'b', 'manual']);
  selection.toggle('a', true);
  assert.equal(selection.isSelected('a', true), false);
  assert.deepEqual(selection.resolve(['a', 'b']), ['b', 'manual']);
  selection.toggle('a', true);
  assert.equal(selection.isSelected('a', true), true);
  selection.toggle('manual', true);
  assert.deepEqual(selection.resolve(['a', 'b']), ['a', 'b']);
  selection.toggleAll();
  assert.deepEqual(selection.resolve(['a', 'b']), []);

  selection.reset('manual');
  selection.toggleAll();
  selection.toggleAll();
  assert.deepEqual(selection.resolve(['a', 'b']), []);

  selection.reset();
  selection.selectAll();
  selection.toggle('a', true);
  assert.equal(selection.isSelected('a', true), false);
  selection.selectAll();
  assert.equal(selection.isSelected('a', true), true);
});

test('single replacement writes only diffs, keeps revision stable when unchanged and enforces conflicts', async t => {
  const { sqlite, db, write } = openDb(t);
  sqlite.prepare('INSERT INTO transaction_tags(transaction_id,tag_id,book_id) VALUES(?,?,?)').run('tx1', 't1', 'b1');
  assert.equal(await write(db => RdbTransactionTags.replace(db, 'b1', 'tx1', ['t1', 't2'], 1)), true);
  assert.deepEqual(links(sqlite), ['t1', 't2']);
  assert.equal(revision(sqlite, 'tx1'), 2);
  assert.equal(await write(db => RdbTransactionTags.replace(db, 'b1', 'tx1', ['t2', 't1'], 2)), false);
  assert.equal(revision(sqlite, 'tx1'), 2);
  await assert.rejects(write(db => RdbTransactionTags.replace(db, 'b1', 'tx1', ['t1'], 1)), /TRANSACTION_CHANGED/);
  assert.deepEqual(links(sqlite), ['t1', 't2']);
});

test('single replacement preserves linked soft-deleted tags but rejects adding unlinked ones and over-cap sets', async t => {
  const { sqlite, db, write } = openDb(t);
  sqlite.prepare('INSERT INTO transaction_tags(transaction_id,tag_id,book_id) VALUES(?,?,?)').run('tx1', 'tdel', 'b1');
  assert.equal(await write(db => RdbTransactionTags.replace(db, 'b1', 'tx1', ['tdel', 't1'], 1)), true);
  assert.deepEqual(links(sqlite), ['t1', 'tdel']);
  await assert.rejects(write(db => RdbTransactionTags.replace(db, 'b1', 'tx2', ['tdel'], 1)), /TAG_UNAVAILABLE/);
  assert.equal(linkCount(sqlite, 'tx2'), 0);
  const many = Array.from({ length: 21 }, (_v, index) => 't' + index);
  await assert.rejects(write(db => RdbTransactionTags.replace(db, 'b1', 'tx1', many, 2)), /TAG_LIMIT_EXCEEDED/);
});

test('batch add is idempotent, increments one revision per changed transaction and removes atomically', async t => {
  const { sqlite, db, write } = openDb(t);
  sqlite.prepare('INSERT INTO transaction_tags(transaction_id,tag_id,book_id) VALUES(?,?,?)').run('tx1', 't1', 'b1');
  const result = await write(db => RdbTransactionTags.applyBatch(db, 'b1', ['tx1', 'tx2'], ['t1', 't2'], 'add'));
  assert.equal(result.changedCount, 2);
  assert.equal(result.addedCount, 3);
  assert.equal(result.alreadyCount, 1);
  assert.equal(revision(sqlite, 'tx1'), 2);
  assert.equal(revision(sqlite, 'tx2'), 2);
  const noop = await write(db => RdbTransactionTags.applyBatch(db, 'b1', ['tx1', 'tx2'], ['t1', 't2'], 'add'));
  assert.equal(noop.changedCount, 0);
  assert.equal(noop.undo, undefined);
  assert.equal(revision(sqlite, 'tx1'), 2);
  const removed = await write(db => RdbTransactionTags.applyBatch(db, 'b1', ['tx1', 'tx2'], ['t2'], 'remove'));
  assert.equal(removed.removedCount, 2);
  assert.equal(revision(sqlite, 'tx1'), 3);
  const undo = await write(db => RdbTransactionTags.undoBatch(db, 'b1', removed.undo));
  assert.equal(undo.changedCount, 2);
  assert.deepEqual(links(sqlite), ['t1', 't2']);
  assert.equal(revision(sqlite, 'tx1'), 4);
});

test('batch validates targets and tags before any write', async t => {
  const { sqlite, db, write } = openDb(t);
  await assert.rejects(write(db => RdbTransactionTags.applyBatch(db, 'b1', ['tx1', 'missing'], ['t1'], 'add')), /TAG_TARGETS_CHANGED/);
  await assert.rejects(write(db => RdbTransactionTags.applyBatch(db, 'b1', ['tx1'], ['t2book'], 'add')), /TAG_UNAVAILABLE/);
  await assert.rejects(write(db => RdbTransactionTags.applyBatch(db, 'b1', ['tx1'], ['tdel'], 'add')), /TAG_UNAVAILABLE/);
  assert.equal(linkCount(sqlite, 'tx1'), 0);
  assert.equal(revision(sqlite, 'tx1'), 1);
});

test('cap overflow skips only impossible additions while other relations are written', async t => {
  const { sqlite, db, write } = openDb(t);
  for (let index = 0; index < 20; index++) {
    const id = 'cap' + index;
    sqlite.prepare("INSERT INTO tags(id,book_id,name,name_key,color_token,sort_order,created_at_ms,updated_at_ms) VALUES(?,'b1',?,?,'neutral',?,1,1)")
      .run(id, id, id, 10 + index);
    sqlite.prepare('INSERT INTO transaction_tags(transaction_id,tag_id,book_id) VALUES(?,?,?)').run('tx1', id, 'b1');
  }
  const result = await write(db => RdbTransactionTags.applyBatch(db, 'b1', ['tx1', 'tx2'], ['t1', 't2'], 'add'));
  assert.equal(result.addedCount, 2);
  assert.equal(result.capSkippedCount, 2);
  assert.equal(linkCount(sqlite, 'tx1'), 20);
  assert.equal(linkCount(sqlite, 'tx2'), 2);
});

test('soft-deleted tags can be removed in batch and undo restores them; edited transactions are skipped', async t => {
  const { sqlite, db, write } = openDb(t);
  sqlite.prepare('INSERT INTO transaction_tags(transaction_id,tag_id,book_id) VALUES(?,?,?)').run('tx1', 'tdel', 'b1');
  sqlite.prepare('INSERT INTO transaction_tags(transaction_id,tag_id,book_id) VALUES(?,?,?)').run('tx2', 'tdel', 'b1');
  const choices = await RdbTransactionTags.tagChoicesForTransactions(db, 'b1', ['tx1', 'tx2']);
  assert.equal(choices.find(row => row.id === 'tdel').deleted, true);
  const removed = await write(db => RdbTransactionTags.applyBatch(db, 'b1', ['tx1', 'tx2'], ['tdel'], 'remove'));
  assert.equal(removed.removedCount, 2);
  sqlite.prepare('UPDATE transactions SET revision=revision+1 WHERE id=?').run('tx1');
  const undo = await write(db => RdbTransactionTags.undoBatch(db, 'b1', removed.undo));
  assert.equal(undo.changedCount, 1);
  assert.equal(undo.skippedCount, 1);
  assert.equal(linkCount(sqlite, 'tx1'), 0);
  assert.equal(linkCount(sqlite, 'tx2'), 1);
});

test('page wiring exposes long-press tag actions, floating batch bar and shared sheet', () => {
  const read = path => readFileSync(new URL('../' + path, import.meta.url), 'utf8');
  const swipe = read('entry/src/main/ets/components/LedgerSwipeActions.ets');
  assert.match(swipe, /ledger-menu-tags-/);
  assert.match(swipe, /ledger-menu-batch-/);
  assert.match(swipe, /hitTestBehavior\(HitTestMode\.BLOCK_DESCENDANTS\)/);
  assert.ok(swipe.indexOf('entrytag_menu_tags') < swipe.indexOf('catmgmt_33'));
  for (const path of ['entry/src/main/ets/pages/Index.ets', 'entry/src/main/ets/components/BillDetailsPage.ets',
    'entry/src/main/ets/components/LedgerSearchPage.ets', 'entry/src/main/ets/components/AccountDetailPage.ets']) {
    const source = read(path);
    assert.match(source, /TransactionTagSheet\(/, path);
    assert.match(source, /TagBatchBar\(/, path);
    assert.match(source, /resolveTargets/, path);
    assert.match(source, /tagBatchAllSelected/, path);
    assert.match(source, /filterIds\.every/, path);
    assert.match(source, /onRegisterTagBack/);
  }
  assert.match(read('entry/src/main/ets/pages/Index.ets'), /notifyTagBatch/);
  assert.match(read('entry/src/main/ets/pages/Index.ets'), /undoTransactionTagBatch/);
});

test('search, flow and account taggable ID queries follow their filters without pagination', async t => {
  const { sqlite, db } = openDb(t);
  sqlite.prepare('INSERT INTO transaction_tags(transaction_id,tag_id,book_id) VALUES(?,?,?)').run('tx1', 't1', 'b1');
  assert.deepEqual(await RdbLedgerSearch.searchTransactionIds(db, 'b1', 'one'), ['tx1']);
  assert.deepEqual(await RdbLedgerSearch.searchTransactionIds(db, 'b1', ''), []);
  const flowAll = await RdbLedgerSearch.flowTransactionIds(db, 'b1', { startDate: '', endDateExclusive: '', kind: 0 });
  assert.deepEqual(flowAll.sort(), ['tx1', 'tx2', 'tx3', 'tx4']);
  const flowJanuary = await RdbLedgerSearch.flowTransactionIds(db, 'b1',
    { startDate: '2026-01-01', endDateExclusive: '2026-02-01', kind: 1 });
  assert.deepEqual(flowJanuary.sort(), ['tx1', 'tx2', 'tx3', 'tx4']);
  const accountIds = await RdbAccountStatement.transactionIds(db, { accountId: 'a1', startDate: '', endDateExclusive: '',
    reconcileStatus: 'all', dateKind: 'transaction' }, 'b1');
  assert.deepEqual(accountIds, ['tx4']);
  assert.deepEqual(await RdbAccountStatement.transactionIds(db, { accountId: 'a1', startDate: '', endDateExclusive: '',
    reconcileStatus: 'all', dateKind: 'transaction' }, 'b2'), []);
  const statement = await RdbAccountStatement.page(db, { accountId: 'a1', startDate: '', endDateExclusive: '',
    reconcileStatus: 'all', dateKind: 'transaction' });
  assert.equal(statement.items.find(row => row.transactionId === 'tx4')?.transactionBookId, 'b1');
  await RdbAccountStatement.page(db, { accountId: 'a1', startDate: '', endDateExclusive: '',
    reconcileStatus: 'all', dateKind: 'transaction' }, { occurredAtMs: 999999, id: 'cursor' });
  const noAccount = await RdbAccountStatement.transactionIds(db, { accountId: 'missing', startDate: '', endDateExclusive: '',
    reconcileStatus: 'all', dateKind: 'transaction' }, 'b1');
  assert.deepEqual(noAccount, []);
});
