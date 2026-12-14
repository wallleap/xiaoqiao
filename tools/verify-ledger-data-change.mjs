import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { ETS_BASE, createLoader } from './host-loader.mjs';
import { TYPESCRIPT_PATH } from './host-env.mjs';
import { createRequire } from 'node:module';
import vm from 'node:vm';
const require = createRequire(import.meta.url);
const ts = require(TYPESCRIPT_PATH);

const load = createLoader();
const { LedgerDataChange } = load(ETS_BASE + '/data/rdb/LedgerDataChange.ets');
const { ledgerEntryRenderKey } = load(ETS_BASE + '/presentation/ledger/LedgerOverview.ets');

const start = LedgerDataChange.revision();
let first = 0;
let second = 0;
const firstListener = () => { first++; };
const secondListener = () => { second++; throw new Error('listener failure'); };
LedgerDataChange.subscribe(firstListener);
LedgerDataChange.subscribe(secondListener);

LedgerDataChange.publish();
assert.equal(LedgerDataChange.revision(), start + 1);
assert.equal(first, 1);
assert.equal(second, 1);

LedgerDataChange.unsubscribe(firstListener);
LedgerDataChange.publish();
assert.equal(LedgerDataChange.revision(), start + 2);
assert.equal(first, 1);
assert.equal(second, 2);

LedgerDataChange.unsubscribe(secondListener);

const baseEntry = { id: 'entry-1', title: 'Lunch', category: 'Food', account: 'Cash', date: '2026-12-14',
  time: '12:00', income: false, minor: '1000', grossMinor: '1000', discountMinor: '0', icon: { id: 'icon' } };
const baseKey = ledgerEntryRenderKey(baseEntry);
assert.notEqual(baseKey, ledgerEntryRenderKey({ ...baseEntry, minor: '2000' }));
assert.notEqual(baseKey, ledgerEntryRenderKey({ ...baseEntry, tags: ['Work'], tagIds: ['tag-1'] }));
assert.notEqual(ledgerEntryRenderKey({ ...baseEntry, tags: ['a,b'] }),
  ledgerEntryRenderKey({ ...baseEntry, tags: ['a', 'b'] }),
  'array fields must not collide when user text contains the old separator');
assert.notEqual(baseKey, ledgerEntryRenderKey({ ...baseEntry, fx: { currencyId: 'USD', paidMinor: '200',
  grossMinor: '200', discountMinor: '0', bookMinor: '1400', accountCurrencyId: 'USD', accountMinor: '200' } }));

const session = readFileSync(ETS_BASE + '/data/rdb/RdbSession.ets', 'utf8');
assert.match(session, /this\.store\.commit\(\);\s*\n\s*if \(notify\) \{ LedgerDataChange\.publish\(\); \}/,
  'a successful commit must publish the ledger data revision');

// Exercise the real session against a tiny store double: publish only after commit,
// never after rollback, and stay silent for explicitly unobserved maintenance writes.
const sessionLoad = createLoader({ '@kit.ArkData': { relationalStore: {} } });
const SessionDataChange = sessionLoad(ETS_BASE + '/data/rdb/LedgerDataChange.ets').LedgerDataChange;
const { RdbSession } = sessionLoad(ETS_BASE + '/data/rdb/RdbSession.ets');
let committed = false;
let rolledBack = false;
const store = {
  async executeSql() {},
  async execute() { return 1; },
  beginTransaction() { committed = false; rolledBack = false; },
  commit() { committed = true; },
  rollBack() { rolledBack = true; }
};
const writeSession = RdbSession.forStore(store);
let published = 0;
let committedWhenPublished = false;
const sessionListener = () => { published++; committedWhenPublished = committed; };
SessionDataChange.subscribe(sessionListener);
assert.equal(await writeSession.write(async () => 'ok'), 'ok');
assert.equal(published, 1);
assert.equal(committedWhenPublished, true, 'publish must happen after commit');
await assert.rejects(writeSession.write(async () => { throw new Error('boom'); }), /boom/);
assert.equal(rolledBack, true);
assert.equal(published, 1, 'a rolled-back write must not wake the UI');
await writeSession.write(async () => undefined, false);
assert.equal(published, 1, 'maintenance writes can opt out of notification');
SessionDataChange.unsubscribe(sessionListener);

const index = readFileSync(ETS_BASE + '/pages/Index.ets', 'utf8');
assert.match(index, /LedgerDataChange\.subscribe\(this\.ledgerChangeListener\)/);
assert.match(index, /LedgerDataChange\.unsubscribe\(this\.ledgerChangeListener\)/);
assert.match(index, /LedgerDataChange\.revision\(\) !== dataRevision/,
  'a commit during a load must schedule a trailing reload');
assert.match(index, /LedgerDataChange\.revision\(\) > this\.lastLoadedRevision/,
  'coalesced reloads must skip revisions already loaded by a targeted refresh');
assert.match(index, /this\.detailRefreshRequest\+\+/, 'closing or reopening a receipt must cancel stale detail reads');
assert.match(index, /@State private detailOrigin: string = '';/, 'only the source page may mount a receipt');
assert.match(index, /private detailOriginIs\(source: string\): boolean/,
  'kept-alive tabs must not each mount their own receipt reader');
assert.match(index, /this\.showDetail && this\.detailOriginIs\('home-receipt-'\)/);
assert.match(index, /this\.showDetail && this\.detailOriginIs\('bill-receipt-'\)/);
assert.match(index, /this\.showDetail && this\.detailOriginIs\('search-receipt-'\)/);
const statistics = readFileSync(ETS_BASE + '/components/StatisticsPage.ets', 'utf8');
assert.match(statistics, /this\.refreshOpenEntries\(\);/, 'statistics must refresh an open category/tag sheet');
assert.match(statistics, /entry\.amountMinor\)/, 'statistics entry keys must include mutable amounts');
assert.match(statistics, /this\.barMaximum\(\)\.toString\(\)/,
  'trend bars must rebuild when another bucket changes the shared height scale');
const detail = readFileSync(ETS_BASE + '/components/EntryDetailPage.ets', 'utf8');
assert.match(detail, /@Prop @Watch\('refreshTokenChanged'\) refreshToken/);
assert.match(detail, /private refreshTokenChanged\(\): void \{[\s\S]*this\.onRefresh\(\);/,
  'background refresh must not reuse the retry path that clears the receipt');
assert.match(index, /private async refreshOpenDetail\(\): Promise<void>/);
assert.match(index, /onRefresh: \(\) => \{ this\.refreshOpenDetail\(\); \}/);

for (const file of ['BudgetPage.ets', 'InstallmentDetailPage.ets', 'AccountAdjustmentHistoryPage.ets']) {
  const source = readFileSync(ETS_BASE + '/components/' + file, 'utf8');
  assert.match(source, /@Prop @Watch\(/, file + ' must reload after a committed ledger write');
}
const budget = readFileSync(ETS_BASE + '/components/BudgetPage.ets', 'utf8');
assert.match(budget, /private totalDirty: boolean = false;/, 'budget drafts must survive background refreshes');
assert.match(budget, /if \(!this\.totalDirty\)/, 'budget load must not overwrite an edited total');
const installment = readFileSync(ETS_BASE + '/components/InstallmentDetailPage.ets', 'utf8');
assert.match(installment, /private async refreshFromDataChange\(\): Promise<void>/);
assert.match(installment, /await this\.load\(\);\s*\n\s*if \(this\.loadError\.length > 0/,
  'installment refresh must load the plan before candidates');
assert.match(installment, /reconcileSelectedCandidate\(\)/, 'installment refresh must reconcile stale selections');
const history = readFileSync(ETS_BASE + '/components/AccountAdjustmentHistoryPage.ets', 'utf8');
assert.match(history, /if \(more && \(this\.loading \|\| this\.next === undefined\)\) \{ return; \}/,
  'a full adjustment-history refresh must supersede paging');

const prepaid = readFileSync(ETS_BASE + '/components/PrepaidPage.ets', 'utf8');
assert.match(prepaid, /@Prop @Watch\('refreshTokenChanged'\) refreshToken/);
assert.match(prepaid, /private pendingRefresh: boolean = false;/, 'prepaid refresh must not race its initial load');
assert.match(prepaid, /JSON\.stringify\(\[event\.id, event\.kind, event\.amountMinor/,
  'prepaid timeline rows must rebuild when an event is edited');
assert.match(index, /PrepaidPage\(\{\s*\n\s*refreshToken: this\.ledgerVersion/);
assert.match(index, /PrepaidPage\(\{ returnToCaller: true,\s*\n\s*refreshToken: this\.ledgerVersion/);
const search = readFileSync(ETS_BASE + '/components/LedgerSearchPage.ets', 'utf8');
assert.match(search, /@Prop accounts: AccountProfile\[\] = \[\];/,
  'search account filters must follow refreshed account profiles');
assert.match(statistics, /item\.tag\.name/, 'tag ranking keys must include the mutable tag name');
assert.match(index, /String\(view\.headTop\)/, 'home row keys must include header spacing changes');
assert.match(index, /@State @Watch\('syncRecordSource'\) private accountOverview/,
  'home rows must rebuild when account profiles refresh');
assert.match(index, /private accountRenderKey\(\): string/,
  'home row keys must include account avatar/name data resolved at render time');

const accountDetail = readFileSync(ETS_BASE + '/components/AccountDetailPage.ets', 'utf8');
assert.match(accountDetail, /JSON\.stringify\(\[item\.id, item\.occurredAtMs/,
  'account statement rows must rebuild for time, counterparty and icon edits');
assert.match(accountDetail, /this\.transactionColorSelection\]\)/,
  'account statement rows must rebuild when transaction colors change');
const adjustmentHistory = readFileSync(ETS_BASE + '/components/AccountAdjustmentHistoryPage.ets', 'utf8');
assert.match(adjustmentHistory, /item\.occurredAtMs\]\)/, 'adjustment rows must rebuild for timestamp edits');

const bill = readFileSync(ETS_BASE + '/components/BillDetailsPage.ets', 'utf8');
assert.match(bill, /ledgerEntryRenderKey\(entry\) \+ ':' \+ this\.transactionColorSelection/,
  'bill rows must rebuild when transaction colors change');
assert.match(bill, /cell\.expenseMinor \+ ':' \+\s*\n\s*this\.transactionColorSelection/,
  'bill calendar cells must rebuild when transaction colors change');
const searchList = readFileSync(ETS_BASE + '/components/LedgerSearchPage.ets', 'utf8');
assert.match(searchList, /ledgerEntryRenderKey\(entry\) \+ ':' \+ this\.transactionColorSelection/,
  'search rows must rebuild when transaction colors change');
assert.match(prepaid, /this\.transactionColorSelection\]\)/,
  'prepaid timeline rows must rebuild when transaction colors change');
assert.match(statistics, /this\.barMaximum\(\)\.toString\(\) \+ ':' \+ this\.transactionColorSelection/,
  'statistics bars must rebuild when transaction colors change');

const bookList = readFileSync(ETS_BASE + '/components/BookList.ets', 'utf8');
assert.match(bookList, /book\.revision/, 'book rows must rebuild when a book revision changes');

const sortPage = readFileSync(ETS_BASE + '/components/AccountSortPage.ets', 'utf8');
assert.match(sortPage, /@Prop @Watch\('accountsChanged'\) accounts/,
  'account sort rows must follow refreshed account revisions');
assert.match(sortPage, /private accountsChanged\(\): void/,
  'account sort must keep local order while refreshing revisions');
assert.match(sortPage, /private pendingAccountsChange: boolean = false;/, 'sort refreshes during a drag/save must be replayed');
assert.match(sortPage, /if \(!this\.dirty\(\)\) \{\s*\n\s*this\.rows = live;/, 'a clean sort page must adopt the authoritative order');

const editor = readFileSync(ETS_BASE + '/components/AccountEditor.ets', 'utf8');
assert.match(editor, /@Prop refreshToken: number = 0;/, 'account editor must forward live refresh state');
assert.match(editor, /@Prop original: AccountProfile \| undefined = undefined;/,
  'account editor must keep the draft revision baseline');
assert.match(editor, /@Prop liveAccount: AccountProfile \| undefined = undefined;/,
  'account editor must display the live account row separately from its draft baseline');
assert.match(editor, /private metadataUnchanged\(original: AccountProfile, live: AccountProfile\): boolean/);
assert.match(editor, /private saveRevision\(\): number/,
  'a balance-only refresh may rebase the revision, but metadata conflicts must remain');
assert.match(editor, /AccountAdjustmentHistoryPage\(\{ account: this\.currentAccount\(\), workspace: this\.workspace, refreshToken: this\.refreshToken/,
  'adjustment history opened from the editor must follow committed writes');
assert.match(index, /AccountEditor\(\{ workspace: this\.workspace, original: this\.editingAccount, liveAccount: this\.editingAccountLive,/);
assert.match(index, /liveAccount: this\.editingAccountLive/,
  'a background account refresh must update the live editor row');
assert.match(index, /this\.editingAccountLive = refreshed;/);
assert.doesNotMatch(index, /this\.editingAccount = refreshed;/,
  'a background refresh must not advance the open draft baseline');

const deletionStart = index.indexOf('  private async refreshAfterDeletion(');
const deletionEnd = index.indexOf('  private openAccount(', deletionStart);
assert.notEqual(deletionStart, -1);
assert.notEqual(deletionEnd, -1);
const deletion = index.slice(deletionStart, deletionEnd);
assert.match(deletion, /workspace\.transactionColors\(ledger\.bookId\)/,
  'post-delete refresh must rebuild transaction colors');
assert.match(deletion, /workspace\.books\(\)/, 'post-delete refresh must re-read book metadata');
assert.match(deletion, /refreshAccountOverview\(workspace\)/,
  'post-delete refresh must re-read account balances');
assert.match(deletion, /workspace\.prepaidProjects\(\)/,
  'post-delete refresh must re-read prepaid counts');
assert.match(deletion, /Math\.max\(this\.lastLoadedRevision, dataRevision\)/,
  'only a complete targeted refresh may advance the loaded revision');
assert.match(deletion, /if \(failed && request === this\.ledgerLoadRequest\) \{\s*\n\s*\/\/[\s\S]*this\.loadLedger\(\);/,
  'a failed targeted refresh must fall back to a full read');
const loadStart = index.indexOf('  private async loadLedger(');
const loadEnd = index.indexOf('  private async openBookSheet(', loadStart);
const loadBody = index.slice(loadStart, loadEnd);
assert.ok(loadBody.indexOf('this.lastLoadedRevision = Math.max') > loadBody.indexOf('workspace.prepaidProjects()'),
  'the loaded revision must be acknowledged only after every root slice');
assert.match(index, /this\.ledgerLoadRequest\+\+;\s*\n\s*this\.accountOverviewRequest\+\+;\s*\n\s*this\.usageRequest\+\+;\s*\n\s*this\.myOperationRequest\+\+;/,
  'leaving the page must invalidate every in-flight root read');
const confirmDeleteStart = index.indexOf('  private async confirmDelete(');
const confirmDelete = index.slice(confirmDeleteStart, index.indexOf('  private budgetProgress()', confirmDeleteStart));
assert.doesNotMatch(confirmDelete, /Promise\.all\(\[this\.refreshAfterDeletion/,
  'account refresh must not run twice after a delete');

assert.match(installment, /if \(this\.working \|\| this\.linking\) \{ this\.refreshPending = true; return; \}/,
  'installment refresh requests during an operation must be replayed');
assert.match(installment, /private finishWorking\(\): void/);
assert.match(installment, /private finishLinking\(\): void/);
const reconcileStart = installment.indexOf('  private reconcileSelectedCandidate(');
const reconcile = installment.slice(reconcileStart, installment.indexOf('  private selectCandidate(', reconcileStart));
assert.doesNotMatch(reconcile, /this\.linkAmountText = this\.amountText\(/,
  'a background plan refresh must not rewrite the user amount draft');
assert.match(prepaid, /if \(this\.working \|\| this\.loading\) \{ this\.pendingRefresh = true; return; \}/,
  'prepaid refresh requests during a load or save must be replayed');
assert.match(prepaid, /private flushPendingRefresh\(\): void/);
assert.match(prepaid, /if \(!value\) \{ this\.flushPendingRefresh\(\); \}/);

const exportPage = readFileSync(ETS_BASE + '/components/LedgerExportPage.ets', 'utf8');
assert.match(exportPage, /@Prop @Watch\('refreshTokenChanged'\) refreshToken/);
assert.match(exportPage, /@Prop accountProfiles: AccountProfile\[\] = \[\];/,
  'export account filters must follow refreshed profiles');
assert.match(exportPage, /const books = \(await this\.workspace\.books\(\)\)\.filter/,
  'export book filters must be re-read on every refresh');
assert.match(exportPage, /private selectedExportAccountIds: string\[\] = \[\];/,
  'export account selections must survive renames by tracking account ids');
assert.match(exportPage, /this\.selectedExportAccountIds\.filter\(\(id: string\) => accountIds\.includes\(id\)\)/,
  'export account selections must reconcile against refreshed account ids');
assert.match(exportPage, /private pendingRefresh: boolean = false;/,
  'a commit during an export read must be replayed instead of dropped');
assert.match(exportPage, /private refreshTokenChanged\(\): void/,
  'export previews must follow committed writes instead of a stale cached range');
assert.match(exportPage, /request !== this\.rangeRequest/, 'superseded export range reads must not overwrite newer data');
assert.match(index, /LedgerExportPage\(\{\s*\n\s*workspace: this\.workspace,\s*\n\s*refreshToken: this\.ledgerVersion/);

function structMethods(file, structName, names) {
  const raw = readFileSync(file, 'utf8');
  const source = raw.replace('export struct ' + structName, 'class ' + structName);
  const tree = ts.createSourceFile('source.ts', source, ts.ScriptTarget.Latest, true);
  const cls = tree.statements.find(statement => ts.isClassDeclaration(statement) && statement.name?.text === structName);
  return names.map(name => cls.members.find(member => ts.isMethodDeclaration(member) && member.name.getText(tree) === name)
    .getText(tree)).join('\n');
}
const exportClass = 'class ExportPage {' + structMethods(ETS_BASE + '/components/LedgerExportPage.ets', 'LedgerExportPage',
  ['reconcileExportAccountSelection', 'applyAccountSelection', 'allExportAccountIds', 'isExportAccountSelected',
    'toggleExportAccount', 'toggleAllExportAccounts', 'invertExportAccountSelection']) + '}exports.ExportPage=ExportPage;';
const exportContext = { exports: {}, $r: value => value, I18nText: { format: (value, count) => value + ':' + count } };
vm.runInNewContext(ts.transpileModule(exportClass, { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText,
  exportContext);
const ExportPage = exportContext.exports.ExportPage;
const exportState = new ExportPage();
exportState.applyExportFilters = () => {};
exportState.snapshot = { accounts: [{ id: 'a', name: 'Cash', currencyId: 'CNY' }, { id: 'b', name: 'Bank', currencyId: 'CNY' }] };
exportState.reconcileExportAccountSelection(['a', 'b'], false);
assert.deepEqual(exportState.selectedExportAccountIds, ['a', 'b']);
assert.deepEqual(exportState.exportAccountNames, ['Cash', 'Bank']);
exportState.snapshot.accounts[0].name = 'Wallet';
exportState.reconcileExportAccountSelection(['a', 'b'], true);
assert.deepEqual(exportState.exportAccountNames, ['Wallet', 'Bank'], 'a rename keeps an all-selected account selected');
exportState.toggleExportAccount('a');
exportState.reconcileExportAccountSelection(['a', 'b'], false);
assert.deepEqual(exportState.selectedExportAccountIds, ['b'], 'a partial selection survives a rename');
assert.deepEqual(exportState.exportAccountNames, ['Bank']);
exportState.toggleAllExportAccounts();
assert.deepEqual(exportState.selectedExportAccountIds, ['a', 'b']);
exportState.invertExportAccountSelection();
assert.deepEqual(exportState.selectedExportAccountIds, []);
console.log('PASS export account selection by id survives rename; partial/all/invert selection stays consistent');
console.log('PASS live refresh: commit revision, listener cleanup, trailing reload, open sheets, detail and row identities');
