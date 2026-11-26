/** Host checks for Sheet title material, scroll-through layout and native search fallback. */
import assert from 'node:assert/strict';
import fs from 'node:fs';

const etsRoot = new URL('../entry/src/main/ets/', import.meta.url);
function read(name) {
  const directory = name === 'Index' ? 'pages' : 'components';
  return fs.readFileSync(new URL(`${directory}/${name}.ets`, etsRoot), 'utf8');
}

function method(source, name) {
  const start = source.search(new RegExp(`^  (?:private )?${name}\\(`, 'm'));
  assert.ok(start >= 0, `Missing method: ${name}`);
  const end = source.indexOf('\n  }', start);
  assert.ok(end >= 0, `Missing end of method: ${name}`);
  return source.slice(start, end);
}

const scrollSheets = [
  ['AccountDetailPage', 'periodSheet', 'periodSheetScroller'],
  ['BillDetailsPage', 'customRangeSheet', 'rangeSheetScroller'],
  ['BudgetPage', 'natureEditor', 'natureScroller'],
  ['CategoryManagementPage', 'editorSheet', 'editorScroller'],
  ['ExchangeRatesPage', 'baseCurrencySheet', 'baseGridScroller'],
  ['ExpenseEditor', 'currencyPicker', 'currencyPickerScroller'],
  ['ExpenseEditor', 'tagPicker', 'tagPickerScroller'],
  ['ExpenseEditor', 'optionSheet', 'accountOptionScroller', 'optionSheetScroller'],
  ['ExpenseRecoveryPanel', 'form', 'formScroller'],
  ['LedgerImportPage', 'genericImportSheet', 'genericSheetScroller'],
  ['LedgerExportPage', 'bookSheet', 'bookSheetScroller'],
  ['LedgerExportPage', 'accountSheet', 'accountSheetScroller'],
  ['LedgerExportPage', 'rangeSheet', 'rangeSheetScroller'],
  ['LedgerExportPage', 'fieldSheet', 'fieldSheetScroller'],
  ['PrepaidPage', 'form', 'formScroller'],
  ['SpendingNaturePage', 'editorSheet', 'editorScroller'],
  ['StatisticsPage', 'customSheet', 'customSheetScroller'],
  ['StatisticsPage', 'entriesSheet', 'entriesSheetScroller'],
  ['TagManagementPage', 'editorSheet', 'editorScroller'],
  ['Index', 'bookCurrencySheet', 'bookCurrencyScroller'],
  ['Index', 'bookSheet', 'bookSheetScroller'],
  ['Index', 'filterSheet', 'filterSheetScroller'],
  ['Index', 'budgetSheet', 'budgetSheetScroller']
];

function checkScrollTitle(body, label, scrollers) {
  assert.match(body, /titleMode\(HdsNavigationTitleMode\.MODAL\)/, label);
  assert.match(body, /enableComponentSafeArea: true/, label);
  assert.match(body, /enableScrollEffect: true, scrollEffectType: ScrollEffectType\.IMMERSIVE_GRADIENT_BLUR/, label);
  for (const scroller of scrollers) {
    assert.match(body, new RegExp(`bindToScrollable\\(\\[[^\\]]*this\\.${scroller}\\b`), label);
  }
}
function checkScroller(body, scroller, label) {
  const declaration = new RegExp(`(?:Scroll|Grid)\\(this\\.${scroller}\\b|List\\(\\{[^}]*scroller: this\\.${scroller}\\b`, 'g');
  const start = body.search(declaration);
  assert.ok(start >= 0, `${label} must use ${scroller} for its content`);
  const content = body.slice(start, body.indexOf('.titleMode(') === -1 ? undefined : body.indexOf('.titleMode('));
  assert.match(content, /\.clip\(false\)/, label);
  if (!content.startsWith('Scroll(')) assert.match(content, /\.cachedCount\(\d+, true\)/, label);
}
for (const [file, name, ...scrollers] of scrollSheets) {
  const body = method(read(file), name);
  const label = `${file}.${name}`;
  checkScrollTitle(body, label, scrollers);
  for (const scroller of scrollers) checkScroller(body, scroller, label);
}

const manager = read('CurrencyManagerSheet');
const branches = [['management', 'listScroller'], ['editor', 'editorScroller'], ['flagPicker', 'flagScroller']];
checkScrollTitle(method(manager, 'build'), 'CurrencyManagerSheet', branches.map(([, scroller]) => scroller));
for (const [name, scroller] of branches) checkScroller(method(manager, name), scroller, name);
assert.match(method(read('EntryDetailPage'), 'attachmentPreview'),
  /enableScrollEffect: false, scrollEffectType: ScrollEffectType\.IMMERSIVE_GRADIENT_BLUR/);
const importPage = read('LedgerImportPage');
assert.match(method(importPage, 'genericImportSheetOptions'), /height: 300,/);
assert.match(method(importPage, 'genericImportSheet'), /\.height\('100%'\)\.align\(Alignment\.Top\)/);

for (const [file, search, title, material] of [
  ['ExpenseEditor', 'currencyPickerSearchBar', 'currencyPicker', 'this.chipMaterial'],
  ['ExpenseEditor', 'tagPickerSearchBar', 'tagPicker', 'this.chipMaterial'],
  ['Index', 'bookCurrencySearchBar', 'bookCurrencySheet', 'this.filterMaterials?.searchControl'],
  ['ExchangeRatesPage', 'baseSheetSearchBar', 'baseCurrencySheet', 'this.searchMaterial'],
  ['CurrencyManagerSheet', 'sheetSearchBar', 'sheetTitleBarContent', 'this.searchMaterial']
]) {
  const source = read(file);
  assert.ok(method(source, search).includes(material), `${file}.${search}`);
  assert.match(method(source, title), new RegExp(`bottomBuilder[^\\n]+this\\.${search}\\(\\)`), title);
}
const searchField = read('FormFieldContainer').split('export struct SearchField')[1];
assert.match(searchField, /ApiInfo\.isLightSenseApiAvailable\(\) && this\.material !== undefined/);
assert.match(searchField, /\.backgroundColor\(Color\.Transparent\)\.systemMaterial\(this\.material\)/);
assert.match(searchField, /else \{[\s\S]+xq_exchange_form_field_background[\s\S]+xq_exchange_form_border/);
console.log(`PASS: ${scrollSheets.length + 2} Sheet layouts and five immersed search entry points (host source checks)`);
