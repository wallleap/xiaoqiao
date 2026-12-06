/**
 * Tag group field: production ValidatedTag plus LedgerWorkspace tags/createTag/updateTag against the V28
 * baseline schema in node:sqlite. Host only; RDB bridging and UI stay in ohosTest.
 *
 *   node tools/verify-tag-groups.mjs
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { DatabaseSync } from 'node:sqlite';
import vm from 'node:vm';
import { TYPESCRIPT_PATH } from './host-env.mjs';

const ts = createRequire(import.meta.url)(TYPESCRIPT_PATH);
const ETS_BASE = new URL('../entry/src/main/ets', import.meta.url).pathname;
function loadModule(file) {
  const module = { exports: {} };
  vm.runInThisContext(`(function(module,exports){${ts.transpileModule(readFileSync(file, 'utf8'),
    { compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS } }).outputText}\n})`)(module, module.exports);
  return module.exports;
}
const { ValidatedTag } = loadModule(ETS_BASE + '/domain/model/TagProfile.ets');

class Predicates {
  constructor(table) { this.table = table; this.where = []; this.args = []; }
  equalTo(key, value) { this.where.push(key + '=?'); this.args.push(value); return this; }
  isNull(key) { this.where.push(key + ' IS NULL'); return this; }
}

function workspaceClass() {
  const source = readFileSync(ETS_BASE + '/data/rdb/LedgerWorkspace.ets', 'utf8');
  const tree = ts.createSourceFile('workspace.ts', source, ts.ScriptTarget.Latest, true);
  const cls = tree.statements.find(ts.isClassDeclaration);
  const methods = ['tags', 'createTag', 'updateTag']
    .map(name => cls.members.find(m => ts.isMethodDeclaration(m) && m.name.getText(tree) === name).getText(tree)).join('\n');
  const context = { exports: {}, ValidatedTag, relationalStore: { RdbPredicates: Predicates } };
  vm.runInNewContext(ts.transpileModule('class Workspace {' + methods + '}\nexports.Workspace = Workspace;',
    { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText, context);
  return context.exports.Workspace;
}

function openWorkspace() {
  const sqlite = new DatabaseSync(':memory:');
  sqlite.exec(readFileSync(new URL('../docs/database/schema.sql', import.meta.url), 'utf8'));
  sqlite.exec("INSERT INTO currencies(id,code,name,symbol,minor_unit,valid_from,source_version) VALUES('CNY','CNY','CNY','¥',2,'2000-01-01','fixture')");
  sqlite.exec("INSERT INTO books(id,name,base_currency_id,timezone,created_at_ms,updated_at_ms) VALUES('b1','Book','CNY','Asia/Shanghai',1,1)");
  const rows = list => { let at = -1; return { goToFirstRow() { at = 0; return list.length > 0; }, goToNextRow() { return ++at < list.length; },
    getString(i) { return String(Object.values(list[at])[i]); }, getLong(i) { return Number(Object.values(list[at])[i]); }, close() {} }; };
  const db = {
    async querySql(sql, args = []) { return rows(sqlite.prepare(sql).all(...args)); },
    async insert(table, values) {
      const keys = Object.keys(values);
      sqlite.prepare(`INSERT INTO ${table}(${keys}) VALUES(${keys.map(() => '?')})`).run(...Object.values(values));
    },
    async update(values, p) {
      const keys = Object.keys(values);
      return Number(sqlite.prepare(`UPDATE ${p.table} SET ${keys.map(k => k + '=?')} WHERE ${p.where.join(' AND ')}`)
        .run(...Object.values(values), ...p.args).changes);
    },
  };
  const Workspace = workspaceClass();
  const workspace = new Workspace();
  Object.assign(workspace, {
    session: { read: fn => fn(db), write: fn => fn(db) },
    activeBookId: 'b1',
    activeBookFromMeta: async () => 'b1',
  });
  return workspace;
}

test('ValidatedTag trims group names, keeps omission distinct and rejects long groups', () => {
  assert.equal(new ValidatedTag({ id: 't', name: '机票', colorKey: 'brand', groupName: ' 旅行 ' }).command.groupName, '旅行');
  assert.equal(new ValidatedTag({ id: 't', name: '机票', colorKey: 'brand' }).command.groupName, undefined);
  assert.equal(new ValidatedTag({ id: 't', name: '机票', colorKey: 'brand', groupName: '旅'.repeat(20) }).command.groupName, '旅'.repeat(20));
  assert.throws(() => new ValidatedTag({ id: 't', name: '机票', colorKey: 'brand', groupName: '旅'.repeat(21) }), /INVALID_TAG/);
});

test('workspace persists, reads, keeps and clears tag groups', async () => {
  const workspace = openWorkspace();
  await workspace.createTag({ id: 'plain', name: '日常', colorKey: 'neutral' });
  await workspace.createTag({ id: 'flight', name: '机票', colorKey: 'brand', groupName: ' 旅行 ' });
  const group = async id => (await workspace.tags()).find(tag => tag.id === id).groupName;
  assert.equal(await group('plain'), '');
  assert.equal(await group('flight'), '旅行');
  const revision = (await workspace.tags()).find(tag => tag.id === 'flight').revision;
  await workspace.updateTag({ id: 'flight', name: '航班', colorKey: 'brand' }, revision);
  assert.equal(await group('flight'), '旅行', 'omitted groupName must keep the stored group');
  await workspace.updateTag({ id: 'flight', name: '航班', colorKey: 'brand', groupName: '' }, revision + 1);
  assert.equal(await group('flight'), '');
});
