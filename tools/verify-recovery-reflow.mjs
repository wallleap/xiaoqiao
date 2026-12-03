import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';

const require = createRequire(import.meta.url);
const ts = require('/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor/node_modules/typescript/lib/typescript.js');
const ets = new URL('../entry/src/main/ets/', import.meta.url);
const compilerOptions = { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS };
function load(file, bindings = {}) {
  const context = { ...bindings, exports: {} };
  const source = readFileSync(new URL(file, ets), 'utf8');
  vm.runInNewContext(ts.transpileModule(source, { compilerOptions }).outputText, context, { filename: file });
  return context.exports;
}
const bookAllocation = load('domain/model/RecoveryAllocation.ets');
const file = 'components/ExpenseRecoveryPanel.ets';
const text = readFileSync(new URL(file, ets), 'utf8').replace('struct ExpenseRecoveryPanel', 'class ExpenseRecoveryPanel');
const tree = ts.createSourceFile(file + '.ts', text, ts.ScriptTarget.Latest, true);
const declaration = tree.statements.find(node => ts.isClassDeclaration(node) && node.name?.text === 'ExpenseRecoveryPanel');
function pick(name) {
  const member = declaration.members.find(node => ts.isMethodDeclaration(node) && node.name.getText(tree) === name);
  return member.getText(tree);
}
const code = `const Money = { fromMinorText: minor => ({ toDecimalString: () => (Number(minor) / 100).toFixed(2) }) };
const currencyUnit = () => ({ scale: 2 });
const ExpenseAmountInput = { nonnegative: text => ({ minor: BigInt(text) }) };
const recoveryError = error => error.message;
const I18nText = { get: value => value };
const $r = key => key;
exports.panel = class {
  ${pick('refundDraftParts')}
  ${pick('reflowLineAllocations')}
  ${pick('reflowMemberRefunds')}
  ${pick('refundedBookByItem')}
  ${pick('recoveryBookAmount')}
  ${pick('save')}
};`;
const context = { ...bookAllocation, exports: {} };
vm.runInNewContext(ts.transpileModule(code, { compilerOptions }).outputText, context);
const panel = new context.exports.panel();
panel.entry = { currencyId: 'CNY' };

function memberCase(shares, amount, expected) {
  const members = shares.map((share, index) => ({ id: 'm' + index, shareMinor: String(share), refundedMinor: '0' }));
  panel.shareMembers = () => members;
  panel.memberRefundRemaining = member => BigInt(member.shareMinor) - BigInt(member.refundedMinor);
  panel.memberRefundsEdited = false;
  panel.reflowMemberRefunds(BigInt(amount));
  assert.equal(panel.memberRefundTexts.join(','), expected.join(','));
}

function lineCase(amounts, amount, expected) {
  const lines = amounts.map((lineAmount, index) => ({ id: 'l' + index, amountMinor: String(lineAmount) }));
  panel.explicitLines = () => lines;
  panel.lineRemaining = index => BigInt(lines[index].amountMinor);
  panel.lineAllocationsEdited = false;
  panel.reflowLineAllocations(BigInt(amount));
  assert.equal(panel.lineAmountTexts.join(','), expected.join(','));
}

// 问题14回归：预填按各桶自身剩余占比，而非累计占比。
// 三人均摊 ¥60 应预填 20/20/20（缺陷时累计公式得 20/40/0）。
memberCase([8000, 8000, 8000], 6000, ['20.00', '20.00', '20.00']);
// 不均份额 100/20：¥60 应按比例 50/10。
memberCase([10000, 2000], 6000, ['50.00', '10.00']);
// 三行 140/100/50：¥60 应按比例 28.96/20.68/10.36（缺陷时 28.96/49.65/0，合计 78.61 超出金额）。
lineCase([14000, 10000, 5000], 6000, ['28.96', '20.68', '10.36']);
// 两行 140/100：¥60 → 35/25（修复前后均正确，锁定行为）。
lineCase([14000, 10000], 6000, ['35.00', '25.00']);
lineCase([100, 100, 0], 101, ['0.50', '0.51', '0.00']);
memberCase([100, 100, 0], 101, ['0.50', '0.51', '0.00']);
lineCase([100, 100, 0], 200, ['1.00', '1.00', '0.00']);
memberCase([100, 100, 0], 201, ['1.00', '1.00', '0.00']);
memberCase([0, 0], 1, ['0.00', '0.00']);
panel.memberRefundsEdited = true;
panel.memberRefundTexts = ['0.75', '0.25'];
panel.reflowMemberRefunds(150n);
assert.equal(panel.memberRefundTexts.join(','), '0.75,0.25');

async function saveCase(parts, bookTotal, expected, options = {}) {
  const amount = parts.reduce((sum, part) => sum + BigInt(part), 0n);
  const rows = parts.map((part, index) => ({
    id: String(index),
    capacity: BigInt(options.originalCapacities?.[index] ?? part + 100),
    bookMinor: String(options.bookCapacities?.[index] ?? bookTotal),
    bookShareMinor: String(options.bookCapacities?.[index] ?? bookTotal),
  }));
  const saved = [];
  Object.assign(panel, {
    entry: { id: 'expense', bookId: 'book', currencyId: 'CNY',
      bookCurrencyId: (options.sameCurrency ?? (bookTotal === Number(amount))) ? 'CNY' : 'USD',
      paidMinor: options.paidMinor, bookMinor: options.bookMinor, recoveries: options.recoveries },
    editing: options.editing,
    workspace: { saveRecovery: async command => saved.push(command) },
    validateAmount: () => ({ minor: amount }),
    stopInputs: () => {},
    refresh: async () => {},
    explicitLines: () => rows,
    shareMembers: () => rows,
    lineRemaining: index => rows[index].capacity,
    memberRefundRemaining: row => row.capacity,
    lineAmountTexts: parts.map(String),
    memberRefundTexts: parts.map(String),
    recoveryBookAmount: () => BigInt(bookTotal),
    dateText: '2026-10-01',
    timeText: '09:00',
    kind: 'refund',
    lineError: '',
    memberRefundError: '',
    accounts: [],
    accountId: '',
  });
  if (options.paidMinor !== undefined) {
    delete panel.recoveryBookAmount;
    assert.equal(panel.recoveryBookAmount(amount), BigInt(bookTotal));
  }
  await panel.save();
  assert.equal(panel.formError, '');
  if (expected === undefined) {
    assert.equal(saved.length, 0);
    assert.equal(panel.lineError, 'app.string.split_err_allocation_exceeds');
    return;
  }
  assert.equal(saved.length, 1);
  assert.equal(saved[0].bookMinor, String(options.savedBookTotal ?? bookTotal));
  const expectedRows = parts.flatMap((part, index) => part > 0 ? [`${index}:${part}:${expected[index]}`] : []);
  assert.equal(saved[0].lineAllocations.map(row => `${row.lineId}:${row.amountMinor}:${row.bookMinor}`).join(','), expectedRows.join(','));
  assert.equal(saved[0].shareMemberRefunds.map(row => `${row.memberId}:${row.amountMinor}:${row.bookMinor}`).join(','), expectedRows.join(','));
}

await saveCase([2000, 2000, 2000], 6000, [2000, 2000, 2000]);
await saveCase([1500, 1500, 1500, 1500], 6000, [1500, 1500, 1500, 1500]);
await saveCase([50, 51, 0], 203, [100, 103, 0]);
await saveCase([1, 1, 1], 2, [0, 0, 2], { bookCapacities: [0, 0, 2] });
const past = {
  id: 'past',
  lineAllocations: [{ lineId: '1', bookMinor: '2' }],
  shareRefunds: [{ memberId: '1', bookMinor: '2' }],
};
await saveCase([1, 1, 0], 3, [2, 1, 0], { bookCapacities: [2, 3, 0], recoveries: [past] });
await saveCase([1, 1, 0], 3, [1, 2, 0], { bookCapacities: [2, 3, 0], recoveries: [past], editing: past });
await saveCase([1, 1, 0], 3, [1, 1, 0], { bookCapacities: [1, 1, 10], savedBookTotal: 2 });
await saveCase([100, 0], 67, [66, 0], {
  paidMinor: '200', bookMinor: '133', originalCapacities: [100, 100], bookCapacities: [66, 67], savedBookTotal: 66,
});
await saveCase([0, 100], 67, [0, 67], {
  paidMinor: '200', bookMinor: '133', originalCapacities: [100, 100], bookCapacities: [66, 67],
});

const rdbExpenseLines = load('data/rdb/RdbExpenseLines.ets', {
  require: (path) => path.endsWith('/RecoveryAllocation') ? bookAllocation : {},
}).RdbExpenseLines;
const defaultLines = rdbExpenseLines.defaultAllocations([66n, 67n].map((bookMinor, index) => ({
  id: String(index), amountMinor: 100n, bookMinor, allocatedAmountMinor: 0n, allocatedBookMinor: 0n
})), 1n, 1n);
assert.equal(JSON.stringify(defaultLines), '[{"lineId":"0","amountMinor":"1","bookMinor":"1"}]');

const readErrors = [];
const { RdbRecoveryAllocation } = load('data/rdb/RdbRecoveryAllocation.ets', {
  require: path => {
    assert.equal(path, '../Diag');
    return { Diag: { error: (site, error) => readErrors.push({ site, error }) } };
  },
});
const cell = (line, member, amount) => ['expense', 'self', '', 0, 0, line, member, String(amount), String(amount)];
const line = (id, key, amount, created = 1) => ['expense', 'self', id, created, 1, key, '', String(amount), String(amount)];
const member = (id, key, amount, created = 1) => ['expense', 'self', id, created, 2, '', key, String(amount), String(amount)];
const database = values => ({
  async querySql() {
    let index = -1;
    return {
      goToNextRow: () => ++index < values.length,
      getString: column => values[index][column],
      getLong: column => values[index][column],
      close() {},
    };
  },
});
const cursorError = new Error('cannot read query result');
let cursorClosed = false;
await assert.rejects(RdbRecoveryAllocation.personalLines({
  async querySql() {
    return {
      goToNextRow() { throw cursorError; },
      close() { cursorClosed = true; },
    };
  },
}, 'book', '2026-01-01', '2027-01-01'), error => error === cursorError);
assert(cursorClosed);
assert.deepEqual(readErrors, [{ site: 'RdbRecoveryAllocation.read', error: cursorError }]);

const cells = [cell('a', 'friend', 100), cell('b', 'self', 100)];
const a = [{ lineId: 'a', amountMinor: '50', bookMinor: '50' }];
const personal = [{ memberId: 'self', amountMinor: '50', bookMinor: '50' }];
const friend = [{ memberId: 'friend', amountMinor: '50', bookMinor: '50' }];
await assert.rejects(RdbRecoveryAllocation.prepare(database(cells), 'book', 'expense', 'new', 1, a, personal, []),
  /RECOVERY_ALLOCATION_CONFLICT/);
const states = ['self', 'friend'].map(id => ({ id, shareMinor: 100n, bookShareMinor: 100n, refundedMinor: 0n }));
const auto = await RdbRecoveryAllocation.prepare(database(cells), 'book', 'expense', 'new', 1, a, undefined, states);
assert.equal(JSON.stringify(auto), JSON.stringify(friend));

const badRows = [line('bad', 'a', 50), member('bad', 'self', 25), member('bad', 'friend', 25)];
const goodRows = [line('good', 'a', 25, 2), line('good', 'b', 25, 2), member('good', 'friend', 25, 2),
  member('good', 'self', 25, 2)];
const attribution = await RdbRecoveryAllocation.personalLines(database([...cells, ...badRows, ...goodRows]), 'book', '2026-01-01', '2027-01-01');
assert.equal(attribution.has('bad'), false);
assert.equal(attribution.get('good').has('a'), false);
assert.equal(attribution.get('good').get('b'), 25n);

const replay = [cell('a', 'friend', 75), cell('a', 'self', 25), cell('b', 'self', 75),
  line('first', 'a', 25), member('first', 'self', 25)];
await assert.rejects(RdbRecoveryAllocation.prepare(database(replay), 'book', 'expense', 'second', 2,
  [{ lineId: 'a', amountMinor: '25', bookMinor: '25' }],
  [{ memberId: 'self', amountMinor: '25', bookMinor: '25' }], []), /RECOVERY_ALLOCATION_CONFLICT/);

// A greedy assignment to the first row would block the second row's only member.
const augment = [cell('a', 'friend', 50), cell('a', 'self', 50), cell('b', 'friend', 50),
  ...goodRows];
const solved = await RdbRecoveryAllocation.personalLines(database(augment), 'book', '2026-01-01', '2027-01-01');
assert.equal(solved.get('good').get('a'), 25n);
assert.equal(solved.get('good').has('b'), false);

const { RdbStatisticsRepository } = load('data/rdb/RdbStatisticsRepository.ets', {
  require: path => {
    if (path === './RdbRecoveryAllocation') { return { RdbRecoveryAllocation }; }
    if (path.endsWith('/I18nText')) { return { I18nText: { get: value => value } }; }
    return {};
  },
  $r: key => key,
});
const receipt = (id, category, key, self, book, total) =>
  [id, 'expense', 'refund', '', category, 'nature', 1, String(self), '2026-12-01', 1,
    key, String(book), String(total), 'self'];
const stats = new RdbStatisticsRepository({
  async querySql(sql) {
    if (sql.startsWith('WITH parents')) { return database([...cells, ...badRows, ...goodRows]).querySql(); }
    if (!sql.includes('FROM v_expense_recoveries r')) { return database([]).querySql(); }
    return database([receipt('bad', 'cat-a', 'a', 25, 50, 50),
      receipt('good', 'cat-a', 'a', 25, 25, 50), receipt('good', 'cat-b', 'b', 25, 25, 50)]).querySql();
  },
});
const entries = await stats.rawEntries('book', '2026-01-01', '2027-01-01');
assert.equal(entries.find(entry => entry.id === 'bad').categoryId, '');
assert.equal(entries.find(entry => entry.id === 'bad').bookMinor, '-25');
assert.equal(entries.find(entry => entry.id === 'good#a').bookMinor, '0');
assert.equal(entries.find(entry => entry.id === 'good#b').bookMinor, '-25');

const writes = [];
class Predicates {
  equalTo() { return this; }
}
const { RdbRecoveryRepository } = load('data/rdb/RdbRecoveryRepository.ets', {
  require: path => {
    if (path === './RdbRecoveryAllocation') { return { RdbRecoveryAllocation }; }
    if (path === './RdbExpenseLines') {
      return { RdbExpenseLines: {
        loadLineStates: async () => [{}],
        insertAllocations: async (_db, _id, _book, values) => writes.push(values),
        seal: async () => {},
      } };
    }
    if (path === './RdbExpenseShares') {
      return { RdbExpenseShares: {
        loadMatrixMembers: async () => states,
        validateExplicitRefunds: values => values,
        insertRefundAllocations: async (_db, _id, _book, values) => writes.push(values),
        seal: async () => {},
      } };
    }
    if (path.endsWith('/ExpenseLine')) { return { validateRecoveryLineAllocations: values => values }; }
    if (path.endsWith('/Currencies')) { return { currencyUnit: () => ({}) }; }
    if (path.endsWith('/Money')) { return { Money: { fromMinorText: text => ({ toSafeMinorNumber: () => Number(text) }) } }; }
    if (path.endsWith('/FxConversion')) { return { validateConversion() {} }; }
    if (path.endsWith('/Diag')) { return { Diag: { error() {} } }; }
    if (path === '@kit.ArkData') { return { relationalStore: { RdbPredicates: Predicates } }; }
    return {};
  },
});
const repositoryStore = {
  async querySql(sql) {
    if (sql.startsWith('WITH parents')) { return database(cells).querySql(); }
    if (sql.startsWith('SELECT revision')) {
      const result = await database([[1, 'CNY', '200', '200']]).querySql();
      return { ...result, goToFirstRow: result.goToNextRow };
    }
    if (sql.includes('FROM expense_recoveries')) { return database([]).querySql(); }
    assert.fail(sql);
  },
  async insert(_table, values) { writes.push(values); },
  async update(values) { writes.push(values); return 1; },
};
const command = {
  id: 'refund', transactionId: 'expense', bookId: 'book', kind: 'refund', amountMinor: '50',
  localDate: '2026-12-01', occurredAtMs: Date.UTC(2026, 11, 1, 12), offsetMinutes: 0, note: '',
  lineAllocations: a, accountId: '',
};
await assert.rejects(RdbRecoveryRepository.save(repositoryStore, { ...command, shareMemberRefunds: personal }),
  /RECOVERY_ALLOCATION_CONFLICT/);
assert.equal(writes.length, 0);
await RdbRecoveryRepository.save(repositoryStore, command);
assert.equal(JSON.stringify(writes.at(-1)), JSON.stringify(friend));
console.log('verify-recovery-reflow: PASS');
