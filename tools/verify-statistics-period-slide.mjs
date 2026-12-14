import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';
import { TYPESCRIPT_PATH } from './host-env.mjs';
import { createLoader, ETS_BASE } from './host-loader.mjs';

const ts = createRequire(import.meta.url)(TYPESCRIPT_PATH);
const { shiftedRange } = createLoader()(ETS_BASE + '/presentation/statistics/StatisticsPeriod.ets');
const source = readFileSync('entry/src/main/ets/components/StatisticsPage.ets', 'utf8');
const tree = ts.createSourceFile('statistics.ts', source.replace('export struct', 'class'), ts.ScriptTarget.Latest, true);
const component = tree.statements.find(node => ts.isClassDeclaration(node) && node.name?.text === 'StatisticsPage');
assert.ok(component);
const methods = [
  'rangeValue', 'shiftPeriod', 'canMovePeriod', 'updatePeriodDrag', 'endPeriodDrag', 'settlePeriod',
  'resetPeriodMotion', 'shiftedPeriod', 'periodPageX', 'applyShiftedPeriod',
].map(name => {
  const method = component.members.find(node => ts.isMethodDeclaration(node) && node.name.getText(tree) === name);
  assert.ok(method, `missing statistics method ${name}`);
  return method.getText(tree);
});
const constants = tree.statements.filter(node => ts.isVariableStatement(node) &&
  node.declarationList.declarations.some(declaration => declaration.name.getText(tree).startsWith('STATISTICS_PERIOD_')));
const code = ts.transpileModule(
  `${constants.map(node => node.getText(tree)).join('\n')}\n(class { ${methods.join('\n')} });`,
  { compilerOptions: { target: ts.ScriptTarget.ES2020 } },
).outputText;
const StatisticsPage = vm.runInNewContext(code, { shiftedRange, Curve: { EaseOut: 'ease-out' } });
const page = new StatisticsPage();
const animations = [];
const loaded = [];
let scrollResets = 0;
Object.assign(page, {
  range: 0,
  dateRange: { startDate: '2026-12-28', endDateExclusive: '2027-01-04', bucketUnit: 'day' },
  monthStartDay: 1,
  periodNavigatorWidth: 320,
  periodAnimationVersion: 0,
  load: () => loaded.push(page.dateRange.startDate),
  scroller: { scrollTo: () => { scrollResets++; } },
  getUIContext: () => ({ animateTo: (options, apply) => { animations.push(options); apply(); } }),
});
page.resetPeriodMotion();

page.draggingPeriod = true;
page.updatePeriodDrag(-64);
assert.equal(page.periodPageX(0), '-20%');
assert.equal(page.periodPageX(1), '80%');
page.endPeriodDrag(-64, 0);
animations.at(-1).onFinish();
assert.equal(page.dateRange.startDate, '2026-12-28');
assert.equal(page.periodOffset, 0);
assert.equal(loaded.length, 0);

page.draggingPeriod = true;
page.endPeriodDrag(-80, 0);
assert.equal(page.periodPageX(1), '0%');
assert.equal(page.dateRange.startDate, '2026-12-28', 'keep the source period until it has slid out');
assert.equal(loaded.length, 0);
page.shiftPeriod(1);
assert.equal(animations.length, 2, 'ignore another arrow during settlement');
animations.at(-1).onFinish();
assert.equal(page.dateRange.startDate, '2027-01-04');
assert.deepEqual(loaded, ['2027-01-04']);
assert.equal(scrollResets, 1);

page.draggingPeriod = true;
page.endPeriodDrag(32, 450);
assert.equal(page.periodPageX(-1), '0%');
animations.at(-1).onFinish();
assert.equal(page.dateRange.startDate, '2026-12-28');

page.shiftPeriod(-1);
assert.equal(animations.at(-1).duration, 200);
assert.equal(page.periodPageX(-1), '0%');
page.resetPeriodMotion();
animations.at(-1).onFinish();
assert.equal(page.dateRange.startDate, '2026-12-28', 'a range or context change invalidates the old animation');

page.draggingPeriod = true;
page.updatePeriodDrag(-120);
page.endPeriodDrag(0, 0, true);
animations.at(-1).onFinish();
assert.deepEqual(loaded, ['2027-01-04', '2026-12-28']);
page.range = 3;
assert.equal(page.canMovePeriod(), false);
page.shiftPeriod(1);
assert.equal(animations.length, 5);

const navigator = source.slice(source.indexOf('private periodNavigator()'), source.indexOf('private fixedPeriodNavigator()'));
assert.match(navigator, /PanGesture\(\{ direction: PanDirection.Horizontal/);
assert.equal((source.match(/\.translate\(\{ x: this\.periodPageX\(0\) \}\)/g) || []).length, 2);
assert.match(source, /\.translate\(\{ x: \(1 - this\.switchReveal\) \* 28 \* this\.switchDirection \}\)/, 'inner content carries the range switch reveal offset');
console.log('PASS statistics periods: synchronized offsets, cross-year paging, fling, cancellation and custom range guard');

const body = source.slice(source.indexOf('private content()'), source.lastIndexOf('  build()'));
assert.doesNotMatch(body, /LedgerLoading|stat_47/);
assert.match(body, /if \(this\.statistics !== undefined\) \{\s*this\.trendCard\(\)/);
assert.match(body, /\.enabled\(!this\.loading\).*\.id\('statistics-retry'\)/);
const load = component.members.find(node => ts.isMethodDeclaration(node) && node.name.getText(tree) === 'load');
const loadCode = ts.transpileModule(`(class { ${load.getText(tree)} });`,
  { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText;
const StatsLoader = vm.runInNewContext(loadCode, {
  $r: key => key, I18nText: { get: key => key }, Diag: { error() {} }
});
const loader = new StatsLoader();
const firstResult = { totalMinor: '250' };
Object.assign(loader, {
  active: true, bookId: 'book', dateRange: page.dateRange, requestId: 0, error: '',
  workspace: { statistics: async () => firstResult }, playSwitchReveal() {}, refreshOpenEntries() {}
});
await loader.load();
assert.equal(loader.statistics, firstResult);
loader.workspace.statistics = async () => { throw new Error('statistics failed'); };
await loader.load();
assert.equal(loader.error, 'app.string.stat_1');
assert.equal(loader.statistics, firstResult);
loader.workspace.statistics = async () => ({ totalMinor: '300' });
const retry = loader.load();
assert.equal(loader.error, 'app.string.stat_1');
assert.equal(loader.loading, true);
await retry;
assert.equal(loader.error, '');
assert.equal(loader.statistics.totalMinor, '300');
assert.equal(loader.loading, false);
console.log('PASS statistics loading has no inline prompt, preserves the last result on failure and clears the error on retry success');
