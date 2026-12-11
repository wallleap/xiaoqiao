import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';
import { TYPESCRIPT_PATH } from './host-env.mjs';

const ts = createRequire(import.meta.url)(TYPESCRIPT_PATH);
const source = readFileSync('entry/src/main/ets/components/LedgerMonthPicker.ets', 'utf8');
const tree = ts.createSourceFile('month-picker.ts', source.replace('export struct', 'class'), ts.ScriptTarget.Latest, true);
const component = tree.statements.find(node => ts.isClassDeclaration(node) && node.name?.text === 'LedgerMonthPicker');
assert.ok(component);
const methods = [
  'aboutToAppear', 'aboutToDisappear', 'selected', 'canShiftYear', 'shiftYear',
  'updateYearDrag', 'endYearDrag', 'settleYear', 'yearPageX',
].map(name => {
  const method = component.members.find(node => ts.isMethodDeclaration(node) && node.name.getText(tree) === name);
  assert.ok(method, `missing month picker method ${name}`);
  return method.getText(tree);
});
const constants = tree.statements.filter(node => ts.isVariableStatement(node)).map(node => node.getText(tree));
const code = ts.transpileModule(
  `${constants.join('\n')}\n(class { ${methods.join('\n')} });`,
  { compilerOptions: { target: ts.ScriptTarget.ES2020 } },
).outputText;
const MonthPicker = vm.runInNewContext(code, {
  Date: class extends Date { constructor() { super(2026, 11, 11, 12); } },
  Curve: { EaseOut: 'ease-out' },
});

function createPicker(initialYear = 2025) {
  const picker = new MonthPicker();
  const animations = [];
  Object.assign(picker, {
    initialYear, yearGridWidth: 320, yearAnimationVersion: 0, selectedMonth: '2025-12',
    getUIContext: () => ({ animateTo: (options, apply) => { animations.push(options); apply(); } }),
  });
  picker.aboutToAppear();
  return { picker, animations };
}

const { picker, animations } = createPicker();
picker.draggingYear = true;
picker.updateYearDrag(-64);
assert.equal(picker.yearPageX(0), '-20%');
assert.equal(picker.yearPageX(1), '80%');
picker.endYearDrag(-64, 0);
animations.at(-1).onFinish();
assert.equal(picker.year, 2025);
assert.equal(picker.yearPageX(0), '0%');

picker.draggingYear = true;
picker.endYearDrag(-80, 0);
assert.equal(picker.yearPageX(1), '0%');
assert.equal(picker.year, 2025);
picker.shiftYear(-1);
assert.equal(animations.length, 2, 'ignore arrows during settlement');
animations.at(-1).onFinish();
assert.equal(picker.year, 2026);
assert.equal(picker.selected(2025, 11), true);
assert.equal(picker.selected(2026, 11), false);
assert.equal(picker.canShiftYear(1), false);

picker.draggingYear = true;
picker.updateYearDrag(-640);
assert.equal(picker.yearOffset, -0.18);
picker.endYearDrag(-640, -900);
animations.at(-1).onFinish();
assert.equal(picker.year, 2026);

picker.draggingYear = true;
picker.endYearDrag(36, 450);
assert.equal(picker.yearPageX(-1), '0%');
animations.at(-1).onFinish();
assert.equal(picker.year, 2025);

picker.shiftYear(1);
assert.equal(animations.at(-1).duration, 200);
assert.equal(picker.yearPageX(1), '0%');
picker.aboutToDisappear();
picker.aboutToAppear();
animations.at(-1).onFinish();
assert.equal(picker.year, 2025, 'dismissed animation must not change a reopened picker');

picker.draggingYear = true;
picker.updateYearDrag(120);
picker.endYearDrag(0, 0, true);
animations.at(-1).onFinish();
assert.equal(picker.year, 2025);
assert.equal(picker.yearPageX(0), '0%');

const first = createPicker(1900);
first.picker.shiftYear(-1);
assert.equal(first.animations.length, 0);
assert.equal(first.picker.canShiftYear(-1), false);
assert.match(source, /onActionUpdate\(\(event: GestureEvent\) => \{ this\.updateYearDrag\(event\.offsetX\); \}\)/);
assert.equal((source.match(/\.translate\(\{ x: this\.yearPageX\(step\) \}\)/g) || []).length, 2);
console.log('PASS month picker: directional drag, threshold and fling, boundaries, cancellation and synchronized offsets');
