import { TYPESCRIPT_PATH } from './host-env.mjs';
/** Production flow pagination and page state against an isolated, in-memory SQLite fixture. */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { DatabaseSync } from 'node:sqlite';
import vm from 'node:vm';

const ts = createRequire(import.meta.url)(TYPESCRIPT_PATH);
const root = new URL('../entry/src/main/ets/', import.meta.url);
const read = path => readFileSync(new URL(path, root), 'utf8');
let language = 'zh-Hans';
const localization = { exports: {}, require: () => ({ i18n: { System: {
  getAppPreferredLanguage: () => language,
  getSystemLanguage: () => 'en-US',
} } }) };
vm.runInNewContext(ts.transpileModule(read('utils/I18nText.ets'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText, localization);
const { I18nText } = localization.exports;
assert.equal(I18nText.ledgerDayTitle('2026-10-08', 2026), '10月8日');
assert.equal(I18nText.ledgerDayTitle('2025-10-08', 2026), '2025年10月8日');
assert.equal(I18nText.ledgerDayTitle('2027-01-01', 2026), '2027年1月1日');
assert.equal(I18nText.ledgerDayTitle('2024-02-29', 2026), '2024年2月29日');
assert.equal(I18nText.ledgerDayTitle('2024-02-29', 2024), '2月29日');
language = 'en-US';
assert.equal(I18nText.ledgerDayTitle('2026-10-08', 2026), 'Oct 8');
assert.equal(I18nText.ledgerDayTitle('2025-10-08', 2026), 'Oct 8, 2025');
for (const systemMode of ['default', '']) {
  language = systemMode;
  assert.equal(I18nText.ledgerDayTitle('2026-10-08', 2026), 'Oct 8');
  assert.equal(I18nText.isEnglish(), true);
}
console.log('PASS: date group labels show the year only outside the current year, including leap days.');

function execute(method, globals) {
  const context = { exports: {}, ...globals };
  vm.runInNewContext(ts.transpileModule(`export class Fixture { ${method} }`, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText, context);
  return context.exports.Fixture;
}

const sql = new DatabaseSync(':memory:');
sql.exec('CREATE TABLE fixture(id TEXT, sort_ms INTEGER, local_date TEXT, kind TEXT, minor TEXT, expense_fee TEXT, book TEXT, source INTEGER)');
const insert = sql.prepare('INSERT INTO fixture VALUES (?, ?, ?, ?, ?, ?, ?, ?)');
let sequence = 0;
function entry(kind, day, { book = 'b1', source = 0, fee = '0' } = {}) {
  sequence++;
  insert.run(`entry-${sequence}`, sequence, `2026-11-${day}`, kind, '100', fee, book, source);
}
for (let i = 0; i < 58; i++) { entry('expense', 16); }
for (let i = 0; i < 7; i++) { entry('income', 17); }
entry('refund', 18, { source: 1 });
entry('transfer', 19, { fee: '10' });
entry('transfer', 20);
entry('prepaid_fund', 21, { source: 2 });
entry('expense', 22);
entry('expense', 19, { book: 'b2' });
for (let i = 0; i < 50; i++) { entry('expense', 16, { book: 'b3' }); }

const projection = source => `SELECT id,sort_ms,local_date,kind,minor,expense_fee FROM fixture WHERE book=? AND source=${source}`;
const repository = read('data/rdb/RdbLedgerSearch.ets').match(/  static async flow\([\s\S]*?\n  \}/)[0];
const flow = execute(repository, {
  TRANSACTIONS: projection(0), RECOVERIES: projection(1), PREPAID: projection(2),
  RdbLedgerSearch: { entry: rows => ({ id: rows.getString(0), occurredAtMs: rows.getLong(1), date: rows.getString(2) }) },
  Diag: { error() {} },
}).flow;
let counts = 0;
const db = { async querySql(statement, args) {
  if (statement.includes('SELECT COUNT(*)')) { counts++; }
  const query = sql.prepare(statement);
  query.setReturnArrays(true);
  const values = query.all(...args);
  let row = -1;
  return { goToFirstRow() { row = 0; return values.length > 0; },
    goToNextRow() { return ++row < values.length; }, getString: index => String(values[row][index]),
    getLong: index => Number(values[row][index]), close() {} };
} };
const all = { startDate: '', endDateExclusive: '', kind: 0 };
const bounded = { startDate: '2026-11-16', endDateExclusive: '2026-11-22', kind: 0 };
const first = await flow(db, 'b1', all);
assert.equal(first.totalCount, 70);
assert.equal(first.entries.length, 50);
assert.equal(first.hasMore, true);
assert.equal(counts, 1);
const second = await flow(db, 'b1', all, first.nextCursor);
assert.equal(second.totalCount, undefined);
assert.equal(second.entries.length, 20);
assert.equal(second.hasMore, false);
assert.equal(new Set([...first.entries, ...second.entries].map(item => item.id)).size, 70);
assert.equal(counts, 1);
assert.equal((await flow(db, 'b1', bounded)).totalCount, 69);
assert.equal((await flow(db, 'b1', { ...bounded, kind: 1 })).totalCount, 60);
assert.equal((await flow(db, 'b1', { ...bounded, kind: 2 })).totalCount, 7);
assert.equal((await flow(db, 'b2', all)).totalCount, 1);
assert.equal((await flow(db, 'b3', all)).totalCount, 50);
assert.equal((await flow(db, 'empty', all)).totalCount, 0);
assert.equal(counts, 3);
sql.close();

const fetchFlow = read('components/BillDetailsPage.ets').match(/  private async fetchFlow\([\s\S]*?\n  \}/)[0];
const playSwitchReveal = read('components/BillDetailsPage.ets').match(/  private playSwitchReveal\(\): void \{[\s\S]*?\n  \}/)[0];
const beginSwitch = read('components/BillDetailsPage.ets').match(/  private beginSwitch\([\s\S]*?\n  \}/)[0];
const Page = execute(fetchFlow + '\n' + playSwitchReveal + '\n' + beginSwitch, { presentEntry: value => value, $r: key => key, I18nText: { get: key => key } });
const pending = [];
const page = Object.assign(new Page(), {
  active: true, isFlow: () => true, flowRange: 0, kind: 0, request: 0,
  refreshTagBatchCount: () => undefined,
  workspace: { flowEntries(query, cursor) { return new Promise(resolve => pending.push({ query, cursor, resolve })); } },
});
const obsolete = page.fetchFlow(false);
page.kind = 1;
const selected = page.fetchFlow(false);
assert.equal(page.flowTotalCount, undefined);
assert.equal(pending[1].query.kind, 1);
pending[1].resolve({ ...first, totalCount: 60 });
await selected;
pending[0].resolve(first);
await obsolete;
assert.equal(page.flowTotalCount, 60);
const append = page.fetchFlow(true);
assert.equal(pending[2].cursor, first.nextCursor);
pending[2].resolve(second);
await append;
assert.equal(page.flowTotalCount, 60);
console.log('PASS: exact counts for filters, books, empty and multi-page results; one count query per initial load and stale results ignored.');
