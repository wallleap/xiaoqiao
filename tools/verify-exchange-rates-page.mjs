import { TYPESCRIPT_PATH, HOST_KITS, hostResource, hostContext, hostI18nText, resourceRefs } from './host-env.mjs';
/** Local-only quote direction, error/cache handling and production page lifecycle checks. */
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const ts = require(TYPESCRIPT_PATH);
const root = path.resolve(import.meta.dirname, '..');
const base = path.join(root, 'entry/src/main/ets');
const cache = new Map();
function load(file) {
  file = path.resolve(file);
  if (cache.has(file)) return cache.get(file).exports;
  const module = { exports: {} }; cache.set(file, module);
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 } }).outputText;
  vm.runInThisContext(`(function(require,module,exports,$r){${code}\n})`, { filename: file })(id => { if (id in HOST_KITS) return HOST_KITS[id]; assert(id.startsWith('.'), id); return load(path.resolve(path.dirname(file), id + '.ets')); }, module, module.exports, hostResource);
  return module.exports;
}
load(base + '/utils/I18nText.ets').I18nText.initialize(hostContext);
const { CURRENCIES, crossRate } = load(base + '/core/money/Currencies.ets');
const { queryExchangeRates, filterExchangeRates, exchangeRateRowKey } = load(base + '/presentation/exchange/ExchangeRateQuery.ets');
const calls = [];
const quotes = await queryExchangeRates('CNY', '2026-11-20', async (from, to, date) => {
  calls.push({ from, to, date });
  if (to === 'CAD') throw new Error('offline');
  return { from, to, rate: '0.123456789123', date: '2026-11-19', source: to === 'USD' ? 'ECB_CACHE' : 'ECB' };
});
assert.equal(quotes.length, CURRENCIES.length - 1);
assert(!quotes.some(x => x.code === 'CNY'));
assert(calls.every(x => x.from === 'CNY' && x.date === '2026-11-20'));
assert.equal(quotes.find(x => x.code === 'USD').rate, '0.123456789123');
assert.equal(quotes.find(x => x.code === 'USD').date, '2026-11-19');
assert.equal(quotes.find(x => x.code === 'USD').cached, true);
assert.equal(quotes.find(x => x.code === 'CAD').error, '暂不可用');
assert.equal(filterExchangeRates(quotes, '美元')[0].code, 'USD');
assert.equal(filterExchangeRates(quotes, ' usd ')[0].code, 'USD');
assert.equal(filterExchangeRates(quotes, 'does-not-exist').length, 0);
const source = fs.readFileSync(base + '/components/ExchangeRatesPage.ets', 'utf8');
const prefix = source.slice(source.indexOf('export struct'), source.indexOf('  @Builder')).replace('export struct', 'class') + '\n}';
const tree = ts.createSourceFile('page.ts', prefix, ts.ScriptTarget.Latest, true);
const cls = tree.statements.find(ts.isClassDeclaration);
const names = ['reload', 'openRates', 'selectBase', 'chooseBase', 'baseChoices', 'today', 'showFeedback', 'aboutToAppear', 'aboutToDisappear', 'converted', 'manage', 'settingsChanged', 'applySettingsChanges', 'sheetClosed', 'prepareSheetMaterial', 'loadSheetMaterial', 'baseSheetOptions'];
const methods = names.map(name => cls.members.find(m => ts.isMethodDeclaration(m) && m.name.getText(tree) === name).getText(tree)).join('\n');
const code = ts.transpileModule('class Page {' + methods + '}\nexports.Page=Page;', { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText;
const service = { quote: async (from, to, date) => ({ from, to, rate: '1.25', date, source: 'ECB' }) };
const { enabledCurrencies } = load(base + '/core/money/CurrencySettings.ets');
const { Money } = load(base + '/core/money/Money.ets');
const { ExchangeRate } = load(base + '/core/money/ExchangeRate.ets');
const { ExpenseAmountInput } = load(base + '/presentation/ledger/ExpenseAmountInput.ets');
const { currencyUnit } = load(base + '/core/money/Currencies.ets');
const context = { exports: {}, CURRENCIES, enabledCurrencies, queryExchangeRates, Money, ExchangeRate, ExpenseAmountInput, currencyUnit, OfficialExchangeRates: service, SheetSize:{LARGE:'large'}, SheetKeyboardAvoidMode:{TRANSLATE_AND_RESIZE:'resize'}, $r:name=>name, I18nText: hostI18nText,
  ...HOST_KITS['@kit.BasicServicesKit'], applyPopupMaterial: load(base + '/presentation/materials/MaterialOptions.ets').applyPopupMaterial };
vm.runInNewContext(code, context);
const page = new context.exports.Page();
const messages = [];
page.getUIContext = () => ({ getPromptAction: () => ({ showToast: ({ message }) => { messages.push(message); } }) });
Object.assign(page, { active: true, request: 0, baseCode: 'CNY', loading: false, rows: [], error: '' });
await page.reload(); assert.equal(page.rows.length, CURRENCIES.length - 1); assert.equal(page.loading, false);
const old = page.rows;
service.quote = async () => { throw new Error('network'); };
await page.reload(); assert.equal(page.rows, old); assert(page.error.includes('网络'));
let resolvers = [];
service.quote = (from, to, date) => new Promise(resolve => { resolvers.push(() => resolve({ from, to, rate: '2', date, source: 'ECB_CACHE' })); });
const pending = page.reload(); assert.equal(page.loading, true); assert.equal(page.rows, old);
page.aboutToDisappear(); assert.equal(page.loading, false);
for (const resolve of resolvers) resolve(); await pending; assert.equal(page.rows, old);
resolvers = []; page.active = true; page.baseCode = 'USD'; page.rows = [];
const reopen = page.reload(); for (const resolve of resolvers) resolve(); await reopen;
assert.equal(page.rows.length, CURRENCIES.length - 1); assert(!page.rows.some(x => x.code === 'USD')); assert(page.rows.every(x => x.cached));
messages.length = 0;
service.quote = async (from, to, date) => ({ from, to, rate: '1.2', date, source: 'ECB' });
await page.reload(true); assert.equal(messages[0], '正在读取汇率…'); assert.equal(messages.at(-1), '汇率读取完成');
service.quote = async (from, to, date) => ({ from, to, rate: '1.2', date, source: 'ECB_CACHE' });
await page.reload(true); assert.equal(messages.at(-1), '已读取缓存报价');
service.quote = async () => { throw new Error('network'); };
await page.reload(true); assert(messages.at(-1).includes('读取失败'));
messages.length = 0; await page.reload(); assert.equal(messages.length, 0);
// Use deterministic EUR reference quotes to verify consecutive base changes.
const eur = { CNY: '7.7', USD: '1.1', EUR: '1', JPY: '165' };
service.quote = async (from, to, date) => ({ from, to, rate: crossRate(eur[to] || '2', eur[from] || '2'), date, source: 'ECB' });
page.active = true; page.loading = false; page.baseCode = 'CNY';
page.scroller = { scrollTo() { throw new Error('temporarily detached'); } };
let priorKey = '';
for (const [i, base] of ['USD', 'EUR', 'JPY', 'CNY'].entries()) {
  const index = CURRENCIES.findIndex(x => x.code === base);
  await page.selectBase(i % 2 === 0 ? index : [index]);
  assert.equal(page.baseCode, base); assert.equal(page.loading, false); assert.equal(page.error, '');
  assert(!page.rows.some(x => x.code === base));
  const target = base === 'JPY' ? 'USD' : 'JPY';
  const row = page.rows.find(x => x.code === target);
  assert.equal(row.rate, crossRate(eur[target], eur[base]));
  const key = exchangeRateRowKey(base, row); assert.notEqual(key, priorKey); priorKey = key;
}
const saved = page.rows;
await page.selectBase([]); await page.selectBase([1, 2]); await page.selectBase(-1); assert.equal(page.rows, saved);
const row = page.rows[0];
assert.notEqual(exchangeRateRowKey('CNY', row), exchangeRateRowKey('USD', row));
assert.notEqual(exchangeRateRowKey('CNY', row), exchangeRateRowKey('CNY', { ...row, rate: '999' }));
assert.notEqual(exchangeRateRowKey('CNY', row), exchangeRateRowKey('CNY', { ...row, cached: !row.cached }));
page.loading = false; page.active = true; page.baseKeyword = 'old';
await page.chooseBase(); assert.equal(page.showBaseSheet, true); assert.equal(page.baseKeyword, '');
page.baseKeyword = '港币';
assert.equal(page.baseChoices().length, 1); assert.equal(page.baseChoices()[0].code, 'HKD');
await page.selectBase(CURRENCIES.findIndex(x => x.code === page.baseChoices()[0].code));
assert.equal(page.baseCode, 'HKD'); assert.equal(page.showBaseSheet, false);
const previousRequest = page.request;
page.showBaseSheet = true; await page.selectBase(CURRENCIES.findIndex(x => x.code === 'HKD'));
assert.equal(page.showBaseSheet, false); assert.equal(page.request, previousRequest);
page.baseKeyword = ' usd '; assert.equal(page.baseChoices()[0].code, 'USD');
page.baseKeyword = 'no-match'; assert.equal(page.baseChoices().length, 0);
console.log('PASS 汇率方向/实际日期/缓存标识/单币种与整体失败/搜索/刷新保留旧值/离页拒绝回写/重新打开/手动刷新开始及结果提示/首次加载不弹提示/连续外币基准切换/单值和数组索引/节点标识更新/Sheet打开与关闭/搜索后正确选币/同币种不重复读取');

page.baseCode = 'USD';
assert.equal(page.converted({code:'CNY',rate:'7.25'}),'7.25');
assert.equal(page.converted({code:'JPY',rate:'150.512345678912'}),'150.512345678912');
assert.equal(page.converted({code:'USD',rate:'0.006123456789'}),'0.006123456789');
assert.equal(page.converted({code:'EUR',rate:'1.2345'}),'1.2345');
assert.equal(page.converted({code:'EUR',rate:'',error:'缺少手动汇率'}),'缺少手动汇率');
assert(!source.includes('MoneyAmountField') && !source.includes('exchange-amount'));
assert(resourceRefs(' 可兑换').some(ref=>source.includes("Text('1 ' + this.baseCode + I18nText.get("+ref+"))")));
assert.notEqual(exchangeRateRowKey('USD',row),exchangeRateRowKey('USD',{...row,manual:true}));
page.showBaseSheet = false; await page.manage('EUR'); assert.equal(page.showBaseSheet,true);assert.equal(page.showManager,true);assert.equal(page.managerTarget,'EUR');
page.showBaseSheet = false;await page.chooseBase();assert.equal(page.showManager,false);
// A settings change supersedes an in-flight request, including a late successful response.
page.baseCode = 'CNY';page.configVersion=0;page.showBaseSheet=false;
const delayed=[];service.quote=(from,to,date)=>new Promise(resolve=>delayed.push(()=>resolve({from,to,date,rate:'999',source:'ECB'})));
const stale=page.reload();
service.quote=async(from,to,date)=>({from,to,date,rate:'2',source:'manual'});
page.settingsChanged();await new Promise(resolve=>setImmediate(resolve));
assert(page.rows.every(row=>row.rate==='2' && row.manual));
delayed.forEach(resolve=>resolve());await stale;assert(page.rows.every(row=>row.rate==='2' && row.manual));
assert.equal(page.configVersion,1);
console.log('PASS fixed one-unit quote precision (including small values and JPY), manager entry, manual row identity and settings changes supersede old requests');

// Saving a selection must not redraw/requote the presenting page while the modal is open.
page.showBaseSheet=true;const modalRows=page.rows;const modalVersion=page.configVersion;
page.settingsChanged();assert.equal(page.rows,modalRows);assert.equal(page.configVersion,modalVersion);assert.equal(page.settingsDirty,true);
page.sheetClosed();await new Promise(resolve=>setImmediate(resolve));assert.equal(page.configVersion,modalVersion+1);assert.equal(page.settingsDirty,false);
page.showManager=true;page.managerMode='rate';assert.equal(page.baseSheetOptions().height,'55%');
page.managerMode='list';assert.equal(page.baseSheetOptions().height,'large');
page.quietSheetMaterial={quiet:true};assert.equal(page.baseSheetOptions().systemMaterial,page.quietSheetMaterial);
console.log('PASS modal saves defer presenter refresh, compact manual-rate height, and quiet sheet material wiring');

// Recover persisted custom currencies before requesting rows on entry.
const catalog=load(base+'/core/money/CurrencySettings.ets');
const oldProfiles=catalog.currencyProfiles(),oldSettings=catalog.currencySettings();let catalogReads=0;
page.workspace={currencySettings:{async load(){catalogReads++;catalog.installCurrencySettings([...oldProfiles,{code:'QAZ',name:'自定义测试',symbol:'Q',scale:2,enabled:true,custom:true}],oldSettings);}}};
page.active=true;page.baseCode='CNY';await page.openRates();
assert.equal(catalogReads,1);assert.equal(page.rows[0].code,'QAZ');
page.showBaseSheet=true;page.keyword='USD';let scrolled=false;page.scroller={scrollTo(){scrolled=true;}};
page.settingsChanged('QAZ');assert.equal(page.keyword,'USD');
page.sheetClosed();await new Promise(resolve=>setImmediate(resolve));
assert.equal(page.keyword,'');assert.equal(scrolled,true);assert.equal(page.rows[0].code,'QAZ');
catalog.installCurrencySettings(oldProfiles,oldSettings);
page.workspace={currencySettings:{async load(){throw Error('read failed');}}};await page.openRates();assert(page.error.includes('币种设置读取失败'));assert.equal(page.loading,false);
console.log('PASS entry reload recovers custom catalog, new currencies sort first and clear stale search on sheet close, settings read errors remain visible');

// Base selection remains usable while a previous set of online quotes is still pending.
page.workspace=undefined;page.error='';page.active=true;page.showBaseSheet=false;page.baseCode='CNY';
const unfinished=[];service.quote=(from,to,date)=>new Promise(resolve=>unfinished.push(()=>resolve({from,to,date,rate:'999',source:'ECB'})));
const oldRead=page.reload();assert.equal(page.loading,true);await page.chooseBase();assert.equal(page.showBaseSheet,true);
service.quote=async(from,to,date)=>({from,to,date,rate:'3',source:'manual'});
await page.selectBase(CURRENCIES.findIndex(item=>item.code==='EUR'));assert.equal(page.baseCode,'EUR');assert.equal(page.loading,false);
unfinished.forEach(resolve=>resolve());await oldRead;assert(page.rows.every(row=>row.rate==='3'));assert(!page.rows.some(row=>row.code==='EUR'));
const selector=source.slice(source.indexOf('private baseSelector()'),source.indexOf('private rateRow('));
assert(!selector.includes('.enabled(!this.loading)'));
console.log('PASS base picker stays enabled during online loading and old base responses cannot overwrite the selection');
