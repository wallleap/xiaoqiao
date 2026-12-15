/** Restore is a full data replacement: it must publish and must not report a skipped refresh as success. */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';
import { ETS_BASE } from './host-loader.mjs';
import { TYPESCRIPT_PATH } from './host-env.mjs';

const require = createRequire(import.meta.url);
const ts = require(TYPESCRIPT_PATH);

const localBackup = readFileSync(ETS_BASE + '/data/rdb/LocalLedgerBackup.ets', 'utf8');
const backupPackage = readFileSync(ETS_BASE + '/data/backup/LedgerBackupPackage.ets', 'utf8');
const index = readFileSync(ETS_BASE + '/pages/Index.ets', 'utf8');
const localPage = readFileSync(ETS_BASE + '/components/LocalBackupRestorePage.ets', 'utf8');
const davPage = readFileSync(ETS_BASE + '/components/WebDavBackupPage.ets', 'utf8');
const cloudPage = readFileSync(ETS_BASE + '/components/HuaweiCloudPage.ets', 'utf8');

function classMethodText(raw, className, name) {
  const tree = ts.createSourceFile(className + '.ts', raw, ts.ScriptTarget.Latest, true);
  const declaration = tree.statements.find(node => ts.isClassDeclaration(node) && node.name?.text === className);
  return declaration.members.find(member => ts.isMethodDeclaration(member) && member.name.getText(tree) === name)
    .getText(tree);
}

assert.match(localBackup, /import \{ LedgerDataChange \} from '\.\/LedgerDataChange';/,
  'the database restore leg must publish the process-wide data revision');
const restoreStart = localBackup.indexOf('  async restore(resources?: BackupResourceSwap): Promise<void> {');
const restoreEnd = localBackup.indexOf('  /** Called before exposing a newly opened store', restoreStart);
assert.notEqual(restoreStart, -1);
assert.notEqual(restoreEnd, -1);
const restoreBody = localBackup.slice(restoreStart, restoreEnd);
const commitRead = restoreBody.lastIndexOf('await this.session.read(');
const publish = restoreBody.lastIndexOf('LedgerDataChange.publish();');
const cleanup = restoreBody.lastIndexOf('removeTemporary(this.candidate)');
assert.ok(publish > commitRead && publish > cleanup,
  'restore must publish only after the exclusive database/resource task has completed');
assert.doesNotMatch(restoreBody.slice(0, publish), /catch[\s\S]*LedgerDataChange\.publish\(\)/,
  'rollback paths must not publish a data revision');

const localRestoreMethods = ['restore', 'recover'].map(name =>
  classMethodText(localBackup, 'LocalLedgerBackup', name)).join('\n');
const localRestoreCode = ts.transpileModule(
  `class LocalLedgerBackup { ${localRestoreMethods} }\nexports.LocalLedgerBackup = LocalLedgerBackup;`,
  { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText;

function localRestoreHarness(failure = '') {
  let pending = false;
  let committed = false;
  let invalidated = false;
  let checks = 0;
  const published = [];
  const fs = {
    access: async () => pending,
    stat: async () => ({ size: 16 }),
    rename: async (from, to) => {
      if (to === 'pending') { pending = true; }
      if (from === 'pending' && to === 'previous') { pending = false; }
    }
  };
  const context = {
    exports: {}, fs, MAX_BACKUP_BYTES: 1024,
    LedgerDataChange: { publish: () => { published.push(committed); } },
    Diag: { error: () => undefined }
  };
  vm.runInNewContext(localRestoreCode, context);
  const Local = context.exports.LocalLedgerBackup;
  const preview = { books: 1, entries: 2, accounts: 3 };
  Local.schema = async () => 'schema';
  Local.check = async () => {
    checks++;
    if (failure === 'postCheck' && checks === 2) { throw new Error('POST_CHECK_FAILED'); }
  };
  Local.preview = async () => preview;
  Local.syncFile = async () => undefined;
  Local.removeTemporary = async () => undefined;
  const db = {
    backup: async () => undefined,
    restore: async path => {
      if (path === 'pending') {
        if (failure === 'recover') { throw new Error('RECOVER_FAILED'); }
        committed = false;
        return;
      }
      if (failure === 'restore' || failure === 'recover') { throw new Error('RESTORE_FAILED'); }
      committed = true;
    }
  };
  const instance = Object.assign(new Local(), {
    prepared: true, prefix: 'prefix', pending: 'pending', candidate: 'candidate', previous: 'previous',
    inspectCandidate: async () => {
      if (failure === 'inspect') { throw new Error('INSPECT_FAILED'); }
      return preview;
    },
    session: {
      read: async work => work(db),
      invalidate: () => { invalidated = true; }
    }
  });
  return { instance, published, isInvalidated: () => invalidated };
}

const restored = localRestoreHarness();
await restored.instance.restore();
assert.deepEqual(Array.from(restored.published), [true],
  'a committed database replacement must publish exactly once after the write finishes');
assert.equal(restored.isInvalidated(), false);

for (const failure of ['inspect', 'restore', 'postCheck']) {
  const failed = localRestoreHarness(failure);
  await assert.rejects(failed.instance.restore(), /INSPECT_FAILED|BACKUP_RESTORE_ROLLED_BACK/);
  assert.equal(failed.published.length, 0, failure + ' must not publish a data revision');
  assert.equal(failed.isInvalidated(), false);
}
const unrecoverable = localRestoreHarness('recover');
await assert.rejects(unrecoverable.instance.restore(), /BACKUP_RECOVERY_REQUIRED/);
assert.equal(unrecoverable.published.length, 0, 'an unrecoverable rollback must not publish a data revision');
assert.equal(unrecoverable.isInvalidated(), true);

const packageStart = backupPackage.indexOf('  async restore(): Promise<void> {');
const packageEnd = backupPackage.indexOf('  /** Runs inside LocalLedgerBackup', packageStart);
assert.notEqual(packageStart, -1);
assert.notEqual(packageEnd, -1);
const packageRestore = backupPackage.slice(packageStart, packageEnd);
assert.match(packageRestore, /try \{ await BackupFiles\.remove\(this\.stage\); \}\s*\n\s*catch \(error\) \{ Diag\.error/,
  'staging cleanup after a committed package restore must not turn success into failure');

const packageRestoreCode = ts.transpileModule(
  `class LedgerBackupPackage { ${classMethodText(backupPackage, 'LedgerBackupPackage', 'restore')} }\n` +
  'exports.LedgerBackupPackage = LedgerBackupPackage;',
  { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText;
const packageContext = {
  exports: {}, cleanupFailures: [], logs: [],
  BackupFiles: { remove: async () => { packageContext.cleanupFailures.push('stage'); throw new Error('CLEANUP_FAILED'); } },
  Diag: { error: (...args) => { packageContext.logs.push(args); } }
};
vm.runInNewContext(packageRestoreCode, packageContext);
const Package = packageContext.exports.LedgerBackupPackage;

let packageCommitted = false;
const packageInstance = Object.assign(new Package(), {
  prepared: true, stage: 'stage', inspect: async () => undefined,
  database: { restore: async () => { packageCommitted = true; } }
});
await packageInstance.restore();
assert.equal(packageCommitted, true);
assert.equal(packageInstance.prepared, false);
assert.equal(packageContext.cleanupFailures.length, 1);
assert.equal(packageContext.logs.length, 1, 'staging cleanup failure must be logged, not rethrown');

const failedPackage = Object.assign(new Package(), {
  prepared: true, stage: 'stage', inspect: async () => undefined,
  database: { restore: async () => { throw new Error('DATABASE_RESTORE_FAILED'); } }
});
await assert.rejects(failedPackage.restore(), /DATABASE_RESTORE_FAILED/);
assert.equal(packageContext.logs.length, 2, 'cleanup must still be attempted after a failed restore');

assert.match(index, /private async loadLedger\(afterRestore: boolean = false\): Promise<boolean>/,
  'loadLedger must report whether its request actually applied');
assert.match(index, /const followingCurrentPeriod = this\.selectedMonth\.length === 0 \|\|[\s\S]*?this\.selectedMonth === MonthlyBudget\.monthForDate\(this\.todayText\(\), this\.ledger\?\.monthStartDay \|\| 1\);/,
  'restore must distinguish the current period from a deliberately browsed month');
assert.match(index, /const month = bookChanged \|\| \(afterRestore && followingCurrentPeriod\)/,
  'a same-book restore with a changed cycle must reposition only the current-period view');
const restoreCallbacks = index.match(/onRestored: async \(\): Promise<boolean> => this\.refreshAfterRestore\(\)/g) || [];
assert.equal(restoreCallbacks.length, 3, 'local, WebDAV and Huawei Cloud must share the restore refresh path');
assert.match(index, /private async reloadLedgerAfterRestore\(\): Promise<boolean> \{[\s\S]*for \(let attempt = 0; attempt < 3; attempt\+\+\)[\s\S]*const applied = await this\.loadLedger\(true\);[\s\S]*if \(applied && this\.accountError\.length === 0 && this\.usageError\.length === 0\) \{ return true; \}/,
  'a superseded restore refresh must retry until one load wins');
assert.match(index, /catch \(error\) \{\s*\n\s*\/\/ Currency catalog refresh must not block the committed restore[\s\S]*?\n\s*\}\s*\n\s*const applied = await this\.reloadLedgerAfterRestore\(\);/,
  'currency catalog failure must not skip the committed database refresh');
assert.match(index, /if \(!applied\) \{[\s\S]*this\.ledger = undefined; this\.recordRows = \[\]; this\.books = \[\];/,
  'a failed restore refresh must not keep pre-restore amounts visible');
assert.match(index, /this\.personalNetMinor = ''; this\.personalNetError = '';/,
  'a failed restore refresh must clear the personal net value that renders before its error');
assert.match(index, /AccountsPage\(\{ overview: this\.accountOverview, loading: this\.loading, error: this\.accountError \|\| this\.loadError,/,
  'the accounts tab must show a root read failure instead of rendering zero assets');

for (const [name, source] of [['local', localPage], ['WebDAV', davPage], ['Huawei Cloud', cloudPage]]) {
  assert.match(source, /try \{ refreshed = await this\.onRestored\(\); \}\s*\n\s*catch \(error\) \{ Diag\.error/,
    name + ' page must separate refresh failure from a committed restore');
}

const source = ts.createSourceFile('Index.ts', index.replace('struct Index', 'class Index'),
  ts.ScriptTarget.Latest, true);
const indexClass = source.statements.find(node => ts.isClassDeclaration(node) && node.name?.text === 'Index');
const methods = ['refreshAfterRestore', 'reloadLedgerAfterRestore'].map(name =>
  indexClass.members.find(member => ts.isMethodDeclaration(member) && member.name.getText(source) === name)
    .getText(source)).join('\n');
const errors = [];
const context = {
  exports: {}, clearTimeout, setTimeout,
  LedgerKind: { All: 0 },
  Diag: { error: (...args) => errors.push(args) },
  I18nText: { get: value => String(value) },
  $r: value => value,
};
vm.runInNewContext(ts.transpileModule(`exports.Page = class { ${methods} }`,
  { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText, context);
const Page = context.exports.Page;

let tagBatchExited = false;
const page = Object.assign(new Page(), {
  ledgerLoadRequest: 0, kind: 'income', account: 'cash', selectedTagIds: ['tag'], keyword: 'old',
  pendingAccount: 'cash', pendingTagIds: ['tag'], activeSwipeId: 'entry', loadError: '', accountError: 'old-account-error',
  usageError: 'old-usage-error', accountOverviewRequest: 4, usageRequest: 5, myOperationRequest: 6,
  detailRequest: 2, detailRefreshRequest: 3,
  accountOverviewLoading: true, usageLoading: true, detailLoading: true,
  personalNetMinor: '9999', personalNetError: 'old-net-error',
  showDetail: false, ledger: { old: true }, recordRows: [{ id: 'old' }], books: [{ id: 'old' }],
  accountOverview: { old: true }, usage: { old: true }, prepaidCount: 2, pendingPrepaidCount: 1,
  workspace: { currencySettings: { load: async () => { throw new Error('CURRENCY_REFRESH_FAILED'); } } },
  exitTagBatch: () => { tagBatchExited = true; },
  reloadLedgerAfterRestore: async () => true,
});
assert.equal(await page.refreshAfterRestore(), true,
  'a committed restore must still refresh when the currency catalog reload fails');
assert.equal(page.ledgerLoadRequest, 1, 'restore must invalidate loads that started before the replacement');
assert.equal(page.accountOverviewRequest, 5, 'restore must invalidate pre-replacement account reads');
assert.equal(page.usageRequest, 6, 'restore must invalidate pre-replacement usage reads');
assert.equal(page.myOperationRequest, 7, 'restore must invalidate pre-replacement operation counts');
assert.equal(page.detailRequest, 3, 'restore must invalidate a receipt opened against the old data');
assert.equal(page.detailRefreshRequest, 4, 'restore must invalidate an in-flight receipt refresh');
assert.equal(page.accountOverviewLoading, false);
assert.equal(page.usageLoading, false);
assert.equal(page.detailLoading, false);
assert.equal(page.personalNetMinor, '', 'a restore refresh must not reuse the pre-restore net value');
assert.equal(page.personalNetError, '');
assert.equal(tagBatchExited, true);
assert.equal(page.kind, 0);
for (const name of ['account', 'keyword', 'pendingAccount', 'activeSwipeId']) { assert.equal(page[name], ''); }
assert.deepEqual(Array.from(page.selectedTagIds), []);
assert.deepEqual(Array.from(page.pendingTagIds), []);
assert.equal(errors.length, 1, 'the non-fatal currency failure must be logged');

let loads = 0;
const retryPage = Object.assign(new Page(), { loadError: '' });
const retryArguments = [];
const retryPageState = Object.assign(retryPage, { accountError: '', usageError: '' });
retryPageState.loadLedger = async (afterRestore) => { loads++; retryArguments.push(afterRestore); return loads === 2; };
assert.equal(await retryPage.reloadLedgerAfterRestore(), true);
assert.equal(loads, 2, 'one superseded load is retried');
assert.deepEqual(retryArguments, [true, true], 'every restore retry must keep the restored-period rule');

loads = 0;
const failedPage = Object.assign(new Page(), { loadError: '', accountError: '', usageError: '' });
failedPage.loadLedger = async () => { loads++; failedPage.loadError = 'FAILED'; return false; };
assert.equal(await failedPage.reloadLedgerAfterRestore(), false);
assert.equal(loads, 1, 'a real read failure is not retried as a request race');

loads = 0;
const partialPage = Object.assign(new Page(), { loadError: '', accountError: '', usageError: '' });
partialPage.loadLedger = async () => {
  loads++;
  if (loads === 1) { partialPage.usageError = 'USAGE_FAILED'; return true; }
  partialPage.usageError = '';
  return true;
};
assert.equal(await partialPage.reloadLedgerAfterRestore(), true);
assert.equal(loads, 2, 'a partial slice failure must retry the full restore refresh');

loads = 0;
const stillPartialPage = Object.assign(new Page(), { loadError: '', accountError: '', usageError: '' });
stillPartialPage.loadLedger = async () => {
  loads++;
  stillPartialPage.usageError = 'USAGE_FAILED';
  return true;
};
assert.equal(await stillPartialPage.reloadLedgerAfterRestore(), false);
assert.equal(loads, 3, 'persistent partial failures must not be reported as a complete refresh');

const failedRefresh = Object.assign(new Page(), {
  ledgerLoadRequest: 0, kind: 0, account: '', selectedTagIds: [], keyword: '',
  pendingAccount: '', pendingTagIds: [], activeSwipeId: '', loadError: '', accountError: '', usageError: '',
  accountOverviewRequest: 0, usageRequest: 0, myOperationRequest: 0,
  detailRequest: 0, detailRefreshRequest: 0,
  accountOverviewLoading: true, usageLoading: true, detailLoading: true,
  personalNetMinor: '9999', personalNetError: 'old-net-error', myOperationCounts: { old: true },
  showDetail: false, ledger: { old: true }, recordRows: [{ id: 'old' }], books: [{ id: 'old' }],
  accountOverview: { old: true }, usage: { old: true }, prepaidCount: 2, pendingPrepaidCount: 1,
  workspace: { currencySettings: { load: async () => undefined } },
  exitTagBatch: () => undefined, reloadLedgerAfterRestore: async () => false,
});
assert.equal(await failedRefresh.refreshAfterRestore(), false);
assert.equal(failedRefresh.ledger, undefined);
assert.deepEqual(Array.from(failedRefresh.recordRows), []);
assert.deepEqual(Array.from(failedRefresh.books), []);
assert.equal(failedRefresh.accountOverview, undefined);
assert.equal(failedRefresh.usage, undefined);
assert.equal(failedRefresh.personalNetMinor, '');
assert.equal(failedRefresh.personalNetError, '');
assert.equal(failedRefresh.myOperationCounts, undefined);
assert.equal(failedRefresh.accountOverviewLoading, false);
assert.equal(failedRefresh.usageLoading, false);
assert.equal(failedRefresh.detailLoading, false);
assert.equal(failedRefresh.loadError, 'app.string.idx_7');

console.log('PASS restore publishes only after commit, rollback/cleanup stay non-fatal, and every restore refreshes live slices');
