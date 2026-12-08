/** Host checks for Sheet title material, scroll-through layout and native search fallback. */
import assert from 'node:assert/strict';
import fs from 'node:fs';

const etsRoot = new URL('../entry/src/main/ets/', import.meta.url);
for (const directory of ['components', 'pages']) {
  const sourceDir = new URL(`${directory}/`, etsRoot);
  for (const file of fs.readdirSync(sourceDir).filter(name => name.endsWith('.ets'))) {
    const source = fs.readFileSync(new URL(file, sourceDir), 'utf8');
    const materialImport = source.match(/import\s*\{([^}]+)\}\s*from\s*'\.\.\/presentation\/materials\/MaterialOptions';/);
    for (const helper of ['applyPopupMaterial', 'applySegmentMaterial']) {
      if (source.includes(`${helper}(`)) {
        assert.ok(materialImport?.[1].split(',').some(name => name.trim() === helper),
          `${file} calls ${helper} without importing it from MaterialOptions`);
      }
    }
  }
}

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
  ['BookManagementPage', 'currencySheet', 'currencyScroller'],
  ['Index', 'bookSheet', 'bookSheetScroller'],
  ['LedgerFilterSheet', 'build', 'scroller'],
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
assert.match(method(read('EntryDetailPage'), 'recoveryPanel'),
  /ExpenseRecoveryPanel\(\{[\s\S]+sheetMaterial: this\.menuMaterial/);
const recoveryPanel = read('ExpenseRecoveryPanel');
const recoveryForm = method(recoveryPanel, 'form');
assert.match(method(recoveryPanel, 'formSheetOptions'), /applyPopupMaterial\(options, this\.sheetMaterial\)/);
assert.match(recoveryForm, /\.margin\(\{ bottom: 16 \+ this\.formBottomInset \}\)/);
assert.match(recoveryForm, /\.expandSafeArea\(\[SafeAreaType\.SYSTEM\], \[SafeAreaEdge\.BOTTOM\]\)/);
assert.match(recoveryForm, /recovery_12[^\n]+\n\s+\.padding\(\{ left: 8, right: 8 \}\)/);
assert.match(recoveryForm, /recovery_22[^\n]+\n[^\n]+\n\s+\.padding\(\{ left: 8, right: 8 \}\)/);
const importPage = read('LedgerImportPage');
assert.match(method(importPage, 'genericImportSheetOptions'), /height: 300,/);
assert.match(method(importPage, 'genericImportSheet'), /\.height\('100%'\)\.align\(Alignment\.Top\)/);
const entryOptions = method(read('ExpenseEditor'), 'optionSheetOptions');
assert.match(entryOptions, /const isCategoryPicker = this\.optionKind === 0/);
assert.match(entryOptions, /height: isCategoryPicker \? SheetSize\.MEDIUM : 440/);
assert.match(entryOptions, /if \(isCategoryPicker\) \{\s+options\.detents = \[SheetSize\.MEDIUM, SheetSize\.LARGE\];\s+options\.dragBar = true/);
assert.match(method(read('ExpenseEditor'), 'optionSheet'),
  /ForEach\(this\.children\(\)[^\n]*\n\s*\}\.width\('100%'\)\s*\}\.layoutWeight\(1\)\.width\('100%'\)\.align\(Alignment\.TopStart\)/);

for (const [file, search, title, material] of [
  ['ExpenseEditor', 'currencyPickerSearchBar', 'currencyPicker', 'this.chipMaterial'],
  ['ExpenseEditor', 'tagPickerSearchBar', 'tagPicker', 'this.chipMaterial'],
  ['BookManagementPage', 'currencySearchBar', 'currencySheet', 'this.searchMaterial'],
  ['ExchangeRatesPage', 'baseSheetSearchBar', 'baseCurrencySheet', 'this.searchMaterial'],
  ['CurrencyManagerSheet', 'sheetSearchBar', 'sheetTitleBarContent', 'this.searchMaterial']
]) {
  const source = read(file);
  assert.ok(method(source, search).includes(material), `${file}.${search}`);
  assert.match(method(source, title), new RegExp(`bottomBuilder[^\\n]+this\\.${search}\\(\\)`), title);
}
// The book currency search keeps the home filter search material, now handed to BookManagementPage by Index.
assert.ok(read('Index').includes('searchMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.searchControl : undefined'));
const searchField = read('FormFieldContainer').split('export struct SearchField')[1];
assert.match(method(searchField, 'build'), /if \(deviceInfo\.apiAvailable\('26\.0\.0'\)\) \{\s+if \(this\.material !== undefined\)/);
assert.match(method(searchField, 'build'), /else \{\s+this\.plainSearch\(\)/);
assert.match(searchField, /\.backgroundColor\(Color\.Transparent\)\.systemMaterial\(this\.material\)/);
assert.match(method(searchField, 'plainSearch'), /xq_exchange_form_field_background[\s\S]+xq_exchange_form_border/);
console.log(`PASS: ${scrollSheets.length + 2} Sheet layouts and five immersed search entry points (host source checks)`);

const bankPicker = read('AccountBankPicker');
const bankPage = method(bankPicker, 'build');
assert.match(bankPage, /HdsNavigation\(\) \{\s*(?:\/\/[^\n]*\n\s*)*List\(\{ scroller: this\.scroller \}\)/);
assert.match(bankPage, /bottomBuilder:[^\n]+this\.bankSearch\(\)[^\n]+DIRECTLY_SHOW/);
assert.match(bankPage, /scrollEffectType: this\.titleScrollEffect\(\)[\s\S]+?\.bindToScrollable\(\[this\.scroller\]\)[\s\S]+?this\.bankIndex\(\)/);
assert.match(bankPage, /\.hideToolBar\(true\)[\s\S]+?titleBar\(\{ avoidLayoutSafeArea: true, enableComponentSafeArea: true/);
assert.doesNotMatch(bankPage, /\.contentStartOffset\(/);
assert.match(bankPage, /\.ignoreLayoutSafeArea\(\[LayoutSafeAreaType\.SYSTEM\], \[LayoutSafeAreaEdge\.BOTTOM\]\)\s+this\.bankIndex\(\)/);
assert.match(method(bankPicker, 'titleScrollEffect'), /MaterialType\.NONE[\s\S]+?ScrollEffectType\.GRADIENT_BLUR : ScrollEffectType\.IMMERSIVE_GRADIENT_BLUR/);
assert.match(bankPage, /\.contentEndOffset\(16 \+ this\.bottomInset\)/);
assert.match(bankPage, /\.ignoreLayoutSafeArea\(\[LayoutSafeAreaType\.SYSTEM\], \[LayoutSafeAreaEdge\.TOP, LayoutSafeAreaEdge\.BOTTOM\]\)/);
assert.match(method(bankPicker, 'indexAvailableHeight'), /- this\.bottomInset/);
assert.equal((bankPage.match(/\.height\(LayoutPolicy\.matchParent\)/g) ?? []).length, 3,
  'Bank picker List, HDS navigation and outer Stack must measure into the expanded viewport');
assert.doesNotMatch(bankPage, /\.height\('100%'\)/);
assert.match(bankPage, /padding\(\{ left: 16, right: 36 \}\)/);
assert.match(bankPage, /\.onScrollIndex\([\s\S]+?this\.selectedLetter = first/);
assert.match(method(bankPicker, 'bankSearch'), /this\.searchBottom = Number\(area\.globalPosition\.y\) \+ Number\(area\.height\)/);
const bankIndex = method(bankPicker, 'bankIndex');
assert.match(bankIndex, /\.autoCollapse\(true\)/);
assert.match(bankIndex, /this\.scroller\.scrollToIndex\(index, false, ScrollAlign\.START\)/);
assert.match(bankIndex, /\.height\(this\.indexHeight\(\)\)/);
console.log('PASS: bank picker pins search, binds the direct list, and bounds the interactive index below search.');
