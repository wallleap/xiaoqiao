import { TYPESCRIPT_PATH } from './host-env.mjs';
import { createLoader, ETS_BASE } from './host-loader.mjs';
/** Host coverage for production CSV header detection, platform routing and bundled assets. */
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { DatabaseSync } from 'node:sqlite';
import vm from 'node:vm';

const ts = createRequire(import.meta.url)(TYPESCRIPT_PATH);
const src = new URL('../entry/src/main/', import.meta.url);
const read = path => readFileSync(new URL(path, src), 'utf8');
const parser = read('ets/data/exchange/LedgerCsvImport.ets');
const helpers = parser.slice(parser.indexOf('function normalizeHeader('), parser.indexOf('function parseDateTime('));
const context = { exports: {} };
vm.runInNewContext(ts.transpileModule(helpers, {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText, context);
const { detectCsvMapping, detectHeaderRowIndex, genericTemplateMapping, matchesPlatformHeaders, parseCsvRows, tableFromRows } = context.exports;

const transferHelpers = parser.slice(parser.indexOf('const EXTERNAL_RECEIPT_LABELS'), parser.indexOf('function amount('));
const transferContext = { exports: {} };
vm.runInNewContext(ts.transpileModule(transferHelpers + '\nexport { isTransferText };', {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText, transferContext);
const { transferPurposeFromText, isTransferText } = transferContext.exports;
for (const label of ['外部收款', '单边收款', '單邊收款']) {
  assert.equal(transferPurposeFromText(label), 'external_receipt');
  assert.equal(isTransferText(label), true);
}
for (const label of ['偿还借款', '償還借款', '借款还款']) {
  assert.equal(transferPurposeFromText(label), 'loan_repayment');
  assert.equal(isTransferText(label), true);
}

const examples = [
  {
    source: 'alipay',
    headers: '交易时间,交易分类,交易对方,商品说明,收/支,金额,收/付款方式,交易状态,交易订单号',
    row: '2026-11-26 12:30:00,餐饮,测试商户,"咖啡, 热",支出,18.00,余额,交易成功,alipay-demo',
    expected: { date: '2026-11-26 12:30:00', type: '支出', amount: '18.00', note: '咖啡, 热',
      account: '余额', status: '交易成功', sourceId: 'alipay-demo' }
  },
  {
    source: 'wechat',
    headers: '交易时间,交易类型,交易对方,商品,方向,收支,金额(元),支付方式,当前状态,交易单号',
    row: '45592.70208333333,商户消费,测试商户,咖啡,支付,支出,18.00,零钱,支付成功,wechat-demo',
    expected: { date: '45592.70208333333', type: '支出', amount: '18.00', account: '零钱',
      status: '支付成功', sourceId: 'wechat-demo' }
  },
  {
    source: 'miaomiao',
    headers: '记账时间,记账日期,收支方向,一级分类,金额,资金账户,备注',
    row: '18:08,2026-11-26,收入,工资,50.00,现金,示例',
    expected: { date: '2026-11-26', time: '18:08', type: '收入', category: '工资',
      amount: '50.00', account: '现金', note: '示例' }
  },
  {
    source: 'generic',
    headers: '日期,时间,类型,金额,分类',
    row: '2026-11-26,10:03,支出,15.00,餐饮',
    expected: { date: '2026-11-26', time: '10:03', type: '支出', amount: '15.00' }
  }
];
for (const { source, headers, row, expected } of examples) {
  const rows = parseCsvRows(`导出说明\r\n账单明细\r\n${headers}\r\n${row}`, ',');
  const index = detectHeaderRowIndex(rows, source);
  assert.equal(index, 2, source);
  const table = tableFromRows(rows, ',', index);
  const mapping = detectCsvMapping(table.headers, source);
  assert.equal(table.rowNumbers[0], 4, source);
  for (const [field, value] of Object.entries(expected)) {
    assert.equal(table.rows[0][mapping[field]], value, `${source} / ${field}`);
  }
}

for (const platform of ['alipay', 'wechat', 'miaomiao']) {
  for (const example of examples.filter(item => item.source !== platform)) {
    assert.equal(detectHeaderRowIndex([example.headers.split(',')], platform), -1,
      `${platform} must reject ${example.source} headers`);
  }
}
assert.equal(detectHeaderRowIndex(['时间,类型,分类,金额,账户'.split(',')], 'miaomiao'), -1);
assert.equal(detectHeaderRowIndex(['日期,类型,金额,分类,账户'.split(',')], 'generic'), 0);

const page = read('ets/components/LedgerImportPage.ets');
const catalog = page.slice(page.indexOf('const IMPORT_PLATFORMS'), page.indexOf('@Component'));
const entries = [...catalog.matchAll(/id: '([^']+)'.*?icon: \$r\('app\.media\.([^']+)'\), csv: (true|false), xlsx: (true|false)/g)];
assert.equal(entries.length, 15);
assert.deepEqual(entries.slice(0, 5).map(([, id]) => id), ['generic', 'alipay', 'wechat', 'qianji', 'miaomiao']);
assert.ok(page.includes('this.platformGrid(IMPORT_PLATFORMS)'));
assert.ok(!page.includes('data-import-more-platforms'));
assert.deepEqual(entries.filter(([, , , csv, xlsx]) => csv === 'true' || xlsx === 'true')
  .map(([, id, , csv, xlsx]) => [id, csv, xlsx]), [
  ['generic', 'true', 'true'], ['alipay', 'true', 'false'], ['wechat', 'true', 'true'], ['miaomiao', 'true', 'true']
]);
for (const [, id, icon] of entries) {
  assert.ok(existsSync(new URL(`resources/base/media/${icon}.${id === 'alipay' || id === 'generic' ? 'svg' : 'jpg'}`, src)), icon);
}
const resourceNames = new Set([...page.matchAll(/\$r\('app\.string\.(import_(?:platform|generic|template|mapping|preview)_[^']+)'\)/g)]
  .map(match => match[1]));
for (const locale of ['base', 'en_US', 'ja_JP', 'ko_KR', 'zh_HK', 'zh_TW']) {
  const strings = JSON.parse(read(`resources/${locale}/element/string.json`)).string;
  for (const key of resourceNames) {
    const values = strings.filter(item => item.name === key);
    assert.equal(values.length, 1, `${locale}/${key}`);
    assert.ok(values[0].value.trim(), `${locale}/${key}`);
  }
  const headers = strings.find(item => item.name === 'import_template_headers').value.split('|');
  const template = genericTemplateMapping(headers);
  assert.deepEqual([template.date, template.type, template.amount, template.category, template.account, template.note],
    [0, 1, 2, 3, 4, 5], locale);
  assert.equal(genericTemplateMapping([...headers].reverse()).date, 5, locale);
  assert.equal(genericTemplateMapping([...headers.slice(0, 5), headers[0]]), undefined, locale);
  assert.equal(detectHeaderRowIndex([['説明'], headers], 'generic'), 1, locale);
}
console.log('PASS: generic file first, 15 visible sources, format support, platform-specific header fixtures and six locales.');

const transpile = source => ts.transpileModule(source, {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText;
function evaluateModule(source, dependencies = {}) {
  const module = { exports: {} };
  vm.runInNewContext(transpile(source), {
    exports: module.exports,
    require: name => {
      assert.ok(Object.hasOwn(dependencies, name), name);
      return dependencies[name];
    }
  });
  return module.exports;
}
const currencyUnitModule = evaluateModule(read('ets/core/money/CurrencyUnit.ets'));
const moneyModule = evaluateModule(read('ets/core/money/Money.ets'), { './CurrencyUnit': currencyUnitModule });
const currencies = evaluateModule(read('ets/core/money/Currencies.ets'), { './CurrencyUnit': currencyUnitModule });
const domainModules = new Map();
function loadDomain(path) {
  if (domainModules.has(path.href)) { return domainModules.get(path.href); }
  const module = { exports: {} };
  vm.runInNewContext(transpile(readFileSync(path, 'utf8')), {
    exports: module.exports,
    $r: key => key,
    require: name => name.startsWith('.') ? loadDomain(new URL(name + '.ets', path)) : {},
  });
  domainModules.set(path.href, module.exports);
  return module.exports;
}
const transferDomain = loadDomain(new URL('ets/domain/model/TransferRecord.ets', src));
const expenseDomain = loadDomain(new URL('ets/domain/model/ExpenseRecord.ets', src));
const importedAccounts = loadDomain(new URL('ets/domain/model/ImportedAccountMatch.ets', src));
const load = createLoader();
const { SeedNames } = load(ETS_BASE + '/utils/SeedNames.ets');
const { I18nText } = load(ETS_BASE + '/utils/I18nText.ets');
const expensePresets = load(ETS_BASE + '/data/rdb/ExpenseCategoryPreset.ets');
const incomePresets = load(ETS_BASE + '/data/rdb/IncomeCategoryPreset.ets');
const parserWithAliasTables = parser + '\nexport { EXPENSE_CATEGORY_ALIASES, INCOME_CATEGORY_ALIASES, detectExternalImport };';
const { previewCsv, balanceSnapshotImportId, EXPENSE_CATEGORY_ALIASES, INCOME_CATEGORY_ALIASES, detectExternalImport } = evaluateModule(parserWithAliasTables, {
  '../../core/money/CurrencyUnit': currencyUnitModule,
  '../../core/money/Money': moneyModule,
  '../../core/money/Currencies': currencies,
  '../../domain/model/FxEntrySnapshot': {},
  '../../domain/model/ImportedAccountMatch': importedAccounts,
  '../../domain/model/TransferRecord': transferDomain,
  '../../domain/model/SpendingNature': {},
  '../../domain/model/LedgerLocation': {},
  '../../utils/SeedNames': { SeedNames },
  '../rdb/ExpenseCategoryPreset': expensePresets,
  '../rdb/IncomeCategoryPreset': incomePresets,
  './ImportCategoryHints': load(ETS_BASE + '/data/exchange/ImportCategoryHints.ets'),
  '../backup/BackupFiles': {},
  '@kit.ArkTS': {},
});

const chooseMethod = page.slice(page.indexOf('  private async choosePlatformFile('),
  page.indexOf('  private filteredImportPreview()'));
const previewLimit = page.match(/const INITIAL_IMPORT_PREVIEW_ROWS: number = \d+;/)[0];
const importStages = page.match(/enum ImportStage \{[^}]+\}/)[0];
const previewMethods = page.slice(page.indexOf('  private filteredImportPreview()'), page.indexOf('  private mappingLabel('));
const previewSource = page.slice(page.indexOf('class ImportPreviewDataSource'), page.indexOf('interface ImportPlatform'));
const { ImportPreviewDataSource } = evaluateModule('export ' + previewSource);
const mappingMethods = page.slice(page.indexOf('  private hasRequiredMapping('), page.indexOf('  private statusBarColor()'));
const applyRowsMethod = page.slice(page.indexOf('  private applyImportRows('), page.indexOf('  private resetProfileSelection()'));
const backMethod = page.slice(page.indexOf('  private handleBack()'), page.indexOf('  private openGenericImport()'));
const receiptMethods = page.slice(page.indexOf('  private applyReceiptAccountChoice('), page.indexOf('  @Builder\n  private receiptAccountField('));
const sourceCellsMethod = page.slice(page.indexOf('  private sourceCells('), page.indexOf('  private projectedEntry('));
const projectedEntryMethod = page.slice(page.indexOf('  private projectedEntry('), page.indexOf('  private async confirmImportCsv('));
const confirmImportMethod = page.slice(page.indexOf('  private async confirmImportCsv('), page.indexOf('  private togglePreviewSelection('));
const filters = [];
const mergeModes = [];
const fileDialogEvents = [];
const reads = [];
let documentAggregationSupported = false;
let selected = [];
const alipayCsv = examples[0].headers + '\n' + examples[0].row;
const loadedRows = parseCsvRows(alipayCsv, ',');
const genericRows = parseCsvRows('日期,收支类型,金额,分类,账户,备注\n2026-11-26,支出,18.00,餐饮,,咖啡', ',');
let previewCount = 0;
let lastPreviewOptions;
const snapshot = {
  categories: [{ id: 'other', name: '其他', parentId: '', iconKey: 'other' }],
  incomeCategories: [{ id: 'salary', name: '工资', parentId: '', iconKey: 'salary' }],
  accounts: [{ id: 'cash', name: '现金', currencyId: 'CNY' }],
  spendingNatures: [], entries: []
};
function presetCategories(kind, groups) {
  return Array.from(groups).flatMap(group => {
    const id = `sample-book:${kind}-${group.key}`;
    return [{ id, parentId: '', name: group.name }, ...Array.from(group.children ?? [], child => ({
      id: `${id}-${child.key}`, parentId: id, name: child.name
    }))];
  });
}
const fullCatalog = {
  ...snapshot, categories: presetCategories('expense', expensePresets.EXPENSE_CATEGORY_PRESET),
  incomeCategories: presetCategories('income', incomePresets.INCOME_CATEGORY_PRESET)
};
const aliasHeaders = ['日期', '类型', '金额', '分类'];
for (const [kind, categories, aliases] of [
  ['支出', fullCatalog.categories, EXPENSE_CATEGORY_ALIASES],
  ['收入', fullCatalog.incomeCategories, INCOME_CATEGORY_ALIASES]
]) {
  const entries = Object.entries(aliases);
  const targetNames = new Set(Object.values(aliases));
  const missing = categories.filter(category => !targetNames.has(category.name)).map(category => category.name);
  assert.deepEqual(missing, [], `${kind}预设缺少别名：${missing.join('、')}`);
  const byName = new Map(categories.map(category => [category.name, category.id]));
  const table = tableFromRows([aliasHeaders, ...entries.map(([alias]) => ['2026-11-26', kind, '1.00', alias])], ',', 0);
  for (const locale of ['base', 'en_US', 'ja_JP', 'ko_KR', 'zh_HK', 'zh_TW']) {
    const strings = new Map(JSON.parse(read(`resources/${locale}/element/string.json`)).string.map(({ name, value }) => [name, value]));
    I18nText.initialize({ resourceManager: { getStringSync: (v) => strings.get(typeof v === 'object' && v !== null ? v.id : v) } });
    const localize = category => ({ ...category, name: SeedNames.category(category.name) });
    const ledger = { ...fullCatalog, categories: fullCatalog.categories.map(localize), incomeCategories: fullCatalog.incomeCategories.map(localize) };
    const preview = previewCsv(table, detectCsvMapping(table.headers), ledger,
      { createMissingCategories: true, createMissingAccounts: false, existingIds: [] });
    entries.forEach(([alias, target], index) => {
      const label = `${locale} ${kind} ${alias} → ${target}`;
      assert.ok(!byName.has(alias) && byName.has(target), label);
      assert.equal(preview[index].valid, true, label);
      assert.equal(preview[index].categoryId, byName.get(target), label);
      assert.equal(preview[index].createCategory, false, label);
    });
  }
}
I18nText.initialize(undefined);
for (const [headers, platform] of [
  [examples[0].headers, 'alipay'], [examples[1].headers, 'wechat']
]) {
  const rows = parseCsvRows(headers + '\n1', ',');
  const detection = detectExternalImport(rows);
  assert.equal(detection.platform, platform, `external detect ${platform}`);
  assert.equal(detection.headerIndex, 0, `external detect ${platform} index`);
}
const externalMiaomiao = detectExternalImport(parseCsvRows(
  '记账日期,记账时间,收支,一级分类,资金账户,金额,备注\n2026-11-26,12:00,支出,餐饮,现金,10,咖啡', ','));
assert.equal(externalMiaomiao.platform, 'miaomiao');
const externalTemplate = detectExternalImport(parseCsvRows(
  '日期,收支类型,金额,分类,账户,备注\n2026-11-26,支出,10,餐饮,现金,咖啡', ','));
assert.equal(externalTemplate.platform, 'generic');
assert.equal(externalTemplate.headerIndex, 0);
const externalUnknown = detectExternalImport(parseCsvRows('foo,bar\n1,2', ','));
assert.equal(externalUnknown.platform, 'generic');
assert.equal(externalUnknown.headerIndex, 0);
const aliasBoundaryRows = tableFromRows([aliasHeaders, ...['打车', '地铁票', '交通 / 出租车', 'KTV', '绩效奖金', '当日打车报销']
  .map(name => ['2026-11-26', '支出', '1.00', name])], ',', 0);
const renamedMetro = fullCatalog.categories.map(category => category.name === '地铁' ? { ...category, name: '通勤专用' } : category);
const boundaryPreview = previewCsv(aliasBoundaryRows, detectCsvMapping(aliasHeaders), {
  ...fullCatalog, categories: renamedMetro.filter(category => category.name !== '唱歌')
}, { createMissingCategories: true, createMissingAccounts: false, existingIds: [] });
assert.equal(boundaryPreview[0].categoryId, 'sample-book:expense-transport-taxi');
for (const row of boundaryPreview.slice(1)) {
  assert.equal(row.categoryId, '', row.categoryName);
  assert.equal(row.createCategory, true, row.categoryName);
}
const getKey = key => key.split('.').pop();
const pickerContext = {
  exports: {},
  Curve: { EaseInOut: 'ease-in-out' },
  $r: getKey,
  I18nText: { get: key => key, format: key => key },
  deviceInfo: { deviceType: 'phone', apiAvailable: version => {
    assert.equal(version, '26.0.0');
    return documentAggregationSupported;
  } },
  picker: {
    DocumentSelectMode: { FILE: 0 },
    MergeTypeMode: { DOCUMENT: 3 },
    DocumentSelectOptions: class {},
    DocumentViewPicker: class {
      async select(options) {
        assert.equal(options.maxSelectNumber, 1);
        assert.equal(options.selectMode, 0);
        assert.equal(options.fileSuffixFilters.length, 1);
        filters.push(options.fileSuffixFilters[0]);
        mergeModes.push(options.mergeMode);
        return selected;
      }
    },
  },
  fileUri: { FileUri: class {
    constructor(uri) { this.name = decodeURIComponent(uri.split('/').pop()); }
  } },
  readXlsxImport: async (uri, _cacheDir, scanSheets, findHeader) => {
    assert.equal(route.readingImportFile, true);
    reads.push(['xlsx', uri]);
    const sheets = [{ path: 'sheet.xml' }];
    let sheetPath = 'sheet.xml';
    let rows = uri.endsWith('Template.XLSX') ? genericRows : loadedRows;
    const wechatRows = parseCsvRows(examples[1].headers + '\n' + examples[1].row, ',');
    if (uri.endsWith('WeChat.XLSX')) { rows = wechatRows; }
    if (uri.endsWith('SecondSheet.xlsx')) {
      assert.equal(scanSheets, true);
      assert.equal(findHeader(rows), -1);
      sheetPath = 'second.xml';
      sheets.push({ path: sheetPath });
      rows = wechatRows;
    }
    return { sheets, sheetPath, rows, headerIndex: findHeader(rows) };
  },
  readDelimitedText: async uri => {
    assert.equal(route.readingImportFile, true);
    reads.push(['csv', uri]);
    if (uri.endsWith('Incomplete.csv')) { return '日期,金额\n2026-11-26,18.00'; }
    if (uri.endsWith('Miaomiao.csv')) { return examples[2].headers + '\n' + examples[2].row; }
    return alipayCsv;
  },
  BackupFiles: { info: async (_uri, name) => ({ sha256: name }) },
  detectCsvDelimiter: () => ',',
  detectHeaderRowIndex,
  detectCsvMapping,
  genericTemplateMapping,
  matchesPlatformHeaders,
  parseCsvRows,
  tableFromRows,
  previewCsv: (table, mapping, ledger, options) => {
    previewCount++;
    lastPreviewOptions = options;
    return previewCsv(table, mapping, ledger, options);
  },
  currencyUnit: currencies.currencyUnit,
  Money: moneyModule.Money,
  SeedNames: { category: name => name, account: name => name },
  presentEntry: entry => entry,
  transferPurposeLabel: purpose => purpose,
  Diag: { error: (_scope, error) => { throw error; } },
};
vm.runInNewContext(ts.transpileModule(`${previewLimit} export ${importStages} export class ImportPage { ${chooseMethod} ${previewMethods} ${mappingMethods} ${applyRowsMethod} ${backMethod} ${receiptMethods} ${sourceCellsMethod} ${projectedEntryMethod} ${confirmImportMethod} }`, {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText, pickerContext);
const { ImportPage, ImportStage } = pickerContext.exports;
const route = new ImportPage();
const reviewPage = Object.assign(new ImportPage(), {
  snapshot: fullCatalog, loadedPlatform: 'generic', needsManualMapping: true, xlsxSheets: [], selectedSheetIndex: () => 0,
  existingImportIds: [], categoryChoices: new Map(), previewRevision: 0, importPreview: [], previewLines: new ImportPreviewDataSource()
});
const reviewHeaders = ['日期', '类型', '金额', '分类', '商品', '备注'];
const reviewExamples = [
  ['购物', '香蕉', '给家里买的', 'expense-food-fruit'],
  ['购物', '', 'T恤', 'expense-clothes-tops'],
  ['购物', '洗衣液', '', 'expense-home-household'],
  ['购物', '香蕉和T恤', '', ''],
  ['购物', '香蕉', 'T恤', ''],
  ['购物', '', '淘宝', ''],
  ['住房', '', '月租', 'expense-home-rent'],
  ['住房', '', '电费', 'expense-home-utilities'],
  ['住房', '', '', ''],
  ['通讯', '', '宽带续费', 'expense-home-phone-internet'],
  ['通讯', '', '买手机', 'expense-home-electronics'],
  ['通讯', '', '', 'expense-home-phone-internet'],
  ['数码', '', '', 'expense-home-electronics'],
  ['维修', '', '修空调', ''],
  ['维修', '', '修车', 'expense-car-repair'],
  ['办公', '', '打印纸', 'expense-study-stationery'],
  ['办公', '', '笔记本电脑', 'expense-home-electronics'],
  ['烟酒', '', '啤酒', 'expense-food-alcohol'],
  ['社交', '', '请客吃饭', 'expense-gift-treat'],
  ['追星', '', '演唱会门票', 'expense-fun-shows'],
  ['蔬菜', '', '', 'expense-food-groceries'],
  ['礼品', '', '', 'expense-gift-gifts'],
  ['家庭', '', '家用', ''],
  ['购物', '', '沐浴露', 'expense-home-household'],
  ['购物', '', '清洁剂', 'expense-home-household'],
  ['通讯', '', 'chatgpt', ''],
  ['购物', '', 'chatgpt会员', 'expense-home-subscriptions'],
  ['购物', '', '买一杯瑞幸咖啡', 'expense-food-coffee-tea'],
  ['购物', '', '腾讯视频会员', 'expense-fun-streaming'],
  ['购物', '', '高铁票', 'expense-transport-train'],
  ['购物', '', '云南白药牙膏', 'expense-home-household'],
];
const reviewInput = [reviewHeaders, ...reviewExamples.map(([category, product, note]) => ['2026-11-26', '支出', '10', category, product, note])];
reviewPage.applyImportRows(reviewInput, 0, ',');
for (const [index, [source, product, note, target]] of reviewExamples.entries()) {
  const row = reviewPage.importPreview[index];
  assert.equal(row.categoryId, target ? 'sample-book:' + target : '', `${source} ${product} ${note}`);
  assert.equal(row.valid, !!target);
  assert.equal(row.note, note);
  if (!target) { assert.equal(row.categoryReview.state, 'pending'); }
}
const shoppingGroup = reviewPage.pendingCategoryGroups().find(group => group.source === '购物');
assert.equal(shoppingGroup.count, 3);
reviewPage.categoryRowNumber = 3;
reviewPage.selectReviewCategory('sample-book:income-salary');
assert.equal(reviewPage.categoryChoices.size, 0);
reviewPage.selectReviewCategory('sample-book:expense-clothes');
assert.equal(reviewPage.importPreview[1].categoryReview.state, 'chosen');
reviewPage.keepCategoryGroup(shoppingGroup);
assert.deepEqual(Array.from(reviewPage.importPreview.slice(0, 6), row => row.categoryReview.state),
  ['suggested', 'chosen', 'suggested', 'kept', 'kept', 'kept']);
assert.ok(reviewPage.importPreview.slice(3, 6).every(row => row.valid && row.selected && row.createCategory && row.categoryName === '购物'));
const reviewedPurchases = reviewPage.importPreview.slice(0, 6);
reviewPage.applyImportRows(reviewInput, 0, ',');
assert.equal(reviewPage.categoryChoices.size, 0);
assert.equal(reviewPage.importPreview[3].categoryReview.state, 'pending');
const isolated = tableFromRows([reviewHeaders, ['2026-11-26', '支出', '10', '通讯', '', '']], ',', 0);
const reviewed = (table, ledger = fullCatalog, opts = {}) => previewCsv(table, detectCsvMapping(table.headers), ledger,
  { createMissingCategories: true, createMissingAccounts: false, existingIds: [], ...opts });
const autoRow = reviewed(isolated)[0];
assert.equal(autoRow.categoryReview.state, 'kept');
assert.equal(autoRow.valid, true);
assert.equal(autoRow.createCategory, true);
const ownShopping = { ...fullCatalog, categories: [...fullCatalog.categories, { id: 'own', name: '购物', parentId: '' }] };
const ownRow = reviewed(tableFromRows(reviewInput, ',', 0), ownShopping)[0];
assert.equal(ownRow.categoryId, 'own');
assert.equal(ownRow.categoryReview, undefined);
const loanTable = tableFromRows([['日期', '类型', '金额', '分类', '账户', '转入账户', '转账用途'],
  ...[
    ['收入', '借入', '现金', '', ''], ['支出', '借出', '现金', '', ''],
    ['转账', '借入', '', '现金', ''], ['收入', '借出', '现金', '', ''],
    ['收入', '借入', '', '', ''], ['支出', '还款', '现金', '', ''],
    ['', '收款', '', '', ''], ['收入', '收款', '现金', '', ''],
    ['收入', '报销款', '现金', '', ''], ['转账', '借入', '', '现金', '借出']
  ].map(([kind, source, from, to, purpose]) => ['2026-11-26', kind, '10', source, from, to, purpose])], ',', 0);
const flows = reviewed(loanTable);
assert.deepEqual(Array.from(flows.slice(0, 3), row => [row.type, row.transferPurpose, row.accountId, row.toAccountId, row.valid]),
  [['transfer', 'borrow', '', 'cash', true], ['transfer', 'lend', 'cash', '', true], ['transfer', 'borrow', '', 'cash', true]]);
assert.deepEqual(Array.from(flows.slice(3), row => row.valid), [false, false, false, false, true, false, false]);
assert.equal(flows[7].categoryReview.state, 'kept');
assert.equal(flows[7].valid, true);
assert.equal(flows[7].createCategory, true);
assert.ok(flows[9].issues.includes('IMPORT_FLOW_REVIEW'));
let deferSlide = false;
let finishSlide;
const slides = [];
Object.assign(route, {
  categoryChoices: new Map(),
  snapshot,
  importStage: ImportStage.Sources,
  importCommitDialog: {
    open: () => fileDialogEvents.push(['open', route.readingImportFile]),
    close: () => fileDialogEvents.push(['close', route.readingImportFile]),
  },
  xlsxSheets: [],
  selectedSheetIndex: () => 0,
  createMissingAccounts: false,
  createMissingCategories: false,
  previewRevision: 0,
  previewLines: new ImportPreviewDataSource(),
  platform: id => {
    const entry = entries.find(([, key]) => key === id);
    return entry && { csv: entry[3] === 'true', xlsx: entry[4] === 'true' };
  },
  getUIContext: () => ({
    getHostContext: () => ({ cacheDir: '/tmp/test' }),
    animateTo: (options, update) => {
      assert.equal(options.duration, 250);
      assert.equal(options.curve, 'ease-in-out');
      const from = route.leavingStage;
      assert.equal(from, route.importStage);
      const offsets = [ImportStage.Sources, ImportStage.Mapping, ImportStage.Preview];
      const before = offsets.map(stage => route.stageOffset(stage));
      update();
      slides.push({ from, to: route.importStage, before, after: offsets.map(stage => route.stageOffset(stage)) });
      if (deferSlide) { finishSlide = options.onFinish; } else { options.onFinish(); }
    },
  }),
  clearImport: () => { route.importMessage = ''; route.importError = false; route.importHeaders = []; route.loadedPlatform = ''; },
});
await route.choosePlatformFile('qianji');
assert.deepEqual(filters, []);
selected = ['file:///Alipay%20demo.CSV'];
await route.choosePlatformFile('alipay');
assert.equal(filters.at(-1), '.csv');
assert.equal(mergeModes.at(-1), undefined);
assert.deepEqual(reads.at(-1), ['csv', selected[0]]);
assert.deepEqual(fileDialogEvents, [['open', true], ['close', true]]);
assert.equal(route.readingImportFile, false);
assert.equal(route.importFileName, 'Alipay demo.CSV');
assert.equal(route.loadedPlatform, 'alipay');
assert.equal(route.showImportMapping, false);
assert.equal(route.importMessage, '');
assert.equal(lastPreviewOptions.includeExpensesInBudget, true);
const importedExpense = route.importPreview[0];
assert.equal(importedExpense.valid, true);
assert.equal(importedExpense.includeInBudget, true);
assert.equal(importedExpense.createCategory, true);
assert.equal(importedExpense.createAccount, true);
const card = route.projectedEntry(importedExpense);
assert.equal(card.note, '咖啡, 热');
assert.equal(card.account, '余额');
assert.equal(card.category, '餐饮');
assert.equal(card.minor, '1800');
assert.equal(route.projectedEntry({ ...importedExpense, transferFee: '0.00', amount: '150',
  fx: { currencyId: 'JPY', bookMinor: '700', grossMinor: '150', discountMinor: '0' } }).minor, '700');
selected = ['file:///WeChat.XLSX'];
documentAggregationSupported = true;
await route.choosePlatformFile('wechat');
assert.equal(filters.at(-1), '.csv,.xlsx');
assert.equal(mergeModes.at(-1), 3);
assert.deepEqual(reads.at(-1), ['xlsx', selected[0]]);
assert.equal(route.loadedPlatform, 'wechat');
assert.equal(route.showImportMapping, false);
assert.equal(route.importMessage, '');
assert.equal(route.xlsxSheetPath, 'sheet.xml');
selected = [];
await route.choosePlatformFile('miaomiao');
assert.equal(route.loadedPlatform, 'wechat');
assert.equal(fileDialogEvents.length, 4);
selected = ['file:///wrong.xlsx'];
await route.choosePlatformFile('alipay');
assert.equal(route.loadedPlatform, 'wechat');
assert.equal(route.importError, true);
assert.equal(route.importMessage, 'import_platform_file_format');
assert.equal(reads.length, 2);
selected = ['file:///unsupported.xls'];
await route.choosePlatformFile('generic');
assert.equal(reads.length, 2);
assert.equal(route.importBusy, false);
selected = ['file:///first.csv', 'file:///second.csv'];
await route.choosePlatformFile('generic');
assert.equal(route.genericImportMessage, 'import_platform_single_file');
assert.equal(route.loadedPlatform, 'wechat');
assert.equal(reads.length, 2);
selected = ['file:///Generic.XLSX'];
route.showGenericImport = true;
route.importStage = ImportStage.Sources;
slides.length = 0;
const previousPreviewCount = previewCount;
await route.choosePlatformFile('generic');
assert.equal(filters.at(-1), '.csv,.xlsx');
assert.deepEqual(reads.at(-1), ['xlsx', selected[0]]);
assert.equal(route.loadedPlatform, 'generic');
assert.equal(route.showGenericImport, false);
assert.equal(route.showImportMapping, true);
assert.equal(previewCount, previousPreviewCount);
route.importMapping.type = route.importMapping.amount;
route.confirmMapping();
assert.equal(route.showImportMapping, true);
route.importMapping.type = 4;
route.confirmMapping();
assert.equal(route.showImportMapping, false);
assert.equal(previewCount, previousPreviewCount + 1);
assert.equal(lastPreviewOptions.includeExpensesInBudget, false);
assert.equal(lastPreviewOptions.createMissingAccounts, false);
assert.equal(lastPreviewOptions.createMissingCategories, false);
assert.equal(route.importPreview[0].categoryId, 'other');
assert.equal(route.handleBack(), true);
assert.equal(route.showImportMapping, true);
deferSlide = true;
assert.equal(route.handleBack(), true);
assert.equal(route.leavingStage, ImportStage.Mapping);
assert.ok(route.importHeaders.length > 0);
assert.equal(route.handleBack(), true);
finishSlide();
await Promise.resolve();
assert.equal(route.importHeaders.length, 0);
assert.equal(route.leavingStage, undefined);
deferSlide = false;
selected = ['file:///Template.XLSX'];
route.showGenericImport = true;
await route.choosePlatformFile('generic');
assert.equal(route.showGenericImport, false);
assert.equal(route.showImportMapping, false);
assert.equal(previewCount, previousPreviewCount + 2);
assert.equal(route.importPreview[0].includeInBudget, true);
assert.equal(route.handleBack(), true);
await Promise.resolve();
assert.equal(route.importHeaders.length, 0);
assert.deepEqual(slides, [
  { from: ImportStage.Sources, to: ImportStage.Mapping, before: ['0%', '100%', '100%'], after: ['-25%', '0%', '100%'] },
  { from: ImportStage.Mapping, to: ImportStage.Preview, before: ['-25%', '0%', '100%'], after: ['-25%', '-25%', '0%'] },
  { from: ImportStage.Preview, to: ImportStage.Mapping, before: ['-25%', '-25%', '0%'], after: ['-25%', '0%', '100%'] },
  { from: ImportStage.Mapping, to: ImportStage.Sources, before: ['-25%', '0%', '100%'], after: ['0%', '100%', '100%'] },
  { from: ImportStage.Sources, to: ImportStage.Preview, before: ['0%', '100%', '100%'], after: ['-25%', '-25%', '0%'] },
  { from: ImportStage.Preview, to: ImportStage.Sources, before: ['-25%', '-25%', '0%'], after: ['0%', '100%', '100%'] },
]);
assert.doesNotMatch(page, /this\.scroller\.scrollTo|\.transition\(/);
console.log('PASS: import stages slide in both directions, and navigation keeps the outgoing data until the slide finishes.');
selected = ['file:///Miaomiao.csv'];
await route.choosePlatformFile('miaomiao');
assert.equal(route.loadedPlatform, 'miaomiao');
assert.equal(route.showImportMapping, false);
assert.equal(route.importMessage, '');
assert.equal(route.importPreview[0].categoryId, 'salary');
assert.equal(route.importPreview[0].accountId, 'cash');
assert.equal(route.importPreview[0].includeInBudget, false);
selected = ['file:///Incomplete.csv'];
const validPreviewCount = previewCount;
await route.choosePlatformFile('alipay');
assert.equal(route.importError, false);
assert.equal(route.importCommitFailure, 'import_platform_header_unrecognized');
assert.equal(route.readingImportFile, false);
assert.deepEqual(fileDialogEvents.at(-1), ['open', true]);
assert.equal(route.importHeaders.length, 0);
assert.equal(route.showImportMapping, false);
assert.equal(previewCount, validPreviewCount);
selected = ['file:///WeChat.XLSX'];
await route.choosePlatformFile('miaomiao');
assert.equal(route.importCommitFailure, 'import_platform_header_unrecognized');
assert.equal(previewCount, validPreviewCount);
selected = ['file:///SecondSheet.xlsx'];
await route.choosePlatformFile('wechat');
assert.equal(route.xlsxSheetPath, 'second.xml');
assert.equal(route.importCommitFailure, '');
assert.equal(previewCount, validPreviewCount + 1);
assert.deepEqual(fileDialogEvents.at(-1), ['close', true]);
assert.doesNotMatch(page, /this\.loadedPlatform !== 'generic' \|\| this\.showImportMapping/);
assert.match(page, /data-import-mapping-page/);
assert.match(page, /data-import-preview-page/);
assert.match(read('ets/pages/Index.ets'), /previewRow:[\s\S]+?this\.ledgerRow\(entry, LedgerKind\.All/);
const signedHeaders = '分类,时间,金额,账户,账本,货币,备注';
const signedRows = [
  '交通,2026.11.17 08:51:44,-3.50,花呗,旧账本,人民币,地铁',
  '交通,2026.11.17 08:51:41,-8.00,花呗,旧账本,人民币,通勤',
  '红包,2026.11.16 23:46:09,+21.00,微信零钱通,旧账本,CNY,设计',
  '新分类,2026.11.21 18:26:41,-12.80,新账户,旧账本,人民币,测试',
  '还款,2026.10.22 07:36:19,-200.00,邮储借记卡>邮储车贷 8/24,旧账本,人民币,',
  '借出,2026.07.31 14:39:32,-50.00,招商银行借记卡>不计入账户,旧账本,人民币,借出说明',
  '转账红包,2026.09.13 15:53:56,-32.00,,旧账本,人民币,备注',
  '学习,2026.10.20 20:56:23,-1200.00,外币卡,旧账本,日元,书',
  '学习,2026.10.20 20:56:23,-250.00,,旧账本,未知币种,书',
  '购物,2026.11.20 18:06:55,-4.00,花呗>中国银行>现金,旧账本,人民币,'
];
const signedTable = tableFromRows(parseCsvRows('说明\n' + signedHeaders + '\n' + signedRows.join('\n'), ','), ',', 1);
const signedSnapshot = {
  ...snapshot,
  categories: [...snapshot.categories, { id: 'transport', name: '交通', parentId: '', iconKey: 'other' },
    { id: 'metro', name: '地铁', parentId: 'transport', iconKey: 'other' }],
  incomeCategories: [...snapshot.incomeCategories, { id: 'red-packet', name: '红包', parentId: '', iconKey: 'other' }],
  accounts: [...snapshot.accounts,
    { id: 'huabei', name: '支付宝花呗', currencyId: 'CNY', kind: 'liability' },
    { id: 'wechat', name: '微信零钱', currencyId: 'CNY', kind: 'asset' },
    { id: 'postal-debit', name: '中国邮政储蓄银行借记卡', currencyId: 'CNY', kind: 'asset' },
    { id: 'cmb-debit', name: '招商银行借记卡', currencyId: 'CNY', kind: 'asset' },
    { id: 'foreign-cny', name: '外币卡', currencyId: 'CNY', kind: 'asset' },
    { id: 'foreign-jpy', name: '外币卡', currencyId: 'JPY', kind: 'asset' }]
};
assert.equal(detectHeaderRowIndex([['说明'], signedHeaders.split(',')], 'miaomiao'), 1);
route.snapshot = signedSnapshot;
route.loadedPlatform = 'miaomiao';
route.applyImportRows([['说明'], signedTable.headers, ...signedTable.rows], 1, ',');
assert.equal(route.importError, false);
const [metro, transport, packet, unknown, repayment, loanOut, empty, yen, badCurrency, badTransfer] = route.importPreview;
assert.ok([metro, transport, packet, unknown, repayment, loanOut, empty, yen].every(row => row.valid));
assert.equal(metro.categoryId, 'metro');
assert.equal(metro.accountId, 'huabei');
assert.equal(metro.date, '2026-11-17');
assert.equal(new Date(metro.occurredAtMs).getSeconds(), 44);
assert.equal(metro.note, '地铁');
assert.equal(metro.amount, '3.50');
assert.equal(metro.type, 'expense');
assert.equal(metro.includeInBudget, true);
assert.equal(transport.categoryId, 'transport');
assert.equal(packet.type, 'income');
assert.equal(packet.categoryId, 'red-packet');
assert.equal(packet.createAccount, true);
assert.equal(unknown.categoryName, '新分类');
assert.equal(unknown.createCategory, true);
assert.equal(unknown.createAccount, true);
assert.equal(repayment.type, 'transfer');
assert.equal(repayment.transferPurpose, 'loan_repayment');
assert.equal(repayment.accountId, 'postal-debit');
assert.equal(repayment.toAccountName, '邮储车贷');
assert.equal(repayment.createToAccount, true);
assert.equal(importedAccounts.matchImportedAccount(repayment.toAccountName).kind, 'liability');
assert.equal(loanOut.type, 'transfer');
assert.equal(loanOut.transferPurpose, 'lend');
assert.equal(loanOut.includeInBudget, false);
assert.equal(loanOut.accountId, 'cmb-debit');
assert.equal(loanOut.createToAccount, false);
assert.equal(empty.type, 'expense');
assert.equal(empty.accountId, '');
assert.equal(empty.createAccount, false);
assert.equal(yen.currencyId, 'JPY');
assert.equal(yen.amount, '1200');
assert.equal(yen.accountId, 'foreign-jpy');
assert.equal(route.projectedEntry(yen).minor, '1200');
assert.match(badCurrency.issues.join(), /货币不受支持/);
assert.equal(badCurrency.valid, false);
assert.equal(badTransfer.valid, false);
// Legacy income names fall back to renamed preset categories only when the exact name is absent.
const presetSnapshot = {
  ...snapshot,
  incomeCategories: [
    { id: 'income-salary', name: '工资', parentId: '', iconKey: 'icon00137' },
    { id: 'income-sidejob', name: '兼职外快', parentId: '', iconKey: 'icon00048' },
    { id: 'income-investment', name: '理财收益', parentId: '', iconKey: 'icon00334' },
    { id: 'income-gift', name: '收红包', parentId: '', iconKey: 'icon00281' },
    { id: 'income-gift-cash', name: '收礼金', parentId: 'income-gift', iconKey: 'icon00403' }]
};
const aliasRows = parseCsvRows(signedHeaders + '\n' + [
  '红包,2026.11.16 23:46:09,21.00,微信零钱,账本,人民币,',
  '礼金,2026.11.16 23:46:09,500.00,微信零钱,账本,人民币,',
  '兼职,2026.11.16 23:46:09,300.00,微信零钱,账本,人民币,',
  '理财,2026.11.16 23:46:09,88.00,微信零钱,账本,人民币,'
].join('\n'), ',');
const [aliasPacket, aliasCash, aliasSidejob, aliasInvest] =
  previewCsv(tableFromRows(aliasRows, ',', 0), detectCsvMapping(signedTable.headers, 'miaomiao'), presetSnapshot,
    { platform: 'miaomiao', createMissingCategories: true, createMissingAccounts: true, existingIds: [] });
assert.equal(aliasPacket.categoryId, 'income-gift');
assert.equal(aliasCash.categoryId, 'income-gift-cash');
assert.equal(aliasSidejob.categoryId, 'income-sidejob');
assert.equal(aliasInvest.categoryId, 'income-investment');
assert.equal(aliasPacket.createCategory, false);
// Preset expense aliases resolve to seed names; exact names still win over aliases and traditional variants match.
const expenseAliasSnapshot = {
  ...snapshot,
  categories: [
    { id: 'cat-food', name: '餐饮', parentId: '', iconKey: 'food' },
    { id: 'cat-coffee', name: '咖啡奶茶', parentId: 'cat-food', iconKey: 'icon00095' },
    { id: 'cat-taxi', name: '打车', parentId: 'cat-transport', iconKey: 'icon00222' },
    { id: 'cat-transport', name: '交通', parentId: '', iconKey: 'transport' },
    { id: 'cat-metro', name: '地铁', parentId: 'cat-transport', iconKey: 'icon00110' },
    { id: 'cat-shopping', name: '购物', parentId: '', iconKey: 'other' },
    { id: 'cat-household', name: '日用清洁', parentId: 'cat-home', iconKey: 'icon00389' },
    { id: 'cat-home', name: '生活', parentId: '', iconKey: 'home' }
  ]
};
const expenseAliasRows = parseCsvRows(signedHeaders + '\n' + [
  '奶茶,2026.11.16 23:46:09,-15.00,现金,账本,人民币,',
  '地铁,2026.11.16 23:46:09,-4.00,现金,账本,人民币,',
  '出租车,2026.11.16 23:46:09,-32.00,现金,账本,人民币,',
  '购物,2026.11.16 23:46:09,-99.00,现金,账本,人民币,'
].join('\n'), ',');
const [aliasMilkTea, aliasMetro, aliasTaxi, exactShopping] =
  previewCsv(tableFromRows(expenseAliasRows, ',', 0), detectCsvMapping(signedTable.headers, 'miaomiao'), expenseAliasSnapshot,
    { platform: 'miaomiao', createMissingCategories: false, createMissingAccounts: true, existingIds: [] });
assert.equal(aliasMilkTea.categoryId, 'cat-coffee');
assert.equal(aliasMetro.categoryId, 'cat-metro');
assert.equal(aliasTaxi.categoryId, 'cat-taxi');
assert.equal(exactShopping.categoryId, 'cat-shopping', 'user-created exact category wins before aliases');
// 繁体分类名整名直配
const traditionalRows = parseCsvRows(signedHeaders + '\n' + [
  '地鐵,2026.11.16 23:46:09,-4.00,现金,账本,人民币,',
  '打車,2026.11.16 23:46:09,-32.00,现金,账本,人民币,'
].join('\n'), ',');
const [tradMetro, tradTaxi] =
  previewCsv(tableFromRows(traditionalRows, ',', 0), detectCsvMapping(signedTable.headers, 'miaomiao'), expenseAliasSnapshot,
    { platform: 'miaomiao', createMissingCategories: false, createMissingAccounts: true, existingIds: [] });
assert.equal(tradMetro.categoryId, 'cat-metro');
assert.equal(tradTaxi.categoryId, 'cat-taxi');
const externalRows = parseCsvRows(signedHeaders + '\n' + [
  '借入,2026.11.22 08:35:10,500.00,不计入账户>现金,账本,人民币,',
  '还款,2026.11.22 08:35:10,-50.00,现金>不计入账户,账本,人民币,',
  '收款,2026.11.22 08:35:10,50.00,不计入账户>现金,账本,人民币,',
  '还款,2026.11.22 08:35:10,-46.00,现金>抖音放心借月付,账本,人民币,',
  '充值,2026.11.22 08:35:10,-20.00,现金>不计入账户,账本,人民币,',
  '提现,2026.11.22 08:35:10,30.00,不计入账户>现金,账本,人民币,',
  '转账,2026.11.22 08:35:10,-15.00,现金>不计入账户,账本,人民币,'
].join('\n'), ',');
const externalTable = tableFromRows(externalRows, ',', 0);
const externalMapping = detectCsvMapping(externalTable.headers, 'miaomiao');
const externalOptions = { platform: 'miaomiao', createMissingCategories: true, createMissingAccounts: true, existingIds: [] };
const [borrow, partialRepayment, incomeReceipt, debtCredit, topup, withdrawal, incompleteRegular] =
  previewCsv(externalTable, externalMapping, signedSnapshot, externalOptions);
assert.equal(borrow.transferPurpose, 'borrow');
assert.equal(borrow.accountId, '');
assert.equal(borrow.toAccountId, 'cash');
assert.equal(borrow.valid, true);
assert.equal(partialRepayment.transferPurpose, 'loan_repayment');
assert.equal(partialRepayment.valid, true);
assert.equal(topup.transferPurpose, 'topup');
assert.equal(topup.valid, true);
assert.equal(withdrawal.transferPurpose, 'withdrawal');
assert.equal(withdrawal.valid, true);
assert.equal(incompleteRegular.valid, false);
const doubleMinusTable = tableFromRows(parseCsvRows(signedHeaders + '\n' + [
  '还款,2024.12.24 10:19:06,--3121.54,招商银行借记卡>九江银行信用卡,账本,人民币,',
  '还款,2024.12.23 19:38:07,--1000.91,招商银行借记卡>招商银行信用卡,账本,人民币,',
  '还款,2024.12.23 19:38:07,---1000.91,招商银行借记卡>招商银行信用卡,账本,人民币,',
  '还款,2024.12.23 19:38:07,−-1000.91,招商银行借记卡>招商银行信用卡,账本,人民币,',
  '餐饮,2024.12.23 19:38:07,--127,现金,账本,人民币,',
  '余额调整为,2024.12.23 19:38:07,--20.00,现金,账本,人民币,',
  '余额调整为,2024.12.23 19:38:07,20.00,现金,账本,人民币,测试备注',
  '余额调整为,2024.12.23 19:38:07,0,,账本,人民币,'
].join('\n'), ','), ',', 0);
const [doubleMinusRepayment, secondDoubleMinus, tripleMinus, mixedMinus, doubleMinusExpense, negativeBalance, positiveBalance, noBalanceAccount] =
  previewCsv(doubleMinusTable, externalMapping, signedSnapshot, { ...externalOptions, includeExpensesInBudget: true });
for (const [row, expected] of [[doubleMinusRepayment, '3121.54'], [secondDoubleMinus, '1000.91'], [mixedMinus, '1000.91']]) {
  assert.equal(row.valid, true);
  assert.equal(row.selected, true);
  assert.equal(row.type, 'transfer');
  assert.equal(row.transferPurpose, 'credit_repayment');
  assert.equal(row.amount, expected);
  assert.equal(row.transferCoupon, '0.00');
  assert.equal(row.includeInBudget, false);
  assert.equal(row.accountId, 'cmb-debit');
}
assert.equal(doubleMinusRepayment.raw[2], '--3121.54');
assert.equal(tripleMinus.valid, false);
assert.deepEqual(Array.from(tripleMinus.issues), ['金额无效']);
assert.equal(doubleMinusExpense.valid, true);
assert.equal(doubleMinusExpense.type, 'expense');
assert.equal(doubleMinusExpense.amount, '127.00');
assert.equal(doubleMinusExpense.raw[2], '--127');
assert.equal(doubleMinusExpense.includeInBudget, true);
for (const row of [negativeBalance, positiveBalance]) {
  assert.equal(row.valid, true);
  assert.equal(row.selected, true);
  assert.equal(row.type, 'balance_snapshot');
  assert.equal(row.accountId, 'cash');
  assert.equal(row.includeInBudget, false);
  assert.equal(row.createCategory, false);
}
assert.equal(negativeBalance.amount, '-20.00');
assert.equal(negativeBalance.balanceSnapshotRawAmount, '--20.00');
assert.equal(positiveBalance.amount, '20.00');
assert.equal(noBalanceAccount.amount, '0.00');
assert.equal(noBalanceAccount.valid, false);
const overrideOptions = { ...externalOptions, fileSha256: 'same-file', sheetName: 'Sheet 1',
  receiptAccountChoices: [{ rowNumber: noBalanceAccount.rowNumber, accountId: 'cmb-debit' }] };
const overridden = previewCsv(doubleMinusTable, externalMapping, signedSnapshot, overrideOptions).at(-1);
assert.equal(overridden.selected, true);
assert.equal(overridden.accountId, 'cmb-debit');
assert.equal(overridden.sourceId, balanceSnapshotImportId('same-file', 'Sheet 1', overridden.rowNumber));
const previouslyImported = previewCsv(doubleMinusTable, externalMapping, signedSnapshot, {
  ...overrideOptions, existingIds: [overridden.sourceId]
}).at(-1);
assert.equal(previouslyImported.valid, false);
assert.deepEqual(Array.from(previouslyImported.issues), ['历史余额记录已导入']);
assert.equal(incomeReceipt.type, 'income');
assert.equal(incomeReceipt.accountId, 'cash');
assert.equal(incomeReceipt.selected, true);
assert.equal(debtCredit.transferPurpose, 'credit_repayment');
assert.equal(debtCredit.toAccountName, '抖音月付');
assert.equal(debtCredit.selected, true);
assert.equal(importedAccounts.matchImportedAccount(debtCredit.toAccountName).accountType, 'douyin_credit');
const receiptText = signedHeaders + '\n' + [
  '收款,2024.11.09 02:00:06,227,支付宝余额余利宝>不计入账户,账本,人民币,测试',
  '收款,2024.11.09 00:29:28,12,不计入账户>现金,账本,人民币,测试'
].join('\n');
const receiptRows = parseCsvRows(receiptText, ',');
const receiptTable = tableFromRows(receiptRows, ',', 0);
const defaultReceipts = previewCsv(receiptTable, externalMapping, signedSnapshot, externalOptions);
assert.equal(defaultReceipts[0].type, 'income');
assert.equal(defaultReceipts[0].receiptAccountCurrencyId, 'CNY');
assert.equal(defaultReceipts[0].receiptSourceColumn, 0);
assert.equal(defaultReceipts[0].accountName, '支付宝余额余利宝');
assert.equal(defaultReceipts[0].createAccount, true);
assert.equal(importedAccounts.matchImportedAccount(defaultReceipts[0].accountName).accountType, 'alipay');
assert.equal(defaultReceipts[0].valid, true);
assert.equal(defaultReceipts[1].receiptSourceColumn, 1);
assert.equal(defaultReceipts[1].accountId, 'cash');
Object.assign(route, { snapshot: signedSnapshot, loadedPlatform: 'miaomiao', receiptAccountChoices: [], receiptRowNumber: 2 });
route.applyImportRows(receiptRows, 0, ',');
assert.deepEqual(Array.from(route.receiptSourceAccountOptions()), ['支付宝余额余利宝', '不计入账户']);
assert.ok(route.receiptAccounts().every(account => account.currencyId === 'CNY'));
route.selectReceiptAccount('foreign-jpy');
assert.equal(route.receiptAccountChoices.length, 0);
route.selectReceiptAccount('cash');
assert.equal(route.importPreview[0].accountId, 'cash');
assert.equal(route.importPreview[0].receiptSourceColumn, undefined);
route.selectReceiptSourceAccount(1);
assert.equal(route.importPreview[0].accountId, '');
assert.equal(route.importPreview[0].receiptSourceColumn, 1);
assert.equal(route.importPreview[0].createAccount, false);
assert.equal(route.importPreview[0].valid, true);
route.selectReceiptSourceAccount(0);
assert.equal(route.importPreview[0].accountName, '支付宝余额余利宝');
assert.equal(route.importPreview[0].raw[3], '支付宝余额余利宝>不计入账户');
assert.equal(route.importPreview[0].amount, '227.00');
route.receiptRowNumber = 3;
assert.deepEqual(Array.from(route.receiptSourceAccountOptions()), ['不计入账户', '现金']);
route.selectReceiptAccount('cmb-debit');
assert.equal(route.importPreview[1].accountId, 'cmb-debit');
assert.equal(route.importPreview[0].accountName, '支付宝余额余利宝');
console.log('PASS: receipts default to income, offer source accounts and existing accounts, and identify platform account types.');

for (const amountText of ['3121.54', '-3121.54', '--3121.54']) {
  const rawRows = parseCsvRows(signedHeaders + `\n还款,2024.12.24 10:19:06,"${amountText}",现金>招商银行信用卡,账本,人民币,`, ',');
  const normalized = previewCsv(tableFromRows(rawRows, ',', 0), externalMapping, signedSnapshot, externalOptions)[0];
  assert.equal(normalized.valid, true);
  assert.equal(normalized.amount, '3121.54');
  assert.equal(normalized.raw[2], amountText);
  Object.assign(route, { importRawRows: rawRows, importHeaderIndex: 0 });
  assert.equal(route.sourceCells(normalized)[2].value, amountText);
}
const transferHeader = '日期,类型,金额,账户,转入账户,转账用途';
const exportedTable = tableFromRows(parseCsvRows(transferHeader + '\n2026-11-22,转账,50.00,现金,不计入账户,借出', ','), ',', 0);
const roundTrip = previewCsv(exportedTable, detectCsvMapping(exportedTable.headers), signedSnapshot, {
  createMissingCategories: false, createMissingAccounts: false, existingIds: []
})[0];
assert.equal(roundTrip.valid, true);
assert.equal(roundTrip.transferPurpose, 'lend');
assert.equal(roundTrip.toAccountId, '');

// LedgerWorkspace forwards imports to LedgerImportStore, which reads the active book through its LedgerScope.
const workspace = read('ets/data/rdb/LedgerImportStore.ets');
const importBatchMethod = workspace.slice(workspace.indexOf('  async importCsvBatch('), workspace.indexOf('  async existingImportIds()'));
const posted = [];
const rates = [];
const fxSnapshots = [];
let nextId = 0;
const posting = {
  balanceSnapshotImportId,
  exports: {},
  Money: moneyModule.Money,
  currencyUnit: currencies.currencyUnit,
  ExchangeRate: loadDomain(new URL('ets/core/money/ExchangeRate.ets', src)).ExchangeRate,
  OfficialExchangeRates: { quote: async (from, to, date) => {
    rates.push([from, to, date]);
    return { rate: '0.05', date, source: 'manual' };
  } },
  util: { generateRandomUUID: () => 'fixture-' + ++nextId },
  validateLedgerLocation: location => location,
  validTransferAccounts: transferDomain.validTransferAccounts,
  RdbFxSnapshots: { insert: (_db, id, from, to) => fxSnapshots.push([id, from.minor, to.minor]) },
  relationalStore: { RdbPredicates: class { equalTo() { return this; } } },
};
vm.runInNewContext(transpile(`export class Workspace { ${importBatchMethod} }`), posting);
const store = new posting.exports.Workspace();
const db = {
  insert: (table, value) => { posted.push([table, value]); },
  querySql: sql => ({
    goToFirstRow: () => sql.startsWith('SELECT kind FROM categories'),
    getString: () => 'expense',
    close() {},
  }),
  executeSql() {},
  update: () => 1,
};
let bookCurrency = currencies.currencyUnit('CNY');
const scopeFor = session => ({ session, bookId: () => 'target-book', bookCurrency: () => bookCurrency,
  activeBookFromMeta: () => 'target-book', adoptActiveBook: async () => 'target-book', readBookSettings() {} });
Object.assign(store, {
  scope: scopeFor({ write: callback => callback(db) }),
  validateCsvAccount() {},
  ensureCsvCategory: (_db, _book, _type, name) => 'created-' + name,
  ensureCsvAccount: (_db, name, currency) => 'created-' + currency + '-' + name,
});
assert.equal(await store.importCsvBatch('test.csv', 'test-sha', [metro, repayment, yen], ','), 3);
const transactions = posted.filter(([table]) => table === 'transactions').map(([, row]) => row);
assert.ok(transactions.every(row => row.book_id === 'target-book'));
assert.equal(transactions[0].category_id, 'metro');
assert.equal(new Date(transactions[0].occurred_at_ms).getSeconds(), 44);
assert.equal(transactions[0].include_in_budget, 1);
const transfer = posted.find(([table]) => table === 'fx_transfer_details')[1];
assert.equal(transfer.from_account_id, 'postal-debit');
assert.equal(transfer.to_account_id, 'created-CNY-邮储车贷');
assert.equal(transfer.purpose, 'loan_repayment');
assert.equal(transactions[2].currency_id, 'JPY');
assert.equal(transactions[2].paid_minor, 1200);
assert.equal(transactions[2].book_minor, 6000);
assert.deepEqual(rates, [['JPY', 'CNY', '2026-10-20']]);
assert.deepEqual(fxSnapshots, [[transactions[2].id, 1200n, 6000n]]);
posted.length = 0;
bookCurrency = currencies.currencyUnit('JPY');
assert.equal(await store.importCsvBatch('test.csv', 'test-sha', [yen], ','), 1);
assert.equal(rates.length, 1);
assert.equal(posted.find(([table]) => table === 'transactions')[1].book_minor, 1200);
posted.length = 0;
bookCurrency = currencies.currencyUnit('CNY');
assert.equal(await store.importCsvBatch('test.csv', 'test-sha', [borrow, loanOut], ','), 2);
const partialDetails = posted.filter(([table]) => table === 'fx_transfer_details').map(([, row]) => row);
assert.equal(partialDetails[0].from_account_id, null);
assert.equal(partialDetails[1].to_account_id, null);
assert.deepEqual(posted.filter(([table]) => table === 'account_movements').map(([, row]) => row.leg),
  ['transfer_in', 'transfer_out']);
assert.equal(posted.find(([table]) => table === 'transactions')[1].include_in_assets, 1);
posted.length = 0;
assert.equal(await store.importCsvBatch('repayment.csv', 'repayment-sha', [doubleMinusRepayment, secondDoubleMinus], ','), 2);
assert.deepEqual(posted.filter(([table]) => table === 'fx_transfer_details').map(([, row]) => row.principal_minor), [312154, 100091]);
assert.deepEqual(posted.filter(([table]) => table === 'account_movements').map(([, row]) => row.delta_minor),
  [-312154, 312154, -100091, 100091]);
console.log('PASS: duplicate-minus Miaomiao repayments preserve source values and post exact principal without a coupon.');
posted.length = 0;
assert.equal(await store.importCsvBatch('balances.csv', 'balances-sha', [negativeBalance, positiveBalance, overridden], ','), 3);
assert.deepEqual(posted.filter(([table]) => table === 'imported_balance_snapshots').map(([, row]) =>
  [row.after_minor, row.raw_amount, row.account_id]), [[-2000, '--20.00', 'cash'], [2000, '20.00', 'cash'], [0, '0', 'cmb-debit']]);
assert.equal(posted.some(([table]) => ['transactions', 'account_movements', 'balance_adjustments'].includes(table)), false);
console.log('PASS: imported balance history preserves signed balances, raw values, selected accounts, and bypasses live balances.');

const balancePolicies = [];
const dialogEvents = [];
route.importCommitDialog = {
  open: () => dialogEvents.push(['open', route.importCompleted, route.importTotal]),
  close: () => dialogEvents.push(['close', route.importCompleted, route.importTotal]),
};
route.xlsxSheets = [];
route.selectedSheetIndex = () => 0;
route.importSourceLabel = () => route.loadedPlatform;
route.importText = '';
route.onImported = async () => {};
route.load = async () => {};
route.refreshImportHistory = async () => {};
route.workspace = { importCsvBatch: async (_name, _sha, _rows, _delimiter, apply, _progress, metadata) => {
  balancePolicies.push([apply, JSON.parse(metadata.profileSnapshot).includeExpensesInBudget]);
  _progress(1, 1);
  return 1;
}};
for (const [loadedPlatform, needsManualMapping] of [
  ['miaomiao', false], ['alipay', false], ['wechat', false], ['generic', false], ['generic', true]
]) {
  Object.assign(route, { loadedPlatform, needsManualMapping, showImportMapping: false,
    importApplyBalance: true, importPreview: [metro],
    importHeaders: examples.find(item => item.source === loadedPlatform).headers.split(','),
    importMapping: detectCsvMapping(examples.find(item => item.source === loadedPlatform).headers.split(','), loadedPlatform) });
  await route.confirmImportCsv();
  assert.equal(route.importError, false);
  assert.equal(route.importMessage, '');
  assert.equal(route.importResultSummary, 'import_result_done');
  assert.equal(route.importResultBalance, needsManualMapping ? 'import_33' : 'import_34');
}
assert.deepEqual(balancePolicies, [[false, true], [false, true], [false, true], [false, true], [true, false]]);
assert.deepEqual(dialogEvents, Array.from({ length: 5 }, () => [['open', 0, 1], ['close', 1, 1]]).flat());
pickerContext.Diag.error = () => {};
route.importPreview = [metro];
route.workspace.importCsvBatch = async () => { throw new Error('CSV_ACCOUNT_INVALID'); };
await route.confirmImportCsv();
assert.equal(route.importCommitFailure, 'import_36');
assert.equal(route.importError, false);
assert.equal(route.importBusy, false);
assert.equal(route.importPreview[0], metro);
assert.deepEqual(dialogEvents.at(-1), ['open', 0, 1]);
route.workspace.importCsvBatch = async () => 1;
route.onImported = async () => { throw new Error('REFRESH_FAILED'); };
await route.confirmImportCsv();
assert.equal(route.importCommitFailure, '');
assert.equal(route.importBusy, false);
assert.equal(dialogEvents.at(-1)[0], 'close');
const previewActions = page.slice(page.indexOf('  private previewActions()'), page.indexOf('  private previewContent('));
assert.doesNotMatch(previewActions, /Progress\(|importCommitFailure/);
console.log('PASS: progress and commit failures use the modal; a post-commit refresh failure never reports a rollback.');
const exportCode = read('ets/data/exchange/LedgerCsvExport.ets');
const { ledgerExportValue } = evaluateModule(exportCode, {
  '../../core/money/CurrencyUnit': currencyUnitModule,
  '../../core/money/Money': moneyModule,
  '../../core/money/Currencies': currencies,
  '../../domain/model/TransferRecord': transferDomain,
  '../../domain/model/ExpenseRecord': expenseDomain,
});
const exportedBorrow = { transfer: true, transferPurpose: 'borrow', account: '', toAccount: '现金',
  grossMinor: '1000', minor: '1200' };
assert.equal(ledgerExportValue(exportedBorrow, 'account'), '不计入账户');
assert.equal(ledgerExportValue(exportedBorrow, 'transferPurpose'), '借入');
assert.equal(ledgerExportValue(exportedBorrow, 'paid'), '10.00');
assert.equal(transferDomain.validTransferAccounts('transfer', '', 'cash'), false);
assert.equal(transferDomain.validTransferAccounts('borrow', '', 'cash'), true);
assert.equal(transferDomain.validTransferAccounts('borrow', 'cash', ''), false);
assert.equal(transferDomain.validTransferAccounts('loan_repayment', '', ''), false);
const command = {
  id: 'test-transfer', bookId: 'test-book', fromAccountId: '', toAccountId: 'cash', purpose: 'borrow',
  amount: moneyModule.Money.parse('10.00', currencies.currencyUnit('CNY')), includeInAssets: true,
  note: '', occurredAtMs: Date.UTC(2026, 10, 22, 4), localDate: '2026-11-22',
  timezone: 'Asia/Shanghai', offsetMinutes: 480,
};
assert.equal(new transferDomain.TransferRecord(command).command.fromAccountId, '');
assert.throws(() => new transferDomain.TransferRecord({ ...command, purpose: 'transfer' }), /INVALID_TRANSFER_ACCOUNTS/);
assert.throws(() => new transferDomain.TransferRecord({ ...command, purpose: 'loan_repayment',
  fromAccountId: 'cash', toAccountId: '', coupon: command.amount }), /INVALID_TRANSFER_EXTRAS/);
const longPreview = Array.from({ length: 1749 }, (_, index) => ({
  ...metro, rowNumber: index + 2, duplicate: index === 70, valid: index !== 1748
}));
let reloads = 0;
const listener = { onDataReloaded: () => { reloads++; } };
route.previewLines.registerDataChangeListener(listener);
route.previewLines.registerDataChangeListener(listener);
Object.assign(route, { importPreview: longPreview, importPreviewMode: 0 });
route.syncPreviewLines();
assert.equal(route.previewLines.totalCount(), 20);
assert.equal(route.remainingPreviewCount, 1729);
assert.equal(route.previewLines.getData(0).startsDay, true);
assert.equal(route.previewLines.getData(1).startsDay, false);
route.showRemainingPreviewRows();
assert.equal(route.previewLines.totalCount(), 1749);
assert.equal(route.remainingPreviewCount, 0);
assert.equal(route.previewLines.getData(1748).row.rowNumber, 1750);
route.selectPreviewMode(1);
assert.equal(route.previewLines.totalCount(), 1);
assert.equal(route.remainingPreviewCount, 0);
assert.equal(route.previewLines.getData(0).row.rowNumber, 72);
route.selectPreviewMode(2);
assert.equal(route.previewLines.totalCount(), 1);
assert.equal(route.previewLines.getData(0).row.rowNumber, 1750);
route.selectPreviewMode(0);
assert.equal(route.previewLines.totalCount(), 20);
assert.equal(route.remainingPreviewCount, 1729);
route.previewLines.unregisterDataChangeListener(listener);
route.previewLines.replace([]);
assert.equal(reloads, 5);
assert.doesNotMatch(page, /importPreviewLimit|import_preview_rows_read/);
const previewLayout = page.slice(page.indexOf('  private previewContent('), page.indexOf('  private stagePage('));
assert.match(previewLayout, /LazyForEach\(this\.previewLines/);
assert.match(previewLayout, /data-import-more-preview[\s\S]+?this\.showRemainingPreviewRows\(\)/);
assert.match(previewLayout, /\.layoutWeight\(1\)[\s\S]+?this\.previewActions\(\)/);
console.log('PASS: one-tap expansion from 20 to 1,749 rows, active filters, and fixed preview actions.');

const stageNavigation = page.slice(page.indexOf('  private stagePage('), page.indexOf('  private stageLayer('));
const stageContainers = page.slice(page.indexOf('  private stageLayer('));
assert.match(stageNavigation, /enableComponentSafeArea: true/);
assert.match(stageNavigation, /\.expandSafeArea\(\[SafeAreaType\.SYSTEM\], \[SafeAreaEdge\.TOP, SafeAreaEdge\.BOTTOM\]\)/);
assert.doesNotMatch(stageNavigation, /\.translate\(/);
assert.match(stageContainers, /\.translate\(\{ x: this\.stageOffset\(stage\) \}\)/);
assert.doesNotMatch(stageContainers, /ignoreLayoutSafeArea|expandSafeArea|\.clip\(true\)/);

Object.assign(route, { importHeaderIndex: 1,
  importRawRows: [['说明'], ['分类', '时间', '金额', '账户', '货币', '备注', '']] });
const rawNote = '  第一行\n第二行，含逗号  ';
const cells = route.sourceCells({ raw: ['还款', '2024.12.06 20:02:52', '-46.0', '信用卡>还款账户', '人民币', rawNote, '', '额外字段'] });
assert.deepEqual(Array.from(cells, cell => [cell.column, cell.header, cell.value]), [
  [0, '分类', '还款'], [1, '时间', '2024.12.06 20:02:52'], [2, '金额', '-46.0'],
  [3, '账户', '信用卡>还款账户'], [4, '货币', '人民币'], [5, '备注', rawNote], [6, '#7', ''], [7, '#8', '额外字段']
]);
assert.equal(route.sourceCells({ raw: ['还款'] }).at(-1).value, '');
assert.match(page, /ForEach\(this\.sourceCells\(row\)/);
assert.doesNotMatch(page, /import_raw_preview/);
console.log('PASS: issue rows show original headers, unmapped columns, and unmodified cell text.');

console.log('PASS: signed Miaomiao export, subcategory and safe account matching, transfers, and source currency.');

console.log('PASS: file routing, mapping back navigation, direct import defaults, and homepage card data.');

const xlsx = read('ets/data/exchange/LedgerXlsxExport.ets');
const escapeXml = xlsx.slice(xlsx.indexOf('function xml('), xlsx.indexOf('function decimal('));
const templateXml = xlsx.slice(xlsx.indexOf('export function importTemplateWorksheetXml('), xlsx.indexOf('const CONTENT_TYPES'));
const workbookContext = { exports: {} };
vm.runInNewContext(ts.transpileModule(escapeXml + templateXml, {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText, workbookContext);
const xml = workbookContext.exports.importTemplateWorksheetXml(['Date', 'Type', 'Amount', 'A & B', 'Account', 'Note']);
assert.equal([...xml.matchAll(/<row /g)].length, 1);
assert.equal([...xml.matchAll(/<c r="/g)].length, 6);
assert.ok(xml.includes('A &amp; B'));
console.log('PASS: localized template headers, mapping guard, direct preview and worksheet XML.');

const xlsxReader = read('ets/data/exchange/LedgerXlsxImport.ets');
let xlsxExtractions = 0;
const workbookReaderContext = {
  exports: {},
  extractXlsx: async () => {
    xlsxExtractions++;
    return [{ path: 'instructions' }, { path: 'transactions' }];
  },
  sharedStrings: () => [],
  sheetInfo: files => files,
  worksheet: (_files, _shared, path, allowEmpty) => {
    assert.equal(allowEmpty, true);
    return path === 'instructions' ? [] : [examples[1].headers.split(',')];
  },
};
vm.runInNewContext(transpile(xlsxReader.slice(xlsxReader.indexOf('interface XlsxImportSelection'))), workbookReaderContext);
const selectedSheet = await workbookReaderContext.exports.readXlsxImport('fixture.xlsx', '/tmp', true,
  rows => detectHeaderRowIndex(rows, 'wechat'));
assert.equal(selectedSheet.sheetPath, 'transactions');
assert.equal(selectedSheet.headerIndex, 0);
assert.equal(xlsxExtractions, 1);
console.log('PASS: platform XLSX scan skips a blank instruction sheet without extracting the workbook again.');


// Run the production writer against the full SQLite schema, including batch triggers.
const sqlite = new DatabaseSync(':memory:');
const insertRow = (table, values) => {
  const columns = Object.keys(values);
  sqlite.prepare(`INSERT INTO ${table} (${columns.join(',')}) VALUES (${columns.map(() => '?').join(',')})`)
    .run(...Object.values(values).map(value => value ?? null));
};
sqlite.exec(readFileSync(new URL('../docs/database/schema.sql', import.meta.url), 'utf8'));
insertRow('currencies', { id: 'CNY', code: 'CNY', name: 'CNY', symbol: '¥', minor_unit: 2,
  valid_from: '2000-01-01', source_version: 'fixture' });
insertRow('books', { id: 'target-book', name: 'Fixture', base_currency_id: 'CNY', timezone: 'Asia/Shanghai',
  created_at_ms: 1, updated_at_ms: 1 });

const sqliteAdapter = {
  insert(table, values) {
    insertRow(table, { ...values });
  },
  querySql(sql, args = []) {
    const query = sqlite.prepare(sql);
    query.setReturnArrays(true);
    const values = query.all(...args);
    let row = -1;
    return { goToFirstRow() { row = 0; return values.length > 0; }, goToNextRow() { return ++row < values.length; },
      getString: index => String(values[row][index]), getLong: index => Number(values[row][index]),
      isColumnNull: index => values[row][index] === null, close() {} };
  },
  executeSql: (sql, args) => sqlite.prepare(sql).run(...args),
  delete(predicate) {
    return sqlite.prepare(`DELETE FROM ${predicate.table} WHERE ${predicate.conditions.map(([key]) => key + '=?').join(' AND ')}`)
      .run(...predicate.conditions.map(([, value]) => value)).changes;
  },
  update(values, predicate) {
    return sqlite.prepare(`UPDATE ${predicate.table} SET ${Object.keys(values).map(key => key + '=?').join(',')}
      WHERE ${predicate.conditions.map(([key]) => key + '=?').join(' AND ')}`)
      .run(...Object.values(values), ...predicate.conditions.map(([, value]) => value)).changes;
  },
};
posting.relationalStore.RdbPredicates = class {
  conditions = [];
  constructor(table) { this.table = table; }
  equalTo(key, value) { this.conditions.push([key, value]); return this; }
};
posting.matchImportedAccount = importedAccounts.matchImportedAccount;
posting.Diag = { error() {} };
const writerHelpers = workspace.slice(workspace.indexOf('  private async ensureCsvCategory('),
  workspace.lastIndexOf('\n}'));
const profileMethods = workspace.slice(workspace.indexOf('  async importProfiles('), workspace.indexOf('  async recentImportBatches('));
const normalizeMapping = workspace.slice(workspace.indexOf('  private normalizeImportMapping('),
  workspace.indexOf('  private async ensureCsvCategory('));
vm.runInNewContext(transpile(`export class SqliteWorkspace { ${importBatchMethod} ${profileMethods} ${normalizeMapping} ${writerHelpers} }`), posting);
const sqliteStore = Object.assign(new posting.exports.SqliteWorkspace(), {
  scope: scopeFor({ read: callback => callback(sqliteAdapter), async write(callback) {
    sqlite.exec('BEGIN');
    try {
      const result = await callback(sqliteAdapter);
      sqlite.exec('COMMIT');
      return result;
    } catch (error) {
      sqlite.exec('ROLLBACK');
      throw error;
    }
  } }),
});
const fixtureCsv = process.env.XQ_MIAOMIAO_FIXTURE ?
  readFileSync(process.env.XQ_MIAOMIAO_FIXTURE, 'utf8') :
  signedHeaders + '\n交通,2024.12.31 12:00:00,--12,现金,账本,人民币,公交' +
    '\n余额调整为,2024.12.31 13:00:00,--200,现金,账本,人民币,';
const fixtureRows = parseCsvRows(fixtureCsv, ',');
const fixtureTable = tableFromRows(fixtureRows, ',', detectHeaderRowIndex(fixtureRows, 'miaomiao'));
const preview = previewCsv(fixtureTable, detectCsvMapping(fixtureTable.headers, 'miaomiao'),
  { ...signedSnapshot, categories: [], incomeCategories: [], accounts: [] },
  { ...externalOptions, includeExpensesInBudget: true });
const balanceCount = preview.filter(row => row.type === 'balance_snapshot').length;
const countRows = table => sqlite.prepare(`SELECT count(*) AS n FROM ${table}`).get().n;
assert.ok(preview.every(row => row.valid && row.selected), 'Fixture must pass preview validation');
assert.ok(balanceCount > 0 && balanceCount < preview.length);
assert.equal(await sqliteStore.importCsvBatch('sqlite.csv', 'sqlite-sha', preview, ','), preview.length);
assert.equal(countRows('transactions'), preview.length - balanceCount);
assert.equal(countRows('imported_balance_snapshots'), balanceCount);
assert.equal(sqlite.prepare("SELECT count(*) AS n FROM transactions WHERE include_in_budget=1").get().n,
  preview.filter(row => row.type === 'expense').length);
assert.equal(sqlite.prepare("SELECT status, selected_count FROM import_batches").get().status, 'committed');
assert.equal(sqlite.prepare("SELECT selected_count FROM import_batches").get().selected_count, preview.length);
assert.equal(sqlite.prepare('SELECT count(*) AS n FROM imported_balance_snapshots WHERE import_row_id IS NULL').get().n, 0);
assert.equal(sqlite.prepare('SELECT count(*) AS n FROM v_account_balances WHERE balance_minor<>0').get().n, 0);
assert.deepEqual(sqlite.prepare('PRAGMA foreign_key_check').all(), []);
for (const category of fullCatalog.categories.filter(item => ['餐饮', '水果', '服饰', '生活', '日用清洁'].includes(item.name))) {
  insertRow('categories', { id: category.id, book_id: 'target-book', kind: 'expense', name: category.name, name_key: category.name,
    parent_id: category.parentId || null, created_at_ms: 1, updated_at_ms: 1 });
}
assert.equal(await sqliteStore.importCsvBatch('review.csv', 'review-sha', reviewedPurchases, ','), 6);
const committedReview = sqlite.prepare(`SELECT c.name AS category, t.note AS note, r.raw_json AS raw
  FROM transactions t JOIN categories c ON c.id=t.category_id JOIN import_rows r ON r.id=t.import_row_id
  JOIN import_batches b ON b.id=r.batch_id WHERE b.file_name='review.csv' ORDER BY r.row_number`).all();
assert.deepEqual(committedReview.map(row => row.category), ['水果', '服饰', '日用清洁', '购物', '购物', '购物']);
assert.equal(sqlite.prepare("SELECT count(*) AS n FROM categories WHERE book_id='target-book' AND name='购物' AND parent_id IS NULL").get().n, 1);
assert.deepEqual(committedReview.map(row => row.note), reviewExamples.slice(0, 6).map(example => example[2]));
assert.deepEqual(committedReview.map(row => JSON.parse(row.raw)), reviewInput.slice(1, 7));
insertRow('books', { id: 'second-book', name: 'Second', base_currency_id: 'CNY', timezone: 'Asia/Shanghai',
  created_at_ms: 2, updated_at_ms: 2 });
const firstMerchant = await sqliteStore.ensureCsvMerchant(sqliteAdapter, 'target-book', 'Coffee', 'First address');
const secondMerchant = await sqliteStore.ensureCsvMerchant(sqliteAdapter, 'second-book', 'Coffee', 'Second address');
assert.notEqual(firstMerchant, secondMerchant);
assert.equal(await sqliteStore.ensureCsvMerchant(sqliteAdapter, 'second-book', 'COFFEE', 'New address'), secondMerchant);
assert.deepEqual(sqlite.prepare('SELECT default_address FROM merchants ORDER BY book_id').all().map(row => row.default_address),
  ['Second address', 'First address']);
let profileBook = 'target-book';
sqliteStore.scope.activeBookFromMeta = async () => profileBook;
sqliteStore.scope.adoptActiveBook = async () => profileBook;
sqliteStore.scope.bookId = () => profileBook;
const profileMapping = detectCsvMapping(fixtureTable.headers, 'miaomiao');
const profileOptions = { headerRow: 1, delimiter: ',', createMissingCategories: true, createMissingAccounts: false, feeInBudget: false };
const firstProfile = await sqliteStore.saveImportProfile('', 'Same name', 'miaomiao', profileMapping, profileOptions);
assert.equal((await sqliteStore.importProfiles())[0].id, firstProfile);
profileBook = 'second-book';
assert.equal((await sqliteStore.importProfiles()).length, 0);
await assert.rejects(sqliteStore.saveImportProfile(firstProfile, 'Other name', 'miaomiao', profileMapping, profileOptions),
  /IMPORT_PROFILE_CHANGED/);
await assert.rejects(sqliteStore.deleteImportProfile(firstProfile), /IMPORT_PROFILE_CHANGED/);
const secondProfile = await sqliteStore.saveImportProfile('', 'Same name', 'miaomiao', profileMapping, profileOptions);
assert.notEqual(secondProfile, firstProfile);
assert.equal((await sqliteStore.importProfiles())[0].id, secondProfile);
profileBook = 'target-book';
assert.equal((await sqliteStore.importProfiles())[0].name, 'Same name');
console.log('PASS: merchant matching and custom template reads, writes and stale IDs stay within the active book.');
sqlite.close();
console.log(`PASS: SQLite baseline committed ${preview.length} rows, including ${balanceCount} historical balances.`);
