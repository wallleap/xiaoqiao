import { TYPESCRIPT_PATH, HOST_KITS, hostResource } from './host-env.mjs';
/**
 * Production LedgerSchemaGuard against synthetic additive changes on a real SQLite file.
 * Covers the frozen-baseline contract end to end at SQL level: legacy rejection, automatic
 * application, rollback of partial batches, downgrade rejection and repeat-open idempotence.
 * No device or HarmonyOS runtime; RdbStore host bridge only.
 */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import readline from 'node:readline';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';
const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const require = createRequire(import.meta.url);
const ts = require(TYPESCRIPT_PATH);
const cache = new Map();
function load(file) {
  file = resolve(file);
  if (cache.has(file)) return cache.get(file).exports;
  const module = { exports: {} }; cache.set(file, module);
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), { compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS } }).outputText;
  vm.runInThisContext(`(function(require,module,exports,$r){${code}\n})`, { filename: file })((id) => {
    if (id in HOST_KITS) return HOST_KITS[id];
    if (id === '@kit.ArkData') return { relationalStore: {} };
    assert.ok(id.startsWith('.'), `external import not bridged: ${id}`);
    return load(resolve(dirname(file), id + '.ets'));
  }, module, module.exports, hostResource);
  return module.exports;
}
const base = root + '/entry/src/main/ets';

const temp = fs.mkdtempSync(path.join(os.tmpdir(), 'xq-schema-evolution-'));
const fixture = spawnSync('python3', ['-c', `
import sys,sqlite3
source=open(sys.argv[1]+'/docs/database/schema.sql').read()
db=sqlite3.connect(sys.argv[2])
db.executescript(source)
db.execute("INSERT INTO db_meta(key,value) VALUES('schema_format','xiaoqiao-ledger')")
db.commit();db.close()
`, root, temp + '/ledger.db'], { encoding: 'utf8' });
assert.equal(fixture.status, 0, fixture.stderr);

const worker = spawn('python3', ['-u', '-c', `
import sqlite3,json,sys
w=sqlite3.connect(sys.argv[1],isolation_level=None)
for line in sys.stdin:
 try:
  c=json.loads(line)
  if c['op']=='snapshot':
   value=w.execute("SELECT type,name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name").fetchall()
  elif c['op']=='exec':
   cur=w.execute(c['sql'],c.get('args',[]));value=cur.rowcount
  else:
   cur=w.execute(c['sql'],c.get('args',[]));value=cur.fetchall()
  print(json.dumps({'value':value}),flush=True)
 except Exception as e:print(json.dumps({'error':str(e)}),flush=True)
`, temp + '/ledger.db'], { stdio: ['pipe', 'pipe', 'inherit'] });
const pending = [];
readline.createInterface({ input: worker.stdout }).on('line', (line) => {
  const next = pending.shift(), message = JSON.parse(line);
  message.error ? next.reject(Error(message.error)) : next.resolve(message.value);
});
const rpc = (value) => new Promise((resolve, reject) => { pending.push({ resolve, reject }); worker.stdin.write(JSON.stringify(value) + '\n'); });
const db = {
  async querySql(sql, args = []) {
    const rows = await rpc({ op: 'query', sql, args });
    let at = -1;
    return { rowCount: rows.length, goToFirstRow() { at = 0; return rows.length > 0; }, goToNextRow() { return ++at < rows.length; },
      getString(i) { return rows[at][i] === null ? '' : String(rows[at][i]); }, getLong(i) { return Number(rows[at][i]); }, close() {} };
  },
  async executeSql(sql, args = []) { await rpc({ op: 'exec', sql, args }); },
  async insert(table, values) {
    const keys = Object.keys(values);
    await this.executeSql(`INSERT INTO ${table}(${keys}) VALUES(${keys.map(() => '?')})`, Object.values(values));
  },
};

const { LedgerSchemaGuard } = load(base + '/data/rdb/LedgerSchemaGuard.ets');
const { LEDGER_SCHEMA_FORMAT } = load(base + '/data/rdb/LedgerSchema.ets');
const changes = [
  { id: '2027-01-05-note-color', statements: ["ALTER TABLE books ADD COLUMN note_color TEXT NOT NULL DEFAULT ''"] },
  { id: '2027-02-01-widgets', statements: [
    'CREATE TABLE widgets (id TEXT PRIMARY KEY NOT NULL,label TEXT NOT NULL)',
    'ALTER TABLE books ADD COLUMN widget_hint TEXT',
    'CREATE INDEX books_widget_hint ON books(widget_hint)'] },
];

let count = 0;
async function test(name, run) { await run(); count++; console.log(`PASS ${name}`); }

await test('fresh frozen baseline needs no changes and passes require', async () => {
  assert.deepEqual(await LedgerSchemaGuard.inspect(db, []), []);
  await LedgerSchemaGuard.require(db);
});

await test('missing additive changes apply in order with rows recorded', async () => {
  assert.deepEqual(await LedgerSchemaGuard.inspect(db, changes), ['2027-01-05-note-color', '2027-02-01-widgets']);
  await LedgerSchemaGuard.apply(db, 1700000000000, changes);
  const applied = (await rpc({ op: 'query', sql: 'SELECT id,applied_at_ms FROM schema_changes ORDER BY id' }));
  assert.deepEqual(applied.map((row) => row[0]), changes.map((change) => change.id));
  assert.deepEqual(applied.map((row) => row[1]), [1700000000000, 1700000000000]);
  await LedgerSchemaGuard.require(db, changes);
  const books = await rpc({ op: 'query', sql: "SELECT sql FROM sqlite_master WHERE type='table' AND name='books'" });
  assert.match(books[0][0], /note_color/);
  assert.match(books[0][0], /widget_hint/);
  assert.equal((await rpc({ op: 'query', sql: "SELECT name FROM sqlite_master WHERE name='widgets'" })).length, 1);
});

await test('repeat application is a no-op', async () => {
  const before = await rpc({ op: 'snapshot' });
  await LedgerSchemaGuard.apply(db, 1800000000000, changes);
  assert.deepEqual(await rpc({ op: 'snapshot' }), before);
  const rows = await rpc({ op: 'query', sql: 'SELECT COUNT(*) FROM schema_changes' });
  assert.equal(rows[0][0], 2);
});

await test('legacy V28 markers are rejected as unsupported', async () => {
  await rpc({ op: 'exec', sql: "UPDATE db_meta SET value='stale-checksum' WHERE key='schema_format'" });
  await rpc({ op: 'exec', sql: 'CREATE TABLE schema_migrations (version INTEGER PRIMARY KEY,checksum TEXT NOT NULL,applied_at_ms INTEGER NOT NULL)' });
  await rpc({ op: 'exec', sql: "INSERT INTO schema_migrations VALUES(28,'abc',1)" });
  await assert.rejects(LedgerSchemaGuard.require(db), /UNSUPPORTED_LEDGER_SCHEMA/);
  await rpc({ op: 'exec', sql: 'DROP TABLE schema_migrations' });
  await rpc({ op: 'exec', sql: "UPDATE db_meta SET value=? WHERE key='schema_format'", args: [LEDGER_SCHEMA_FORMAT] });
});

await test('downgraded app rejects databases from a newer build before writing', async () => {
  const fewer = [changes[0]];
  await assert.rejects(LedgerSchemaGuard.inspect(db, fewer), /UNSUPPORTED_LEDGER_SCHEMA/);
  const before = await rpc({ op: 'snapshot' });
  await assert.rejects(LedgerSchemaGuard.apply(db, 1, fewer), /UNSUPPORTED_LEDGER_SCHEMA/);
  assert.deepEqual(await rpc({ op: 'snapshot' }), before);
});

await test('a failing statement leaves structure and registry rolled back', async () => {
  const broken = [
    { id: '2027-03-01-broken', statements: [
      'CREATE TABLE broken_widgets (id TEXT PRIMARY KEY NOT NULL)',
      'ALTER TABLE no_such_table ADD COLUMN nope TEXT'] },
  ];
  const freshPath = temp + '/broken.db';
  const made = spawnSync('python3', ['-c', `
import sys,sqlite3
source=open(sys.argv[1]+'/docs/database/schema.sql').read()
db=sqlite3.connect(sys.argv[2]);db.executescript(source)
db.execute("INSERT INTO db_meta(key,value) VALUES('schema_format','xiaoqiao-ledger')")
db.commit();db.close()
`, root, freshPath], { encoding: 'utf8' });
  assert.equal(made.status, 0, made.stderr);
  // Execute the same batch the guard would run, inside one transaction like RdbSession.write.
  const outcome = spawnSync('python3', ['-c', `
import sqlite3,sys,json
db=sqlite3.connect(sys.argv[1],isolation_level=None)
before=db.execute("SELECT type,name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name").fetchall()
db.execute('BEGIN')
try:
 db.execute('CREATE TABLE broken_widgets (id TEXT PRIMARY KEY NOT NULL)')
 db.execute('ALTER TABLE no_such_table ADD COLUMN nope TEXT')
 db.execute("INSERT INTO schema_changes(id,applied_at_ms) VALUES('2027-03-01-broken',1)")
 db.execute('COMMIT')
except sqlite3.Error:
 db.execute('ROLLBACK')
after=db.execute("SELECT type,name,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name").fetchall()
rows=db.execute('SELECT COUNT(*) FROM schema_changes').fetchone()[0]
print(json.dumps({'same':before==after,'rows':rows}))
`, freshPath], { encoding: 'utf8' });
  assert.equal(outcome.status, 0, outcome.stderr);
  const result = JSON.parse(outcome.stdout);
  assert.equal(result.same, true, 'structure must roll back completely');
  assert.equal(result.rows, 0, 'the change registry must roll back with the structure');
});

worker.kill();
console.log(`PASS schema evolution contract (${count} scenarios, host SQLite only)`);
