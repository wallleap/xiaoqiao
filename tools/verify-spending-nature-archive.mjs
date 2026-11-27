import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import { DatabaseSync } from 'node:sqlite';
import vm from 'node:vm';

const require = createRequire(import.meta.url);
const ts = require('/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor/node_modules/typescript/lib/typescript.js');
function method(file, className, methodName) {
  const source = fs.readFileSync(new URL('../entry/src/main/ets/' + file, import.meta.url), 'utf8');
  const tree = ts.createSourceFile(file + '.ts', source.replace('export struct', 'class'), ts.ScriptTarget.Latest, true);
  const declaration = tree.statements.find(node => ts.isClassDeclaration(node) && node.name.text === className);
  return declaration.members.find(member => ts.isMethodDeclaration(member) && member.name.getText(tree) === methodName).getText(tree);
}

const messages = JSON.parse(fs.readFileSync(new URL('../entry/src/main/resources/base/element/string.json', import.meta.url), 'utf8')).string;
const updateFailedMessage = messages.find(resource => resource.name === 'nature_13').value;
const logged = [];

class RdbPredicates {
  constructor(table) {
    this.table = table;
    this.filters = {};
    this.nonNull = [];
  }
  equalTo(field, value) {
    this.filters[field] = value;
    return this;
  }
  isNull(field) {
    return this.equalTo(field, null);
  }
  isNotNull(field) {
    this.nonNull.push(field);
    return this;
  }
}

const context = {
  exports: {},
  $r: key => key,
  I18nText: { get: key => messages.find(resource => 'app.string.' + resource.name === key).value },
  SeedNames: { nature: name => name },
  Diag: { error: (site, error) => { logged.push([site, error.message]); } },
  relationalStore: { RdbPredicates }
};
const archive = method('components/SpendingNaturePage.ets', 'SpendingNaturePage', 'archive');
const remove = method('components/SpendingNaturePage.ets', 'SpendingNaturePage', 'remove');
const moreMenu = method('components/SpendingNaturePage.ets', 'SpendingNaturePage', 'moreMenu');
const archiveSpendingNature = method('data/rdb/LedgerWorkspace.ets', 'LedgerWorkspace', 'archiveSpendingNature');
const deleteSpendingNature = method('data/rdb/LedgerWorkspace.ets', 'LedgerWorkspace', 'deleteSpendingNature');
const natureChoicesChanged = method('components/ExpenseEditor.ets', 'ExpenseEditor', 'natureChoicesChanged');
const code = ts.transpileModule(`
  exports.Page = class { ${archive} ${remove} ${moreMenu} };
  exports.Workspace = class { ${archiveSpendingNature} ${deleteSpendingNature} };
  exports.Editor = class { ${natureChoicesChanged} };
`, {
  compilerOptions: { target: ts.ScriptTarget.ES2020 }
}).outputText;
vm.runInNewContext(code, context);

const target = { id: 'target', revision: 1, archived: false };
const other = { id: 'other', revision: 2, archived: false };
const archived = { ...other, archived: true };

function fixture(values, { confirm = true, failure } = {}) {
  const feedback = [];
  const writes = [];
  const dialogs = [];
  const refreshed = [target, other];
  const page = Object.assign(new context.exports.Page(), {
    values,
    busy: false,
    onFeedback: message => { feedback.push(message); },
    getUIContext: () => ({
      getPromptAction: () => ({
        showDialog: async options => {
          dialogs.push(options);
          return { index: confirm ? 1 : 0 };
        }
      })
    }),
    workspace: {
      archiveSpendingNature: async (...args) => {
        writes.push(args);
        if (failure) { throw new Error(failure); }
      },
      spendingNatures: async () => refreshed
    }
  });
  return { page, feedback, writes, dialogs, refreshed };
}

const last = fixture([target, archived]);
const row = { id: target.id, book_id: 'book', revision: target.revision, archived_at_ms: null, deleted_at_ms: null };
const db = {
  querySql: async () => ({ goToFirstRow: () => false, close() {} }),
  update: async (changes, predicates) => {
    assert.equal(predicates.table, 'spending_natures');
    if (!Object.entries(predicates.filters).every(([field, value]) => row[field] === value)) { return 0; }
    Object.assign(row, changes);
    return 1;
  }
};
const workspace = Object.assign(new context.exports.Workspace(), { activeBookFromMeta: async () => 'book', session: { write: work => work(db) } });
last.page.workspace = Object.assign(workspace, {
  spendingNatures: async () => [archived, { id: row.id, revision: row.revision, archived: row.archived_at_ms !== null }]
});
await last.page.archive(target);
assert.deepEqual(last.feedback, []);
assert.equal(last.dialogs.length, 1);
assert.equal(last.page.values.filter(value => !value.archived).length, 0);
assert.equal(row.revision, 2);

const draft = Object.assign(new context.exports.Editor(), {
  applyCreatedOptions() {},
  selectedNatureId: target.id,
  spendingNatures: last.page.values.filter(value => !value.archived),
  includeBudget: true
});
draft.natureChoicesChanged();
assert.equal(draft.selectedNatureId, '');
assert.equal(draft.includeBudget, true);

await last.page.archive(last.page.values.find(value => value.id === target.id));
assert.equal(last.page.values.filter(value => !value.archived).length, 1);
assert.equal(row.archived_at_ms, null);
assert.equal(row.revision, 3);

const normal = fixture([target, other]);
await normal.page.archive(target);
assert.equal(normal.dialogs.length, 1);
assert.deepEqual(normal.writes, [['target', 1, true]]);
assert.equal(normal.page.values, normal.refreshed);
assert.deepEqual(normal.feedback, []);

const restore = fixture([target, archived]);
await restore.page.archive(archived);
assert.deepEqual(restore.writes, [['other', 2, false]]);
assert.deepEqual(restore.feedback, []);

const cancel = fixture([target, other], { confirm: false });
await cancel.page.archive(target);
assert.deepEqual(cancel.writes, []);
assert.deepEqual(cancel.feedback, []);

const failed = fixture([target, other], { failure: 'SPENDING_NATURE_CHANGED' });
await failed.page.archive(target);
assert.deepEqual(failed.feedback, [updateFailedMessage]);
assert.deepEqual(logged, [['SpendingNaturePage.archive', 'SPENDING_NATURE_CHANGED']]);
assert.equal(failed.page.busy, false);

console.log('PASS last-category archive and restore, draft refresh, normal archive, cancellation and update feedback (host methods with mocked RDB)');

const sqlite = new DatabaseSync(':memory:');
try {
  sqlite.exec(`
    CREATE TABLE spending_natures (id TEXT PRIMARY KEY, name_key TEXT, built_in INTEGER,
      archived_at_ms INTEGER, deleted_at_ms INTEGER, revision INTEGER, updated_at_ms INTEGER, book_id TEXT);
    CREATE UNIQUE INDEX spending_nature_name ON spending_natures(book_id,name_key) WHERE deleted_at_ms IS NULL;
    CREATE TABLE transactions (book_id TEXT, spending_nature_id TEXT, deleted_at_ms INTEGER);
    CREATE TABLE budget_nature_lines (book_id TEXT, spending_nature_id TEXT);
    CREATE TABLE prepaid_events (project_id TEXT, quote_json TEXT);
    INSERT INTO spending_natures VALUES
      ('target', 'reusable-name', 0, 1, NULL, 1, 1, 'book'),
      ('active', 'active', 0, NULL, NULL, 1, 1, 'book'),
      ('built-in', 'built-in', 1, 1, NULL, 1, 1, 'book'),
      ('transaction', 'transaction', 0, 1, NULL, 1, 1, 'book'),
      ('allocation', 'allocation', 0, 1, NULL, 1, 1, 'book'),
      ('prepaid', 'prepaid', 0, 1, NULL, 1, 1, 'book'),
      ('foreign', 'reusable-name', 0, 1, NULL, 1, 1, 'other-book');
    INSERT INTO transactions VALUES ('other-book', 'transaction', 1);
    INSERT INTO budget_nature_lines VALUES ('other-book', 'allocation');
    INSERT INTO prepaid_events VALUES ('other-project', '{"entry":{"spendingNatureId":"prepaid"}}'),
      ('legacy-project', '{broken json');
  `);

  const blockedRows = new Map([
    ['active', 'SPENDING_NATURE_DELETE_UNAVAILABLE'],
    ['built-in', 'SPENDING_NATURE_DELETE_UNAVAILABLE'],
    ['transaction', 'SPENDING_NATURE_HAS_TRANSACTIONS'],
    ['allocation', 'SPENDING_NATURE_HAS_BUDGET'],
    ['prepaid', 'SPENDING_NATURE_HAS_PREPAID']
  ]);
  let failAfterUpdate = false;
  const sqliteDb = {
    async querySql(sql, args) {
      const row = sqlite.prepare(sql).get(...args);
      const result = row === undefined ? [] : Object.values(row);
      return {
        goToFirstRow: () => row !== undefined,
        getLong: index => result[index],
        isColumnNull: index => result[index] === null,
        close() {}
      };
    },
    async update(changes, predicates) {
      assert.equal(predicates.table, 'spending_natures');
      assert.deepEqual(predicates.filters, { id: 'target', book_id: 'book', revision: 1, built_in: 0, deleted_at_ms: null });
      assert.deepEqual(predicates.nonNull, ['archived_at_ms']);
      const result = sqlite.prepare(`UPDATE spending_natures SET deleted_at_ms=?, updated_at_ms=?, revision=?
        WHERE id=? AND book_id=? AND revision=? AND built_in=? AND archived_at_ms IS NOT NULL AND deleted_at_ms IS NULL`)
        .run(changes.deleted_at_ms, changes.updated_at_ms, changes.revision,
          predicates.filters.id, predicates.filters.book_id, predicates.filters.revision, predicates.filters.built_in);
      if (failAfterUpdate) { throw new Error('WRITE_FAILED'); }
      return result.changes;
    }
  };
  const deletionWorkspace = Object.assign(new context.exports.Workspace(), {
    activeBookFromMeta: async () => 'book',
    session: {
      async write(work) {
        sqlite.exec('BEGIN IMMEDIATE');
        try {
          await work(sqliteDb);
          sqlite.exec('COMMIT');
        } catch (error) {
          sqlite.exec('ROLLBACK');
          throw error;
        }
      }
    }
  });
  const deletionTarget = { ...target, archived: true, builtIn: false, name: '旅行 $&' };
  const activeTarget = { ...deletionTarget, id: 'active', archived: false };
  const builtIn = { ...deletionTarget, id: 'built-in', builtIn: true };
  const deletedAt = id => sqlite.prepare('SELECT deleted_at_ms FROM spending_natures WHERE id=?').get(id).deleted_at_ms;

  for (const [id, error] of blockedRows) {
    await assert.rejects(deletionWorkspace.deleteSpendingNature(id, 1), { message: error });
    assert.equal(deletedAt(id), null);
  }
  await assert.rejects(deletionWorkspace.deleteSpendingNature('target', 2), { message: 'SPENDING_NATURE_CHANGED' });
  await assert.rejects(deletionWorkspace.deleteSpendingNature('foreign', 1), { message: 'SPENDING_NATURE_CHANGED' });
  assert.equal(deletedAt('foreign'), null);
  failAfterUpdate = true;
  await assert.rejects(deletionWorkspace.deleteSpendingNature('target', 1), { message: 'WRITE_FAILED' });
  assert.equal(deletedAt('target'), null);
  failAfterUpdate = false;

  const cancelled = fixture([deletionTarget, activeTarget, builtIn], { confirm: false });
  cancelled.page.workspace = deletionWorkspace;
  assert.equal(cancelled.page.moreMenu(deletionTarget).length, 3);
  assert.equal(cancelled.page.moreMenu(activeTarget).length, 2);
  assert.equal(cancelled.page.moreMenu(builtIn).length, 2);
  await cancelled.page.remove(activeTarget);
  await cancelled.page.remove(builtIn);
  assert.equal(cancelled.dialogs.length, 0);
  await cancelled.page.remove(deletionTarget);
  assert.equal(cancelled.dialogs[0].title, '删除「旅行 $&」？');
  assert.equal(cancelled.dialogs[0].buttons[1].color, 'app.color.xq_warning');
  assert.equal(deletedAt('target'), null);
  assert.equal(cancelled.page.busy, false);

  for (const [id, key] of [
    ['transaction', 'nature_delete_has_transactions'],
    ['allocation', 'nature_delete_has_budget'],
    ['prepaid', 'nature_delete_has_prepaid']
  ]) {
    const blocked = { ...deletionTarget, id };
    const attempt = fixture([blocked]);
    attempt.page.workspace = deletionWorkspace;
    await attempt.page.remove(blocked);
    assert.deepEqual(attempt.feedback, [messages.find(resource => resource.name === key).value]);
    assert.equal(attempt.page.values[0], blocked);
    assert.equal(attempt.page.busy, false);
  }

  const confirmed = fixture([deletionTarget, activeTarget, builtIn]);
  confirmed.page.workspace = deletionWorkspace;
  await confirmed.page.remove(deletionTarget);
  assert.deepEqual(Array.from(confirmed.page.values), [activeTarget, builtIn]);
  assert.deepEqual(confirmed.feedback, []);
  assert(deletedAt('target') > 0);
  await assert.rejects(deletionWorkspace.deleteSpendingNature('target', 1), { message: 'SPENDING_NATURE_CHANGED' });
  sqlite.exec("INSERT INTO spending_natures VALUES ('new-id', 'reusable-name', 0, NULL, NULL, 1, 1, 'book')");
  console.log('PASS archived-custom deletion, cross-book references, prepaid context, cancellation, rollback and name reuse (isolated host SQLite)');
} finally {
  sqlite.close();
}
