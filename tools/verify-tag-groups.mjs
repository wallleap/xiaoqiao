/**
 * Tag group field: production ValidatedTag plus LedgerWorkspace tags/createTag/updateTag against the frozen first-release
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
import { createLoader, ETS_BASE } from './host-loader.mjs';

const ts = createRequire(import.meta.url)(TYPESCRIPT_PATH);
const loadEts = createLoader();
const { ValidatedTag } = loadEts(ETS_BASE + '/domain/model/TagProfile.ets');
const { groupTags } = loadEts(ETS_BASE + '/presentation/ledger/TagGroups.ets');
const { TAG_PRESETS } = loadEts(ETS_BASE + '/presentation/ledger/TagPresets.ets');

class Predicates {
  constructor(table) { this.table = table; this.where = []; this.args = []; }
  equalTo(key, value) { this.where.push(key + '=?'); this.args.push(value); return this; }
  isNull(key) { this.where.push(key + ' IS NULL'); return this; }
}

function workspaceClass() {
  const source = readFileSync(ETS_BASE + '/data/rdb/LedgerWorkspace.ets', 'utf8');
  const tree = ts.createSourceFile('workspace.ts', source, ts.ScriptTarget.Latest, true);
  const cls = tree.statements.find(ts.isClassDeclaration);
  const methods = ['tags', 'createTag', 'updateTag', 'deleteTag', 'addRecommendedTags']
    .map(name => cls.members.find(m => ts.isMethodDeclaration(m) && m.name.getText(tree) === name).getText(tree)).join('\n');
  const context = { exports: {}, ValidatedTag, relationalStore: { RdbPredicates: Predicates } };
  vm.runInNewContext(ts.transpileModule('class Workspace {' + methods + '}\nexports.Workspace = Workspace;',
    { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText, context);
  return context.exports.Workspace;
}

function openWorkspace(t) {
  const sqlite = new DatabaseSync(':memory:');
  t.after(() => sqlite.close());
  sqlite.exec(readFileSync(new URL('../docs/database/schema.sql', import.meta.url), 'utf8'));
  sqlite.exec("INSERT INTO currencies(id,code,name,symbol,minor_unit,valid_from,source_version) VALUES('CNY','CNY','CNY','¥',2,'2000-01-01','fixture')");
  sqlite.exec("INSERT INTO books(id,name,base_currency_id,timezone,created_at_ms,updated_at_ms) VALUES('b1','Book','CNY','Asia/Shanghai',1,1),('b2','Other','CNY','Asia/Shanghai',1,1)");
  let activeBook = 'b1';
  const rows = list => { let at = -1; return { goToFirstRow() { at = 0; return list.length > 0; }, goToNextRow() { return ++at < list.length; },
    getString(i) { return String(Object.values(list[at])[i]); }, getLong(i) { return Number(Object.values(list[at])[i]); }, close() {} }; };
  const db = {
    async querySql(sql, args = []) { return rows(sqlite.prepare(sql).all(...args)); },
    async insert(table, values) {
      const keys = Object.keys(values);
      if (values.id === 'simulate-negative-insert') return -1;
      const result = sqlite.prepare(`INSERT INTO ${table}(${keys}) VALUES(${keys.map(() => '?')})`).run(...Object.values(values));
      return Number(result.lastInsertRowid);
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
    session: { read: fn => fn(db), write: async fn => {
      sqlite.exec('BEGIN');
      try {
        const value = await fn(db);
        sqlite.exec('COMMIT');
        return value;
      } catch (error) {
        sqlite.exec('ROLLBACK');
        throw error;
      }
    } },
    activeBookId: 'b1',
    activeBookFromMeta: async () => activeBook,
    switchBook: id => { activeBook = id; },
  });
  return workspace;
}

test('ValidatedTag trims group names, keeps omission distinct and rejects long groups', () => {
  assert.equal(new ValidatedTag({ id: 't', name: '机票', colorKey: 'brand', groupName: ' 旅行 ' }).command.groupName, '旅行');
  assert.equal(new ValidatedTag({ id: 't', name: '机票', colorKey: 'brand' }).command.groupName, undefined);
  assert.equal(new ValidatedTag({ id: 't', name: '机票', colorKey: 'brand', groupName: '旅'.repeat(20) }).command.groupName, '旅'.repeat(20));
  assert.throws(() => new ValidatedTag({ id: 't', name: '机票', colorKey: 'brand', groupName: '旅'.repeat(21) }), /INVALID_TAG/);
});

test('workspace persists, reads, moves and clears tag groups, rejecting stale revisions', async t => {
  const workspace = openWorkspace(t);
  await workspace.createTag({ id: 'plain', name: '日常', colorKey: 'neutral' });
  await workspace.createTag({ id: 'flight', name: '机票', colorKey: 'brand', groupName: ' 旅行 ' });
  const group = async id => (await workspace.tags()).find(tag => tag.id === id).groupName;
  assert.equal(await group('plain'), '');
  assert.equal(await group('flight'), '旅行');
  const revision = (await workspace.tags()).find(tag => tag.id === 'flight').revision;
  await workspace.updateTag({ id: 'flight', name: '航班', colorKey: 'brand' }, revision);
  assert.equal(await group('flight'), '旅行', 'omitted groupName must keep the stored group');
  await workspace.updateTag({ id: 'flight', name: '航班', colorKey: 'brand', groupName: '差旅' }, revision + 1);
  await assert.rejects(workspace.updateTag({ id: 'flight', name: '航班', colorKey: 'brand', groupName: '' }, revision + 1), /TAG_CHANGED/);
  assert.equal(await group('flight'), '差旅');
  await workspace.updateTag({ id: 'flight', name: '航班', colorKey: 'brand', groupName: '' }, revision + 2);
  assert.equal(await group('flight'), '');
});

const command = (id, name, groupName = '场景') => ({ id, name, groupName, colorKey: 'brand' });

test('explicit recommendations append in order, skip duplicate names without updating them, and allow recreating deleted tags', async t => {
  const workspace = openWorkspace(t);
  assert.equal((await workspace.tags()).length, 0);
  await workspace.createTag({ ...command('original', '旅行', '自定义'), colorKey: 'neutral' });
  const result = await workspace.addRecommendedTags('b1', [command('travel', ' 旅行 '), command('delivery', '外卖'),
    command('gathering', '聚会'), command('dup-in-batch', '外卖')]);
  assert.equal(result.added, 2);
  assert.equal(result.skipped, 2);
  const values = await workspace.tags();
  assert.equal(values.map(tag => tag.id).join(','), 'original,delivery,gathering');
  assert.equal(values.map(tag => tag.sortOrder).join(','), '0,1,2');
  assert.equal(values[0].groupName, '自定义');
  assert.equal(values[0].colorKey, 'neutral');
  assert.equal(values[0].revision, 1);
  assert.equal(values[1].groupName, '场景');
  const repeat = await workspace.addRecommendedTags('b1', [command('delivery-2', '外卖')]);
  assert.equal(repeat.added, 0);
  assert.equal(repeat.skipped, 1);
  await workspace.deleteTag('delivery', values[1].revision);
  const recreated = await workspace.addRecommendedTags('b1', [command('delivery-2', '外卖')]);
  assert.equal(recreated.added, 1);
  assert.equal((await workspace.tags()).at(-1).id, 'delivery-2');
});

test('batch is scoped to the expected book and rolls back all inserts on failure', async t => {
  const workspace = openWorkspace(t);
  await workspace.createTag(command('book-one', '外卖'));
  workspace.switchBook('b2');
  await assert.rejects(workspace.addRecommendedTags('b1', [command('incorrect-book', '聚会')]), /TAG_BOOK_CHANGED/);
  assert.equal((await workspace.tags()).length, 0);
  await assert.rejects(workspace.addRecommendedTags('b2', [command('first', '聚会'), command('simulate-negative-insert', '外卖')]), /TAG_INSERT_FAILED/);
  assert.equal((await workspace.tags()).length, 0);
  await assert.rejects(workspace.addRecommendedTags('b2', [command('first', '聚会'), command('book-one', '外卖')]), /UNIQUE constraint failed/);
  assert.equal((await workspace.tags()).length, 0);
  await workspace.addRecommendedTags('b2', [command('book-two', '外卖')]);
  assert.equal((await workspace.tags())[0].id, 'book-two');
  workspace.switchBook('b1');
  assert.equal((await workspace.tags())[0].id, 'book-one');
});

test('grouping is stable across filters, supports searching names and groups, and places ungrouped last', () => {
  const tags = [command('none', 'Coffee', ''), command('trip', 'Travel', 'Occasion'), command('gift', 'Food gift', 'Purpose'),
    command('delivery', 'Food delivery', 'Occasion')];
  const summary = search => groupTags(tags, search).map(group => [group.name, group.tags.map(tag => tag.id)]);
  assert.deepEqual(summary(''), [['Occasion', ['trip', 'delivery']], ['Purpose', ['gift']], ['', ['none']]]);
  assert.deepEqual(summary('  FOoD '), [['Occasion', ['delivery']], ['Purpose', ['gift']]]);
  assert.deepEqual(summary('occAsion'), [['Occasion', ['trip', 'delivery']]]);
  assert.deepEqual(summary('coffee'), [['', ['none']]]);
  assert.deepEqual(summary('missing'), []);
});

test('group field and group choices both apply field rounding after the border', () => {
  const source = readFileSync(`${ETS_BASE}/components/TagManagementPage.ets`, 'utf8');
  const roundedBorder = /\.border\(\{ width: 1, color: \$r\('app\.color\.xq_exchange_form_border'\) \}\)\.borderRadius\(12\)/.source;
  assert.match(source, new RegExp(`${roundedBorder}[^\\n]*\\n[^\\n]*\\.id\\('tag-group-field'\\)`));
  assert.match(source, new RegExp(`${roundedBorder}\\.accessibilityText\\(label\\)[\\s\\S]*?\\.id\\(id\\)\\.onClick\\(\\(\\) => \\{ this\\.chooseGroup\\(name\\)`));
});

test('entry tag picker wraps content-sized capsules instead of using full-width rows', () => {
  const source = readFileSync(`${ETS_BASE}/components/ExpenseEditor.ets`, 'utf8');
  const chip = source.slice(source.indexOf('  private tagChoiceChip('), source.indexOf('  private tagPickerList('));
  const picker = source.slice(source.indexOf('  private tagPickerList('), source.indexOf('  private tagPicker()'));
  assert.match(chip, /Button\(\{ type: ButtonType\.Capsule \}\)/);
  assert.match(chip, /\.constraintSize\(\{ minHeight: 36, maxWidth: '100%' \}\)\.padding\(\{ left: 12, right: 12, top: 4, bottom: 4 \}\)/);
  assert.doesNotMatch(chip, /\.width\('100%'\)|\.layoutWeight\(/);
  assert.match(picker, /Flex\(\{ wrap: FlexWrap\.Wrap,[^\n]*\n\s*ForEach\(group\.tags,[^\n]*\n\s*this\.tagChoiceChip\(tag\)/);
});

test('recommendation catalog has 3 stable groups and 10 valid, translated entries including food delivery', () => {
  assert.deepEqual(TAG_PRESETS.map(group => group.key), ['scene', 'purpose', 'review']);
  assert.deepEqual(TAG_PRESETS.map(group => group.tags.map(tag => tag.key)), [
    ['travel', 'business_trip', 'gathering', 'food_delivery'], ['gift', 'buy_for_others', 'setting_up'],
    ['large_expense', 'impulse_buy', 'buy_again'],
  ]);
  const uiFiles = ['components/TagManagementPage.ets', 'components/ExpenseEditor.ets'];
  const uiKeys = new Set(uiFiles.flatMap(file => [...readFileSync(`${ETS_BASE}/${file}`, 'utf8')
    .matchAll(/app\.string\.(tag_(?:group|recommend)\w*)/g)].map(match => match[1])));
  for (const locale of ['base', 'zh_TW', 'zh_HK', 'en_US', 'ja_JP', 'ko_KR']) {
    const { string } = JSON.parse(readFileSync(new URL(`../entry/src/main/resources/${locale}/element/string.json`, import.meta.url), 'utf8'));
    const text = new Map(string.map(entry => [entry.name, entry.value]));
    const names = new Set();
    const groups = new Set();
    for (const key of uiKeys) assert.ok(text.get(key)?.trim(), `${locale}/${key}`);
    for (const group of TAG_PRESETS) {
      const groupName = text.get(group.name.id);
      assert.ok(groupName && groupName.length <= 20 && groupName === groupName.trim(), `${locale}/${group.key}`);
      groups.add(groupName);
      for (const { key, name: { id } } of group.tags) {
        const name = text.get(id);
        assert.ok(name && name === name.trim() && name.length <= 20, `${locale}/${key}`);
        new ValidatedTag({ id: key, name, groupName, colorKey: group.colorKey });
        names.add(name);
      }
    }
    assert.equal(names.size, 10);
    assert.equal(groups.size, 3);
    if (locale === 'base') assert.equal(text.get('tag_seed_food_delivery'), '外卖');
  }
});
