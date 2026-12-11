import { TYPESCRIPT_PATH } from './host-env.mjs';
import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const ts = require(TYPESCRIPT_PATH);
const source = fs.readFileSync(new URL('../entry/src/main/ets/components/PrepaidPage.ets', import.meta.url), 'utf8');
const tree = ts.createSourceFile('page.ts', source.replace('export struct', 'class'), ts.ScriptTarget.Latest, true);
const cls = tree.statements.find(ts.isClassDeclaration);
function method(name) {
  const member = cls.members.find(x => ts.isMethodDeclaration(x) && x.name.getText(tree) === name);
  assert(member, name);
  return member.getText(tree);
}
const code = ts.transpileModule('class Actions {' + method('openInitialAction') + method('openForm') + method('closePage') +
  method('detailMenu') + method('timeline') + method('isLatestEvent') + method('eventAccountText') +
  '}\nexports.Actions=Actions;', { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText;
const strings = JSON.parse(fs.readFileSync(new URL('../entry/src/main/resources/base/element/string.json', import.meta.url), 'utf8')).string;
const context = { exports: {}, setTimeout, clearTimeout, util: { generateRandomUUID: () => 'new-event' }, prepaidToday: () => '2026-11-20',
  $r: (key) => key, I18nText: { get: (key) => strings.find((item) => item.name === key.slice('app.string.'.length))?.value || '' } };
vm.runInNewContext(code, context);
function fixture(remaining = '100') {
  const page = new context.exports.Actions();
  Object.assign(page, { initialProjectId: 'p', initialAction: 'consume', active: true, loading: false, working: false, error: '', accounts: [], categories: [], incomeCategories: [], spendingNatures: [], scroller:{scrollTo(){}}, detail: { project: { id: 'p', remainingMinor: remaining, revision: 7, currencyId: 'CNY' }, events: [] }, showForm: false, resetRates() {}, onInitialActionHandled() { this.handled = true; }, async reload() { assert(this.handled); } });
  return page;
}
for (const action of ['consume', 'refund', 'fund', 'edit']) {
  const page = fixture(); page.initialAction = action;
  await page.openInitialAction(); assert.equal(page.action, action); assert.equal(page.formRevision, 7); assert.equal(page.showForm, true);
}
for (const action of ['consume', 'refund']) {
  const page = fixture('0'); page.initialAction = action;
  await page.openInitialAction(); assert.equal(page.showForm, false); assert(page.message.includes('余额'));
}
for (const failure of ['read-error', 'closed', 'wrong-project']) {
  const page = fixture(); page.reload = async () => { if (failure === 'read-error') page.error = 'failed'; if (failure === 'closed') page.active = false; if (failure === 'wrong-project') page.detail.project.id = 'other'; };
  await page.openInitialAction(); assert.equal(page.showForm, false);
}
for (const action of ['view', '', 'create', 'invalid']) { const page = fixture(); page.initialAction = action; await page.openInitialAction(); assert.equal(page.showForm, false); }
console.log('PASS 预付款入口：最新版本表单、核销退款零余额拦截、读取失败/页面关闭/项目不符拦截、查看流水及一次性操作回调');

const index = fs.readFileSync(new URL('../entry/src/main/ets/pages/Index.ets', import.meta.url), 'utf8');
const mainRoute = index.slice(index.indexOf('  private prepaidPage()'), index.indexOf('  private backupRestorePage()'));
const accountRoute = index.slice(index.indexOf('  private detailPrepaidPage()'), index.indexOf('  private detailAdjustmentHistoryPage()'));
assert.match(mainRoute, /returnToCaller:\s*this\.prepaidProjectId\.length\s*>\s*0/);
assert.match(accountRoute, /returnToCaller:\s*true/);

for (const returnToCaller of [true, false]) {
  let returned = 0;
  const page = fixture();
  Object.assign(page, { returnToCaller, showForm: true, onClose: () => { returned++; } });
  page.working = true;
  page.closePage();
  assert.equal(page.showForm, true);
  page.working = false;
  page.closePage();
  assert.equal(page.showForm, false);
  assert.equal(returned, 0);
  assert(page.detail);
  page.closePage();
  if (returnToCaller) {
    assert.equal(returned, 1, 'A directly opened project returns to its caller');
  } else {
    assert.equal(returned, 0, 'A project opened from a list returns to that list first');
    assert.equal(page.detail, undefined);
    page.closePage();
    assert.equal(returned, 1);
  }
}
console.log('PASS 预付款返回：直接打开返回来源，列表打开返回列表，已打开的操作面板优先关闭。');

const detailPage = fixture();
detailPage.handled = true;
const [edit, refresh] = detailPage.detailMenu().map(item => item.content);
assert(edit.isEnabled && refresh.isEnabled);
edit.action();
assert.equal(detailPage.action, 'edit');
let refreshed = false;
detailPage.reload = async () => { refreshed = true; };
refresh.action();
assert(refreshed);
for (const flag of ['loading', 'working']) {
  detailPage[flag] = true;
  assert(detailPage.detailMenu().every(item => !item.content.isEnabled));
  detailPage[flag] = false;
}

const payment = { id: 'fund', kind: 'fund', amountMinor: '9989', cashMinor: '9989',
  accountCurrencyId: 'CNY', accountName: '微信零钱' };
const refund = { ...payment, id: 'refund', kind: 'refund', cashMinor: '1100',
  accountCurrencyId: 'USD', accountName: '外币账户' };
detailPage.money = (minor, currency) => currency === 'CNY' ? '99.89' : '11.00';
assert.equal(detailPage.eventAccountText(payment, 'CNY'), '微信零钱');
assert.equal(detailPage.eventAccountText({ ...payment, accountName: '' }, 'CNY'), '付款 99.89 CNY');
assert.equal(detailPage.eventAccountText({ ...payment, amountMinor: '10000' }, 'CNY'), '微信零钱 · 付款 99.89 CNY');
assert.equal(detailPage.eventAccountText(refund, 'CNY'), '外币账户 · 到账 11.00 USD');
detailPage.detail.events = [payment, refund];
assert.equal(detailPage.timeline()[0].id, 'refund');
assert(!detailPage.isLatestEvent('fund'));
assert(detailPage.isLatestEvent('refund'));
detailPage.detail.events.pop();
assert(detailPage.isLatestEvent('fund'));
assert(!detailPage.isLatestEvent('refund'));
detailPage.detail = undefined;
assert.equal(detailPage.detailMenu().length, 0);
assert(!detailPage.isLatestEvent('fund'));
console.log('PASS 预付款详情：编辑和刷新入口、忙碌态、同币种重复金额、多币种实收及最新流水判定。');
