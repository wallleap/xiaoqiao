import { TYPESCRIPT_PATH } from './host-env.mjs';
/** Host tests of production amount policy and extracted editor event handlers; no native UI runtime. */
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const ts = require(TYPESCRIPT_PATH);
const base = path.resolve(import.meta.dirname, '../entry/src/main/ets');
const strings = JSON.parse(fs.readFileSync(path.resolve(base, '../resources/base/element/string.json'), 'utf8')).string;
const localizedStrings = new Map(strings.map(({ name, value }) => [name, value]));
const resource = key => ({ id: key.replace('app.string.', '') });
const cache = new Map();
let lightSenseAvailable = false;
const deviceInfo = { apiAvailable: () => lightSenseAvailable };
function load(file) {
  file = path.resolve(file);
  if (cache.has(file)) return cache.get(file).exports;
  const module = { exports: {} }; cache.set(file, module);
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 } }).outputText;
  const resolve = id => {
    if (id === '@kit.LocalizationKit') return { i18n: { System: { getAppPreferredLanguage: () => 'zh-Hans' } } };
    if (id === '@kit.BasicServicesKit') return { deviceInfo };
    assert(id.startsWith('.'));
    return load(path.resolve(path.dirname(file), id + '.ets'));
  };
  vm.runInThisContext(`(function(require,module,exports,$r){${code}\n})`, { filename: file })(resolve, module, module.exports, resource);
  return module.exports;
}
const { I18nText } = load(base + '/utils/I18nText.ets');
I18nText.initialize({ resourceManager: { getStringSync: (v) => localizedStrings.get(typeof v === 'object' && v !== null ? v.id : v) } });
const { prepareCurrencySwitch } = load(base + '/presentation/ledger/CurrencySwitchDraft.ets');
const { currencyUnit, currencyDefinition } = load(base + '/core/money/Currencies.ets');
const { enabledCurrencies, currencyProfiles, currencySettings, installCurrencySettings } = load(base + '/core/money/CurrencySettings.ets');
const draft = { amount: '12.30+2.00', discount: '0.30', fee: '1.00', coupon: '0' };
assert.equal(prepareCurrencySwitch(draft, currencyUnit('USD'), 'expense').amount, '12.3+2');
assert.equal(draft.amount, '12.30+2.00');
assert.throws(() => prepareCurrencySwitch(draft, currencyUnit('JPY'), 'expense'), /金额/);
assert.equal(prepareCurrencySwitch({ ...draft, amount: '12.00', discount: '0.00' }, currencyUnit('JPY'), 'expense').amount, '12');
for (const amount of ['12+', '-1', '0−1', '9007199254740992', '1'.repeat(65)]) {
  assert.throws(() => prepareCurrencySwitch({ ...draft, amount }, currencyUnit('USD'), 'expense'));
}
for (const [field, label] of [['discount', '优惠'], ['fee', '手续费'], ['coupon', '抵扣金额']]) {
  assert.throws(() => prepareCurrencySwitch({ amount: '12', discount: '0', fee: '0', coupon: '0', [field]: '0.1' }, currencyUnit('JPY'), field === 'discount' ? 'expense' : 'transfer'), new RegExp(label));
}
assert.equal(prepareCurrencySwitch({ ...draft, amount: '0', discount: 'invalid' }, currencyUnit('JPY'), 'income').amount, '0');
const profiles = currencyProfiles(), settings = currencySettings();
installCurrencySettings([...profiles.map(p => ({ ...p, enabled: p.code !== 'EUR' })), { code: 'ABC', name: '自定义币', symbol: 'A', scale: 4, enabled: true, custom: true }], settings);
assert.equal(prepareCurrencySwitch({ ...draft, amount: '1.2345' }, currencyUnit('ABC'), 'expense').amount, '1.2345');
const source = fs.readFileSync(base + '/components/ExpenseEditor.ets', 'utf8');
const tree = ts.createSourceFile('editor.ts', source.replace('export struct', 'class'), ts.ScriptTarget.Latest, true);
const cls = tree.statements.find(s => ts.isClassDeclaration(s) && s.name.text === 'ExpenseEditor');
const names = ['applyCurrency', 'currencyChoices', 'selectCurrency', 'measureCurrencyBottomInset', 'focusAmount', 'focusAmountAfterFrame', 'beginEditorSheet', 'finishEditorSheet', 'openOptionSheet', 'optionSheetOptions', 'currencySheetOptions', 'prepareSaveRates', 'save', 'refreshPreviewRate', 'bookAmountPreview', 'converted', 'effectiveDiscount', 'amountCurrency', 'transferOutgoing', 'isRepayment', 'splitLocked', 'shareAvailable', 'shareLocked', 'lockedAmountMismatch', 'buildSplitLines', 'splitHint', 'splitAllocatedMinor'];
const methods = names.map(name => cls.members.find(m => ts.isMethodDeclaration(m) && m.name.getText(tree) === name).getText(tree)).join('\n');
const sheetEnum = tree.statements.find(node => ts.isEnumDeclaration(node) && node.name.text === 'ExpenseEditorSheet');
assert.ok(sheetEnum);
const code = ts.transpileModule(sheetEnum.getText(tree) + '\nexports.Sheet = ExpenseEditorSheet;\nclass Editor {' + methods + '}\nexports.Editor=Editor;', { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText;
const service = { quote: async (from, to, date) => ({ from, to, rate: from === to ? '1' : '7.2', date, source: from === to ? 'same_currency' : 'manual' }) };
const { ExpenseAmountInput } = load(base + '/presentation/ledger/ExpenseAmountInput.ets');
const { AllocationDraft } = load(base + '/presentation/ledger/AllocationDraft.ets');
const { Money } = load(base + '/core/money/Money.ets');
const { ExchangeRate } = load(base + '/core/money/ExchangeRate.ets');
const { applyPopupMaterial, applySegmentMaterial } = load(base + '/presentation/materials/MaterialOptions.ets');
const context = { AllocationDraft, Diag: { error() {} }, AmountFocusFrame: class { constructor(action) { this.run = action; } }, SheetSize: { MEDIUM: 1, LARGE: 2 }, deviceInfo, applyPopupMaterial, Money, ExchangeRate, currencyDefinition, OfficialExchangeRates: service, ExpenseAmountInput, ExpenseErrorField: { Amount: 'amount', Category: 'category', Save: 'save' }, exports: {}, prepareCurrencySwitch, currencyUnit, enabledCurrencies, I18nText, $r: resource, ApiInfo: { isLightSenseApiAvailable: () => lightSenseAvailable }, SheetKeyboardAvoidMode: { TRANSLATE_AND_RESIZE: 'resize' } };
vm.runInNewContext(code, context);
function editor(extra = {}) {
  const page = new context.exports.Editor();
  Object.assign(page, { activeEditorSheets: 0, amountFocusVersion: 0, active: true, saving: false, currencyCode: 'CNY', bookCurrencyId: 'CNY', expression: '12.34', discount: '0.04', transferFee: '1.01', transferCoupon: '0.01',
    bookRate: '7', settlementRate: '8', actualSettlement: '99', quoteDate: '2026-11-20', quoteSource: 'ECB', quoteVersion: 1,
    previewRate: '', previewRateLoading: false, previewRateUnavailable: false, previewRateRequest: 0, showCurrencyPicker: true, currencySearch: '', currencyError: '', accountId: 'cny', toAccountId: 'recipient',
    accounts: [{ id: 'cny', currencyId: 'CNY' }, { id: 'usd', currencyId: 'USD' }], ...extra });
  return page;
}
let p = editor(); const original = JSON.stringify(p); p.applyCurrency('CNY');
assert.equal(JSON.stringify(p), original.replace('"showCurrencyPicker":true', '"showCurrencyPicker":false'));
p = editor(); p.applyCurrency('USD');
assert.equal(p.currencyCode, 'USD'); assert.equal(p.expression, '12.34'); assert.equal(p.discount, '0.04');
assert.equal(p.transferFee, '1.01'); assert.equal(p.transferCoupon, '0.01');
for (const key of ['bookRate', 'settlementRate', 'actualSettlement', 'quoteDate']) assert.equal(p[key], '');
assert.equal(p.quoteSource, 'manual'); assert.equal(p.quoteVersion, 2); assert.equal(p.showCurrencyPicker, false);
p = editor(); p.applyCurrency('JPY'); assert.equal(p.currencyCode, 'CNY'); assert.equal(p.bookRate, '7'); assert.equal(p.showCurrencyPicker, true); assert.match(p.currencyError, /0 位小数/);
for (const accountId of ['cny', 'usd']) {
  p = editor({ isTransfer: true, accountId }); p.applyCurrency('USD');
  assert.equal(p.accountId, accountId === 'usd' ? 'usd' : ''); assert.equal(p.toAccountId, 'recipient');
}
for (const guard of [{ active: false }, { saving: true }, { editingEntry: {} }, { quoteBusy: true }]) {
  p = editor(guard); p.applyCurrency('USD'); assert.equal(p.currencyCode, 'CNY');
}
p = editor(); p.applyCurrency('EUR'); assert.equal(p.currencyCode, 'CNY');
p.currencySearch = '美元'; assert.equal(p.currencyChoices()[0].code, 'USD');
p.currencySearch = ' abc '; assert.equal(p.currencyChoices()[0].name, '自定义币');
p.currencySearch = ''; assert(!p.currencyChoices().some(x => x.code === 'EUR'));
p = editor({ showCurrencyPicker: false, keyboardVisible: true });
let stopped = 0, cleared = 0, focused = 0;
p.amountController = { stopEditing() { stopped++; } };
p.reimbursementController = { stopEditing() {} };
const frames = [];
p.getUIContext = () => ({ postFrameCallback: frame => frames.push(frame), getFocusController: () => ({ clearFocus() { cleared++; }, requestFocus() { focused++; } }) });
let release; p.loadCurrencyMaterial = () => new Promise(resolve => { release = resolve; }); p.measureCurrencyBottomInset = async () => {};
p.loadCurrencyRateHints = () => {};
const opening = p.selectCurrency(); assert.equal(stopped, 1); assert.equal(cleared, 1); assert.equal(p.keyboardVisible, false);
p.focusAmount(); assert.equal(focused, 0); await p.selectCurrency(); assert.equal(stopped, 1);
release(); await opening; assert.equal(p.showCurrencyPicker, true); p.focusAmount(); assert.equal(focused, 0);
p.showCurrencyPicker = false;
p.focusAmount(); assert.equal(focused, 0, 'currency dismissal still owns focus');
p.currencySheetOptions().onDisappear();
p.focusAmount(); assert.equal(focused, 1);
p.preparingCurrencyMaterial = undefined; const closing = p.selectCurrency(); p.active = false; release(); await closing;
assert.equal(p.showCurrencyPicker, false); assert.equal(p.activeEditorSheets, 0);

// Fast account taps must cancel a queued autofocus and prevent another sheet until dismissal ends.
p.active = true;
p.focusAmountAfterFrame();
assert.equal(p.openOptionSheet(1), true);
assert.equal(p.keyboardVisible, false);
assert.equal(p.openOptionSheet(2), false);
assert.equal(p.optionKind, 1);
p.focusAmount();
assert.equal(focused, 1);
p.showOptions = false;
p.focusAmount();
assert.equal(focused, 1);
p.optionSheetOptions().onDisappear();
frames.shift().run();
assert.equal(focused, 1, 'autofocus queued before opening must stay cancelled after closing');
frames.shift().run();
assert.equal(focused, 2, 'restore focus after native dismissal');

const sheet = context.exports.Sheet;
assert.equal(p.beginEditorSheet(sheet.Split), true);
assert.equal(p.openOptionSheet(0, true), true);
p.showOptions = false;
p.optionSheetOptions().onDisappear();
assert.equal(p.activeEditorSheets, sheet.Split);
p.optionSheetOptions().onDisappear();
assert.equal(p.activeEditorSheets, sheet.Split, 'repeated dismissal must not re-add the option sheet');
assert.equal(frames.length, 0, 'closing the nested picker must not focus the editor under the split sheet');
p.finishEditorSheet(sheet.Split);
assert.equal(p.activeEditorSheets, 0);
assert.equal(p.currencySheetOptions().height, '75%');
p.currencySheetMaterial = { material: 'fixture' };
assert.equal(p.currencySheetOptions().systemMaterial, undefined);
const segmentOptions = {};
applySegmentMaterial(segmentOptions, p.currencySheetMaterial);
assert.equal(segmentOptions.backgroundSystemMaterial, undefined);
lightSenseAvailable = true;
assert.equal(p.currencySheetOptions().systemMaterial, p.currencySheetMaterial);
applySegmentMaterial(segmentOptions, p.currencySheetMaterial);
assert.equal(segmentOptions.backgroundSystemMaterial, p.currencySheetMaterial);
lightSenseAvailable = false;
const picker = source.slice(source.indexOf('private currencyPicker()'), source.indexOf('private async prepareSaveRates()'));
const searchBar = source.slice(source.indexOf('private currencyPickerSearchBar()'), source.indexOf('private currencyPicker()'));
assert.match(searchBar, /SearchField\([\s\S]*material: this\.chipMaterial/);
assert.match(picker, /bottomBuilder: \{ builder: \(\): void => \{ this\.currencyPickerSearchBar\(\); \}, height: 60, showType: BottomBuilderShowType\.DIRECTLY_SHOW/);
assert.match(picker, /scrollEffectType: ScrollEffectType\.IMMERSIVE_GRADIENT_BLUR/);
assert.match(picker, /HdsNavigation\(\) \{\s*List\(\{ space: 8, scroller: this\.currencyPickerScroller \}\)/);
assert.match(picker, /\.clip\(false\)\.cachedCount\(3, true\)/);
assert.match(picker, /\.contentStartOffset\(12\)\.contentEndOffset\(this\.currencyBottomInset\)/);
assert.match(picker, /\.bindToScrollable\(\[this\.currencyPickerScroller\]\)/);
assert.match(picker, /edgeEffect\(EdgeEffect.Spring, \{ alwaysEnabled: true \}\)/);
assert.match(picker, /stateEffect: true/); assert.match(picker, /currency\.code\)\.onClick/);
assert.match(source, /this\.currencySheetMaterial = this\.sheetMaterial;/);
assert(!source.includes('stopPropagation'));

const optionSheet = source.slice(source.indexOf('private optionSheet()'), source.indexOf('private resumeAmountButton('));
const accountList = optionSheet.slice(0, optionSheet.indexOf(".id('expense-account-options')"));
assert.match(accountList, /HdsNavigation\(\) \{\s*if \(this\.optionKind === 1 \|\| this\.optionKind === 2\) \{\s*List\(\{ space: 8, scroller: this\.accountOptionScroller \}\)/);
assert.match(accountList, /ListItem\(\) \{ this\.accountOption\(item\.id, item\.name\) \}/);
assert.match(accountList, /\.clip\(false\)\.cachedCount\(3, true\)/);
assert.match(accountList, /\.contentStartOffset\(12\)\.contentEndOffset\(this\.currencyBottomInset\)/);
assert.match(optionSheet, /scrollEffectType: ScrollEffectType\.IMMERSIVE_GRADIENT_BLUR/);
assert.match(optionSheet, /\.bindToScrollable\(\[this\.accountOptionScroller, this\.optionSheetScroller\]\)/);

// New records fetch shared manual/online rates only when saving; editing preserves the saved snapshot.
p = editor(); p.currencyCode = 'USD'; p.settlementCode = () => 'EUR'; p.fxDate = () => '2026-11-21';
await p.prepareSaveRates(); assert.equal(p.bookRate, '7.2'); assert.equal(p.settlementRate, '7.2'); assert.equal(p.quoteSource, 'manual'); assert.equal(p.quoteBusy, false);
let quoteCalls = 0;
service.quote = async () => { quoteCalls++; throw new Error('offline'); };
p.editingEntry = {}; await p.prepareSaveRates(); assert.equal(quoteCalls, 0); assert.equal(p.bookRate, '7.2');
p.editingEntry = undefined; await assert.rejects(p.prepareSaveRates(), /FX_SAVE_UNAVAILABLE/); assert.equal(p.quoteBusy, false);
p = editor(); p.settlementCode = () => 'CNY'; p.fxDate = () => '2026-11-21';
quoteCalls = 0; await p.prepareSaveRates(); assert.equal(quoteCalls, 0);
let resolveQuote;
service.quote = (from, to, date) => new Promise(resolve => { resolveQuote = () => resolve({ from, to, rate: '7.2', date, source: 'manual' }); });
p = editor({ currencyCode: 'USD' }); p.settlementCode = () => 'USD'; p.fxDate = () => '2026-11-21';
const pendingRate = p.prepareSaveRates(); p.active = false; resolveQuote();
await new Promise(resolve => setImmediate(resolve)); resolveQuote();
await assert.rejects(pendingRate, /FX_SAVE_UNAVAILABLE/); assert.equal(p.bookRate, '7');
// Execute production save: lookup failure never writes, releases saving state, and gives an actionable error.
service.quote = async () => { throw new Error('offline'); };
p = editor({ currencyCode: 'USD', selectedId: 'food', selectedNatureId: '', selectedTagIds: [], note: '', merchantName: '', addressText: '' });
p.amountCurrency = () => currencyUnit(p.currencyCode); p.effectiveDiscount = () => p.discount;
p.prepaidMode = () => false; p.settlementCode = () => 'USD'; p.fxDate = () => '2026-11-21';
let writes = 0; const savingEvents = [];
p.workspace = { saveExpense: async () => { writes++; } };
p.onSavingChange = value => savingEvents.push(value); p.showError = (_field, message) => { p.errorText = message; };
await p.save(); assert.equal(writes, 0); assert.equal(p.saving, false); assert.deepEqual(savingEvents, [true, false]); assert.match(p.errorText, /尚未保存/);
// Successful save uses the global quote and retains the entered foreign amount.
service.quote = async (from, to, date) => ({ from, to, rate: from === to ? '1' : '7.2', date, source: from === to ? 'same_currency' : 'manual' });

p.converted = (amount, code, rate) => amount.currency.code === code ? amount : new ExchangeRate(amount.currency, currencyUnit(code), rate).convert(amount);
p.fxQuote = rate => ({ rate, source: p.quoteSource }); p.settlementAmount = amount => amount;
p.attachmentDrafts = () => []; p.localDate = () => '2026-11-21'; p.onSaved = () => {};
p.workspace.saveExpense = async command => { writes++; assert.equal(command.gross.toDecimalString(), '12.34'); assert.equal(command.bookPaid.toDecimalString(), '88.56'); assert.equal(command.bookFx.source, 'manual'); };
await p.save(); assert.equal(writes, 1); assert.equal(p.saved, true); assert.equal(p.saving, false);
// A fresh USD draft has a display quote but no persisted save quote.
service.quote = async (from, to, date) => ({
  from, to, rate: from === to ? '1' : '6.6734', date, source: from === to ? 'same_currency' : 'manual',
});
for (const [expression, discount, splitActive] of [['20', '0.01', false], ['19.99', '0', false], ['20', '0.01', true]]) {
  const draft = editor({
    currencyCode: 'USD', expression, discount, accountId: '', bookRate: '', settlementRate: '',
    previewRate: '6.6734', selectedId: 'food', selectedNatureId: '', selectedTagIds: [],
    note: '', merchantName: '', addressText: '', splitActive, splitCategoryIds: ['food', 'travel'],
    splitAmountTexts: ['10', '9.99'], splitNoteTexts: ['', ''],
    prepaidMode: () => false, settlementCode: () => 'USD', fxDate: () => '2026-11-21',
    fxQuote: rate => ({ rate, source: 'manual' }), attachmentDrafts: () => [],
    localDate: () => '2026-11-21', onSaved: () => {},
  });
  const events = [];
  draft.onSavingChange = value => events.push(value);
  draft.showError = (_field, message) => { draft.errorText = message; };
  const saved = [];
  draft.workspace = { saveExpense: async command => { saved.push(command); } };
  if (splitActive) {
    draft.splitAmountTexts[1] = '10';
    await draft.save();
    assert.equal(saved.length, 0, 'an invalid split must not write after fetching the quote');
    assert.equal(draft.saving, false);
    assert.deepEqual(events.splice(0), [true, false]);
    draft.splitAmountTexts[1] = '9.99';
  }
  await draft.save();
  assert.equal(draft.errorText, '');
  assert.equal(draft.saved, true);
  assert.deepEqual(events, [true, false]);
  assert.equal(saved.length, 1);
  const command = saved[0];
  assert.equal(command.gross.subtract(command.discount).minor, 1999n);
  assert.equal(command.bookPaid.minor, 13340n);
  assert.equal(command.bookFx.rate, '6.6734');
  if (splitActive) {
    assert.equal(command.categoryLines.length, 2);
    assert.equal(command.categoryLines.reduce((total, line) => total + BigInt(line.bookMinor), 0n), command.bookPaid.minor);
  }
}

const fxCard = source.slice(source.indexOf('private fxCard()'), source.indexOf('private prepaidMode()'));
assert(!/TextInput|MoneyAmountField|获取参考汇率|bookAmountText|实际到账/.test(fxCard));

// Live approximate amount: recompute locally as amounts change; only currency/date changes request a quote.
p = editor(); assert.equal(p.bookAmountPreview(), '');
p.isIncome = true; assert.equal(p.bookAmountPreview(), '');
p = editor({ currencyCode: 'USD', expression: '10', discount: '0.5' }); p.fxDate = () => '2026-11-21';
service.quote = async (from, to, date) => ({ from, to, date, rate: '7.2', source: 'manual' });
await p.refreshPreviewRate(); assert.equal(p.bookAmountPreview(), '≈ ¥68.40 CNY');
p.isIncome = true; assert.equal(p.bookAmountPreview(), '≈ ¥72.00 CNY'); p.isIncome = false;
p.expression = '20'; assert.equal(p.bookAmountPreview(), '≈ ¥140.40 CNY'); assert.equal(p.bookRate, '7');
p.expression = '20+'; assert.equal(p.bookAmountPreview(), '≈ —');
p = editor({ currencyCode: 'JPY', bookCurrencyId: 'USD', isTransfer: true, transferPurpose: 'credit_repayment', expression: '100', transferFee: '2', transferCoupon: '1', previewRate: '0.01' });
assert.equal(p.bookAmountPreview(), '≈ $1.01 USD');
p = editor({ currencyCode: 'USD', expression: '10', discount: '0', editingEntry: { bookFx: { rate: '7' } } });
p.fxDate = () => '2026-11-21'; service.quote = async () => { throw Error('must retain historical quote'); };
await p.refreshPreviewRate(); assert.equal(p.bookAmountPreview(), '≈ ¥70.00 CNY');
p.editingEntry = undefined; await p.refreshPreviewRate(); assert.equal(p.bookAmountPreview(), '≈ 暂不可用');
let finishPreview; service.quote = (from, to, date) => new Promise(resolve => { finishPreview = () => resolve({ from, to, date, rate: '7.2', source: 'manual' }); });
const oldPreview = p.refreshPreviewRate(); assert.equal(p.bookAmountPreview(), '≈ 换算中…');
p.currencyCode = 'CNY'; await p.refreshPreviewRate(); finishPreview(); await oldPreview;
assert.equal(p.previewRate, '1'); assert.equal(p.bookAmountPreview(), '');
p.currencyCode = 'USD'; const closedPreview = p.refreshPreviewRate(); p.active = false; finishPreview(); await closedPreview; assert.equal(p.previewRate, '');
assert.match(source, /@Watch\('previewCurrencyChanged'\) private currencyCode/);
assert.match(source, /@Watch\('previewCurrencyChanged'\) private occurredAtMs/);
assert.match(source, /if \(this.currencyCode !== this.bookCurrencyId\) \{\s*Text\(this.bookAmountPreview\(\)\)/);
installCurrencySettings(profiles, settings);
console.log('PASS: currency list selection, amount/precision policy, FX invalidation, accounts, focus, automatic save quotes and failure-before-write (host only)');

const insetPage = editor();
insetPage.getUIContext = () => ({ getHostContext: () => ({}), px2vp: px => px / 2 });
context.window = { AvoidAreaType: { TYPE_NAVIGATION_INDICATOR: 4 }, getLastWindow: async () => ({
  getWindowAvoidArea(type) { assert.equal(type, 4); return { bottomRect: { height: 48 } }; }
}) };
await insetPage.measureCurrencyBottomInset(); assert.equal(insetPage.currencyBottomInset, 24);
context.window.getLastWindow = async () => { throw Error('no window'); };
await insetPage.measureCurrencyBottomInset(); assert.equal(insetPage.currencyBottomInset, 0);
console.log('PASS Sheet bottom inset uses system navigation-indicator height in vp, with unavailable-window fallback (host only)');
