import { TYPESCRIPT_PATH, hostResource, hostI18nText } from './host-env.mjs';
/** Production summary UI-state and async refresh checks; no native runtime/device access. */
import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const ts = require(TYPESCRIPT_PATH);
function execute(source) {
  // Production state helpers now resolve labels through I18nText; the host table supplies the zh-Hans text.
  const context = { exports: {}, $r: hostResource, I18nText: hostI18nText, Diag: { error() {} },
    require: id => { assert.match(id, /\/I18nText$/); return { I18nText: hostI18nText }; } };
  const code = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 } }).outputText;
  vm.runInNewContext(code, context);
  return context.exports;
}
const { summaryValue } = execute(fs.readFileSync('entry/src/main/ets/presentation/profile/PersonalSummaryState.ets', 'utf8'));
for (const value of ['1', '0', '0.00']) {
  assert.equal(summaryValue(value, false, ''), '—');
  assert.equal(summaryValue(value, false, '失败'), '读取失败');
  assert.equal(summaryValue(value, true, ''), value);
  assert.equal(summaryValue(value, true, '失败'), value);
}
const source = fs.readFileSync('entry/src/main/ets/pages/Index.ets', 'utf8');
const from = source.indexOf('  private async refreshUsage('), to = source.indexOf('  private async refreshAfterDeletion(', from);
const { Refresh } = execute('class Refresh {' + source.slice(from, to) + '}\nexports.Refresh=Refresh;');
const page = new Refresh();
Object.assign(page, { usage: undefined, usageLoading: false, usageError: '', usageRequest: 0,
  accountOverviewLoading: false, accountOverviewRequest: 0, accountError: '', personalNetMinor: '', personalNetError: '' });
let resolveUsage;
const usage = page.refreshUsage({ bookId: () => 'home', usageSummary: () => new Promise(resolve => { resolveUsage = resolve; }) });
assert.equal(page.usageLoading, true); assert.equal(page.usage, undefined);
resolveUsage({ firstEntryDate: '2025-11-09', entryCount: '1825' }); await usage;
assert.equal(page.usageLoading, false); assert.equal(page.usage.entryCount, '1825');
await page.refreshUsage({ bookId: () => 'home', usageSummary: async () => { throw new Error('read failed'); } });
assert.equal(page.usage.entryCount, '1825'); assert(page.usageError.length > 0);
const usageError = page.usageError;
const usageRetry = page.refreshUsage({ bookId: () => 'home', usageSummary: async () => ({ firstEntryDate: '', entryCount: '0' }) });
assert.equal(page.usageError, usageError);
await usageRetry;
assert.equal(page.usage.entryCount, '0'); assert.equal(page.usageError, '');
let resolveNet;
page.personalNetMinor = '10000';
const net = page.refreshAccountOverview({ bookId: () => 'home', accountOverview: () => new Promise(resolve => { resolveNet = resolve; }) });
assert.equal(page.accountOverviewLoading, true); assert.equal(page.personalNetMinor, '10000');
resolveNet({ netMinor: '12345', valuationMissing: [] }); await net;
assert.equal(page.personalNetMinor, '12345'); assert.equal(page.accountOverviewLoading, false);
await page.refreshAccountOverview({ bookId: () => 'home', accountOverview: async () => ({ netMinor: '', valuationMissing: ['USD', 'EUR'] }) });
assert.equal(page.personalNetMinor, '12345'); assert(page.personalNetError.includes('USD')); assert(page.personalNetError.includes('EUR'));
await page.refreshAccountOverview({ bookId: () => 'home', accountOverview: async () => { throw new Error('database'); } });
assert.equal(page.personalNetMinor, '12345'); assert(page.personalNetError.includes('读取失败'));
const netError = page.personalNetError;
const netRetry = page.refreshAccountOverview({ bookId: () => 'home', accountOverview: async () => ({ netMinor: '0' }) });
assert.equal(page.personalNetError, netError);
await netRetry;
assert.equal(page.personalNetMinor, '0'); assert.equal(page.personalNetError, ''); assert.equal(page.accountError, '');

let resolveSlowUsage;
let resolveFastUsage;
const slowUsage = page.refreshUsage({ bookId: () => 'home',
  usageSummary: () => new Promise(resolve => { resolveSlowUsage = resolve; }) });
const fastUsage = page.refreshUsage({ bookId: () => 'home',
  usageSummary: () => new Promise(resolve => { resolveFastUsage = resolve; }) });
resolveFastUsage({ firstEntryDate: '', entryCount: '2' }); await fastUsage;
resolveSlowUsage({ firstEntryDate: '', entryCount: '1' }); await slowUsage;
assert.equal(page.usage.entryCount, '2');
assert.equal(page.usageLoading, false);

let resolveSlowNet;
let resolveFastNet;
const slowNet = page.refreshAccountOverview({ bookId: () => 'home',
  accountOverview: () => new Promise(resolve => { resolveSlowNet = resolve; }) });
const fastNet = page.refreshAccountOverview({ bookId: () => 'home',
  accountOverview: () => new Promise(resolve => { resolveFastNet = resolve; }) });
resolveFastNet({ netMinor: '222', valuationMissing: [] }); await fastNet;
resolveSlowNet({ netMinor: '111', valuationMissing: [] }); await slowNet;
assert.equal(page.personalNetMinor, '222');
assert.equal(page.accountOverviewLoading, false);
console.log('PASS 首次计算/保留旧值更新/失败原因/重试成功/零值/缺失汇率/异步完成自动替换');

// ArkUI builder condition dependencies must read decorated properties at the use site.
const profileSource = fs.readFileSync('entry/src/main/ets/components/LocalBackupPage.ets', 'utf8');
const stat = profileSource.slice(profileSource.indexOf('  private personalStat('), profileSource.indexOf('  private memberBadgeContour('));
assert(stat.includes('private personalStat(kind: number)'));
assert(!stat.includes('loading: boolean'));
assert(!stat.includes('summaryStatus'));
assert.equal(stat.match(/\bText\(/g)?.length, 2, 'a value and its label are the only two rows');
assert(stat.includes('kind === 2 ? this.netError : this.usageError'));
for (const kind of [0, 1, 2]) assert(profileSource.includes('this.personalStat(' + kind + ')'));
assert.match(profileSource, /if \(this\.usageError\.length > 0\) \{[\s\S]*?\.enabled\(!this\.usageLoading\)/);
assert.match(profileSource, /if \(this\.netError\.length > 0\) \{[\s\S]*?\.enabled\(!this\.netLoading\)/);
console.log('PASS 三项只显示数值和标签，异常详情及重试入口保留至刷新成功');
