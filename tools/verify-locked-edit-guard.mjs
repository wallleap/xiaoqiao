import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';

const require = createRequire(import.meta.url);
const ts = require('/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor/node_modules/typescript/lib/typescript.js');
const sourcePath = process.argv[2] || new URL('../entry/src/main/ets/components/ExpenseEditor.ets', import.meta.url);
const text = readFileSync(sourcePath, 'utf8').replace('struct ExpenseEditor', 'class ExpenseEditor');
const tree = ts.createSourceFile('ExpenseEditor.ets.ts', text, ts.ScriptTarget.Latest, true);
const declaration = tree.statements.find(node => ts.isClassDeclaration(node) && node.name?.text === 'ExpenseEditor');
function pick(name) {
  const member = declaration.members.find(node => ts.isMethodDeclaration(node) && node.name.getText(tree) === name);
  assert.ok(member !== undefined, `method ${name} not found (pre-fix source?)`);
  return member.getText(tree);
}

// 问题16回归（谓词逻辑）：锁定（有退款/结算）账目编辑时，金额与锁定行/成员合计不一致必须在保存前拦截。
const code = `exports.guard = class { ${pick('splitLocked')}\n${pick('shareLocked')}\n${pick('lockedAmountMismatch')} };`;
const context = { exports: {} };
vm.runInNewContext(ts.transpileModule(code, { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText, context);
const guard = new context.exports.guard();

const lines = (amounts, book) => amounts.map((amount, index) =>
  ({ id: 'l' + index, amountMinor: String(amount), bookMinor: String(book === undefined ? amount : book[index]) }));
const members = shares => shares.map((share, index) =>
  ({ id: 'm' + index, shareMinor: String(share), bookShareMinor: String(share) }));

// E2E-06 缺陷场景：有退款、真实拆分行 14000+10000，改金额 30000 保存——修复前无前置拦截（落 editor_49 误导文案），修复后返回 true。
guard.editingEntry = { kind: 'expense', recoveries: [{}], expenseLines: lines([14000, 10000]) };
assert.equal(guard.lockedAmountMismatch(BigInt(30000), BigInt(30000)), true, 'locked lines: changed amount must be rejected');
// 金额与锁定行合计一致（24000）时放行。
assert.equal(guard.lockedAmountMismatch(BigInt(24000), BigInt(24000)), false, 'locked lines: unchanged amount must pass');
// 本位币合计不一致同样拒绝。
assert.equal(guard.lockedAmountMismatch(BigInt(24000), BigInt(25000)), true, 'locked lines: book sum mismatch must be rejected');
// 隐式单行（id 为空，旧账无拆分行）不参与拦截——该路径改金额为合法编辑（仅受 RECOVERY_EXCEEDS_PAID 约束）。
guard.editingEntry = { kind: 'expense', recoveries: [{}], expenseLines: lines([24000]).map(line => ({ ...line, id: '' })) };
assert.equal(guard.lockedAmountMismatch(BigInt(30000), BigInt(30000)), false, 'implicit single line must not block edits');
// 锁定成员（有未删结算、无退款）：金额与成员合计不一致拒绝，一致放行。
guard.editingEntry = { kind: 'expense', recoveries: [], shareSettlements: [{ deleted: false }], shareMembers: members([8000, 8000, 8000]) };
assert.equal(guard.lockedAmountMismatch(BigInt(30000), BigInt(30000)), true, 'locked members: changed amount must be rejected');
assert.equal(guard.lockedAmountMismatch(BigInt(24000), BigInt(24000)), false, 'locked members: unchanged amount must pass');
// 已撤销结算不构成锁定。
guard.editingEntry = { kind: 'expense', recoveries: [], shareSettlements: [{ deleted: true }], shareMembers: members([8000, 8000, 8000]) };
assert.equal(guard.lockedAmountMismatch(BigInt(30000), BigInt(30000)), false, 'cancelled settlement must not lock');
// 未锁定（无退款、无结算）不拦截。
guard.editingEntry = { kind: 'expense', recoveries: [], shareSettlements: [], expenseLines: lines([14000, 10000]) };
assert.equal(guard.lockedAmountMismatch(BigInt(30000), BigInt(30000)), false, 'unlocked entry must not be blocked');
// 非支出/无编辑对象不拦截。
guard.editingEntry = { kind: 'income', recoveries: [{}] };
assert.equal(guard.lockedAmountMismatch(BigInt(30000), BigInt(30000)), false, 'non-expense must not be blocked');
guard.editingEntry = undefined;
assert.equal(guard.lockedAmountMismatch(BigInt(30000), BigInt(30000)), false, 'create mode must not be blocked');

// 问题16回归（接线与兜底文案）：save() 必须调用前置校验并提示 editor_116；
// 捕获链在 editor_49 兜底之前必须按「Abort due to constraint violation」给出确定性拒绝提示 editor_117。
const save = pick('save');
assert.ok(save.includes('this.lockedAmountMismatch('), 'save() must call lockedAmountMismatch');
assert.ok(save.includes('app.string.editor_116'), 'save() must surface editor_116 on locked amount mismatch');
const shareBranch = save.indexOf('EXPENSE_HAS_SHARE_SETTLEMENTS');
const constraintBranch = save.indexOf('Abort due to constraint violation');
const fallbackBranch = save.indexOf('app.string.editor_49');
assert.ok(constraintBranch > -1 && constraintBranch > shareBranch && constraintBranch < fallbackBranch,
  'constraint-violation branch must sit after share branch and before editor_49 fallback');
assert.ok(save.indexOf('app.string.editor_117') > -1 && save.indexOf('app.string.editor_117') < fallbackBranch,
  'save() must surface editor_117 for masked trigger rejections');

// 六语言键完整性：editor_116/editor_117 必须在各语言 string.json 中存在且非空。
for (const locale of ['base', 'en_US', 'zh_HK', 'zh_TW', 'ja_JP', 'ko_KR']) {
  const strings = JSON.parse(readFileSync(new URL(`../entry/src/main/resources/${locale}/element/string.json`, import.meta.url), 'utf8')).string;
  const key116 = strings.find(item => item.name === 'editor_116');
  const key117 = strings.find(item => item.name === 'editor_117');
  assert.ok(key116 && key116.value.trim().length > 0, `editor_116 missing in ${locale}`);
  assert.ok(key117 && key117.value.trim().length > 0, `editor_117 missing in ${locale}`);
}
console.log('verify-locked-edit-guard: PASS');
