/** Host checks for the production ring geometry, selection, and label placement. */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';

const require = createRequire(import.meta.url);
const ts = require('/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor/node_modules/typescript/lib/typescript.js');
const source = readFileSync(new URL('../entry/src/main/ets/components/StatisticsPage.ets', import.meta.url), 'utf8');
const constants = source.match(/^const RING_.*;$/gm).join('\n');
const palette = source.match(/const RING_COLORS: CategoryRingColor\[\] = \[[\s\S]*?\n\];/)[0];
const paletteKeys = Array.from(palette.matchAll(/fill: \$r\('app\.color\.(\w+)'\), label: \$r\('app\.color\.(\w+)'\)/g),
  ([, fill, label]) => ({ fill, label }));
const methods = ['ringTotal', 'ringSlices', 'ringPoint', 'ringPath', 'selectedRingKey', 'selectedRingSlice',
  'selectRingSlice', 'clickRing', 'ringLabels'].map(name =>
  source.match(new RegExp('  private ' + name + '\\([\\s\\S]*?\\n  \\}'))[0]).join('\n');
const context = { exports: {}, $r: key => ({ id: key }) };
vm.runInNewContext(ts.transpileModule(`${constants}\n${palette}\nexport class Chart { ${methods} }`, {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText, context);

function chart(expenses, incomes = []) {
  const categories = values => values.map((amount, index) => ({
    key: String(index), amountMinor: String(amount), name: `Category ${index}`,
  }));
  return Object.assign(new context.exports.Chart(), {
    ringChartWidth: 280, selectedExpenseSlice: '', selectedIncomeSlice: '',
    rankedCategories: income => categories(income ? incomes : expenses),
    getUIContext: () => ({ vp2px: vp => vp * 2 }),
  });
}

const mixed = chart([4900, 2500, 1400, 700, 300, 150, 40, 10, 0, -100], [10]);
const slices = mixed.ringSlices(false);
assert.equal(slices.length, 8);
assert.equal(mixed.ringTotal(false), 10000n);
assert.equal(slices[0].share, 49);
assert.equal(slices[7].share, 0.1);
assert.equal(slices[0].startAngle, -90);
assert.equal(slices[7].startAngle + slices[7].sweepAngle, 270);
assert(slices[7].sweepAngle > 1);
const labelKeys = page => Array.from(page.ringLabels(false), label => label.slice.key);
assert.deepEqual(labelKeys(mixed), ['0', '1', '2']);

const tiny = slices[7];
const angle = (tiny.startAngle + tiny.sweepAngle / 2) * Math.PI / 180;
const x = 72 + 52 * Math.cos(angle);
const y = 72 + 52 * Math.sin(angle);
mixed.clickRing(false, x, y);
assert.equal(mixed.selectedRingSlice(false)?.key, tiny.key);
assert.equal(mixed.selectedRingSlice(true), undefined);
assert.deepEqual(labelKeys(mixed), ['0', '1', '2', '7']);
mixed.clickRing(false, x, y);
assert.deepEqual(labelKeys(mixed), ['0', '1', '2']);
mixed.clickRing(false, x, y, true);
mixed.clickRing(false, x, y, true);
assert.equal(mixed.selectedRingSlice(false)?.key, tiny.key);
mixed.clickRing(false, 72, 72);
assert.equal(mixed.selectedRingSlice(false)?.key, tiny.key);

const crowded = chart([7000, 1100, 1000, 899, 1]);
crowded.selectedExpenseSlice = '4';
for (const width of [208, 256, 280, 360, 608]) {
  crowded.ringChartWidth = width;
  const labels = crowded.ringLabels(false);
  assert.equal(labels.length, 4);
  for (const label of labels) {
    assert(label.x >= 0 && label.x + label.width <= width);
    assert(label.y - 36 >= 0 && label.y <= 192);
    assert(label.right ? label.x >= width / 2 + 72 : label.x + label.width <= width / 2 - 72);
  }
  for (const right of [true, false]) {
    const side = labels.filter(label => label.right === right).sort((a, b) => a.anchor.y - b.anchor.y);
    side.slice(1).forEach((label, index) => assert(label.y - side[index].y >= 40));
  }
}
const single = chart([10]);
assert.equal(single.ringSlices(false)[0].sweepAngle, 360);
assert.match(single.ringPath(single.ringSlices(false)[0], false), / Z$/);
const empty = chart([0, -100]);
assert.equal(empty.ringSlices(false).length, 0);
assert.equal(empty.ringLabels(false).length, 0);

assert.equal(new Set(paletteKeys.map(color => color.fill)).size, 8);
assert.equal(new Set(paletteKeys.map(color => color.label)).size, 8);
function luminance(argb) {
  assert.match(argb, /^#FF[0-9A-F]{6}$/);
  return argb.slice(3).match(/../g).map(hex => parseInt(hex, 16) / 255)
    .map(value => value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4)
    .reduce((sum, value, index) => sum + value * [0.2126, 0.7152, 0.0722][index], 0);
}
for (const theme of ['base', 'dark']) {
  const resource = new URL(`../entry/src/main/resources/${theme}/element/color.json`, import.meta.url);
  const colors = new Map(JSON.parse(readFileSync(resource, 'utf8')).color.map(item => [item.name, item.value]));
  const surface = luminance(colors.get('xq_app_surface_card'));
  const swatches = new Set();
  for (const { fill, label } of paletteKeys) {
    const fillColor = colors.get(fill);
    const labelColor = colors.get(label);
    swatches.add(fillColor);
    const color = luminance(labelColor);
    const contrast = (Math.max(color, surface) + 0.05) / (Math.min(color, surface) + 0.05);
    assert(contrast >= 4.5, `${theme}: ${label}, contrast ${contrast}`);
    if (theme === 'base') { assert(luminance(fillColor) > color); }
    else { assert.equal(fillColor, labelColor); }
  }
  assert.equal(swatches.size, paletteKeys.length);
}
for (let size = 2; size <= 3 * paletteKeys.length; size++) {
  const colors = chart(Array(size).fill(100)).ringSlices(false).map(slice => slice.color.fill.id);
  colors.forEach((color, index) => assert.notEqual(color, colors[(index + 1) % size]));
}
assert.match(source, /\.fill\(slice\.color\.fill\)/);
assert.match(source, /\.stroke\(label\.slice\.color\.label\)/);
assert.match(source, /\.fontColor\(label\.slice\.color\.label\)/);
console.log('PASS: ring geometry and selection, responsive labels, and distinct palette colors with readable contrast in both themes.');
