import { TYPESCRIPT_PATH, hostText } from './host-env.mjs';
/** Production account-order SQL against isolated in-memory SQLite; never touches a device database. */
import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import readline from 'node:readline';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const ts = require(TYPESCRIPT_PATH);
function methods(file, names) {
  const raw = fs.readFileSync(file, 'utf8'), owner = raw.match(/(?:export )?struct (\w+)/)?.[1];
  const source = raw.replace(/(?:export )?struct /, 'class ');
  const tree = ts.createSourceFile('source.ts', source, ts.ScriptTarget.Latest, true);
  const cls = tree.statements.find(s => ts.isClassDeclaration(s) && (owner === undefined || s.name?.text === owner));
  return names.map(name => cls.members.find(m => ts.isMethodDeclaration(m) && m.name.getText(tree) === name).getText(tree)).join('\n');
}
function execute(source, globals = {}) {
  const ctx = { exports: {}, I18nText: { get: hostText }, ...globals };
  vm.runInNewContext(ts.transpileModule(source, { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText, ctx);
  return ctx.exports;
}
const worker = spawn('python3', ['-u', '-c', `
import sqlite3,json,sys
c=sqlite3.connect(':memory:',isolation_level=None)
for line in sys.stdin:
 try:
  p=json.loads(line);r=c.execute(p['sql'],p.get('args',[]));v=r.fetchall() if p['op']=='query' else r.rowcount
  print(json.dumps({'value':v}),flush=True)
 except Exception as e:print(json.dumps({'error':str(e)}),flush=True)
`]);
const pending = [];
readline.createInterface({ input: worker.stdout }).on('line', line => { const p = pending.shift(), r = JSON.parse(line); r.error ? p.reject(Error(r.error)) : p.resolve(r.value); });
const sql = (text, args = [], query = false) => new Promise((resolve, reject) => { pending.push({ resolve, reject }); worker.stdin.write(JSON.stringify({ sql: text, args, op: query ? 'query' : 'exec' }) + '\n'); });
class Predicates {
  constructor(table) { this.table = table; this.where = []; this.args = []; }
  equalTo(k, v) { this.where.push(k + '=?'); this.args.push(v); return this; }
  isNull(k) { this.where.push(k + ' IS NULL'); return this; }
}
let failUpdate = 0, updates = 0;
const db = {
  async querySql(text, args = []) { const rows = await sql(text, args, true); let index = -1; return { goToNextRow: () => ++index < rows.length, getString: i => String(rows[index][i]), getLong: i => Number(rows[index][i]), close() {} }; },
  async update(values, p) { if (++updates === failUpdate) throw Error('IO_ERROR'); const keys = Object.keys(values); return sql(`UPDATE ${p.table} SET ${keys.map(k => k + '=?')} WHERE ${p.where.join(' AND ')}`, [...Object.values(values), ...p.args]); }
};
let tail = Promise.resolve();
const session = { write(fn) { const work = tail.then(async () => { await sql('BEGIN'); try { const result = await fn(db); await sql('COMMIT'); return result; } catch (e) { await sql('ROLLBACK'); throw e; } }); tail = work.catch(() => {}); return work; } };
try {
  await sql('CREATE TABLE accounts(id TEXT PRIMARY KEY,revision INTEGER,sort_order INTEGER,updated_at_ms INTEGER,archived_at_ms INTEGER,deleted_at_ms INTEGER,balance_minor INTEGER)');
  for (const [id, archived, deleted, balance] of [['a', null, null, 123], ['b', null, null, -456], ['c', null, null, 789], ['archived', 9, null, 99], ['deleted', null, 9, 88]]) {
    await sql('INSERT INTO accounts VALUES(?,1,7,1,?,?,?)', [id, archived, deleted, balance]);
  }
  const { Repo } = execute('class Repo {' + methods('entry/src/main/ets/data/rdb/RdbAccountRepository.ets', ['reorder']) + '}exports.Repo=Repo;', { relationalStore: { RdbPredicates: Predicates } });
  const repo = new Repo(); repo.session = session;
  const initial = await sql('SELECT * FROM accounts ORDER BY id', [], true);
  const order = ['c', 'a', 'b'].map(id => ({ id, revision: 1 }));
  for (const invalid of [[], [order[0], order[0]], [{ id: 'a', revision: 0 }], [{ id: ' ', revision: 1 }], [{ id: 'a', revision: Number.MAX_SAFE_INTEGER }], [{ id: 'a', revision: 1.1 }]]) await assert.rejects(repo.reorder(invalid), /INVALID_ACCOUNT_ORDER/);
  for (const invalid of [order.slice(1), [...order, { id: 'archived', revision: 1 }], order.map(x => ({ ...x, revision: 2 })), order.map(x => x.id === 'c' ? { id: 'missing', revision: 1 } : x)]) await assert.rejects(repo.reorder(invalid), /ACCOUNT_CHANGED/);
  assert.deepEqual(await sql('SELECT * FROM accounts ORDER BY id', [], true), initial);
  failUpdate = 2; updates = 0; await assert.rejects(repo.reorder(order), /IO_ERROR/);
  assert.deepEqual(await sql('SELECT * FROM accounts ORDER BY id', [], true), initial, 'partial write must roll back');
  failUpdate = 0; updates = 0; await repo.reorder(order);
  assert.deepEqual(await sql('SELECT id,sort_order,revision FROM accounts WHERE archived_at_ms IS NULL AND deleted_at_ms IS NULL ORDER BY sort_order,id', [], true), [['c',0,2],['a',1,2],['b',2,2]]);
  assert.deepEqual(await sql("SELECT * FROM accounts WHERE id IN ('archived','deleted') ORDER BY id", [], true), initial.filter(r => ['archived','deleted'].includes(r[0])));
  assert.deepEqual(await sql('SELECT id,balance_minor FROM accounts ORDER BY id', [], true), initial.map(r => [r[0],r[6]]));
  await assert.rejects(repo.reorder(order), /ACCOUNT_CHANGED/);
  const current = order.map(x => ({ ...x, revision: 2 }));
  const concurrent = await Promise.allSettled([repo.reorder(current), repo.reorder(current.slice().reverse())]);
  assert.equal(concurrent.filter(x => x.status === 'fulfilled').length, 1);
  assert.equal(concurrent.filter(x => x.status === 'rejected').length, 1);
  console.log('PASS account-order validation/membership/revisions; SQLite rollback on partial failure; balances and archived/deleted rows unchanged; concurrent stale save rejected.');
} finally { worker.stdin.end(); }

const { Page } = execute('class Page {' + methods('entry/src/main/ets/components/AccountSortPage.ets', ['aboutToAppear','aboutToDisappear','accountsChanged','flushPendingAccountsChange','applyAccounts','dirty','move','finishDrag','closePage','save']) + '}exports.Page=Page;', { $r: x => x });
const page = new Page(); let closed = 0, saved = 0, calls = 0, answer = 0, fail = false;
Object.assign(page, { accounts: [{ id:'a',revision:1,archived:false },{ id:'b',revision:1,archived:false },{ id:'old',revision:1,archived:true }],
  saving:false,dragging:false,confirming:false,onRegisterBack: cb => { page.back = cb; },onClose: () => closed++,onSaved: () => saved++,
  getUIContext: () => ({ getPromptAction: () => ({ showDialog: async () => ({ index:answer }) }) }),
  workspace: { reorderAccounts: async order => { calls++; assert.deepEqual(Array.from(order,x=>x.id),['b','a']); if (fail) throw Error(); } } });
page.aboutToAppear(); assert.equal(page.rows.length,2); assert(!page.dirty());
page.move(-1,1); page.move(0,3); assert(!page.dirty());
page.move(0,1); assert(page.dirty()); assert.equal(page.accounts[0].id,'a');
await page.closePage(); assert.equal(closed,0); assert.equal(page.confirming,false);
answer=1; await page.closePage(); assert.equal(closed,1);
fail=true; await page.save(); assert.equal(saved,0); assert.equal(page.saving,false); assert(page.error); assert(page.dirty());
fail=false; await page.save(); assert.equal(saved,1); assert.equal(calls,2);
page.dragging=true; await page.save(); await page.closePage(); assert.equal(calls,2); assert.equal(closed,1);
page.dragging=false;
page.accounts = [{ id:'a',revision:2,archived:false },{ id:'b',revision:2,archived:false },{ id:'new',revision:1,archived:false }];
page.accountsChanged();
assert.deepEqual(Array.from(page.rows, item => item.id), ['b','a','new']);
assert.equal(page.rows.find(item => item.id === 'a').revision, 2);
assert(page.originalIds.includes('new'));
page.aboutToDisappear(); assert.equal(page.back(),false);
const clean = new Page();
Object.assign(clean, { accounts: [{ id:'a',revision:1,archived:false },{ id:'b',revision:1,archived:false }],
  saving:false,dragging:false,confirming:false,onRegisterBack: () => {},onClose: () => {},onSaved: () => {} });
clean.aboutToAppear();
clean.accounts = [{ id:'b',revision:2,archived:false },{ id:'a',revision:2,archived:false },{ id:'c',revision:1,archived:false }];
clean.accountsChanged();
assert.deepEqual(Array.from(clean.rows, item => item.id), ['b','a','c'], 'a clean page adopts the authoritative order');
assert.deepEqual(Array.from(clean.originalIds), ['b','a','c']);
assert(!clean.dirty());
assert.equal(clean.rows[0].revision, 2);
const deferred = new Page();
Object.assign(deferred, { accounts: [{ id:'a',revision:1,archived:false },{ id:'b',revision:1,archived:false }],
  saving:false,dragging:false,confirming:false,onRegisterBack: () => {},onClose: () => {},onSaved: () => {} });
deferred.aboutToAppear();
deferred.dragging = true;
deferred.accounts = [{ id:'a',revision:2,archived:false },{ id:'b',revision:2,archived:false }];
deferred.accountsChanged();
assert.equal(deferred.rows[0].revision, 1, 'a drag must not be interrupted by a background refresh');
deferred.finishDrag();
assert.equal(deferred.rows[0].revision, 2, 'the refresh is replayed after the drag ends');
assert.equal(deferred.dragging, false);
deferred.saving = true;
deferred.accounts = [{ id:'a',revision:3,archived:false },{ id:'b',revision:3,archived:false }];
deferred.accountsChanged();
assert.equal(deferred.rows[0].revision, 2, 'a save must not be interrupted by a background refresh');
deferred.saving = false;
deferred.flushPendingAccountsChange();
assert.equal(deferred.rows[0].revision, 3, 'the refresh is replayed after the save ends');
console.log('PASS production sort-page local move; live revisions preserve order; clean order adoption; deferred refresh; dirty/discard handling; drag guard; save failure retains order; success callback and system back registration.');

let menuOptions, menuTarget, menuOpened = 0, menuClosed = 0, sorts = 0, menuFails = false;
class Content { constructor(_ui, _builder, params) { this.params = params; this.disposed = 0; } dispose() { this.disposed++; } }
const { MenuPage } = execute('class MenuPage {' + methods('entry/src/main/ets/components/AccountsPage.ets', ['aboutToAppear','aboutToDisappear','closeMore','openMore']) + '}exports.MenuPage=MenuPage;', {
  ComponentContent: Content, wrapBuilder: x => x, accountMoreMenu() {}, Placement: { BottomRight: 1 }, $r: x => x,
  ApiInfo: { isLightSenseApiAvailable: () => false }
});
const menuPage = new MenuPage();
Object.assign(menuPage, { loading:false,error:'',overview:{accounts:[]},onSort:()=>sorts++,getUIContext:()=>({getPromptAction:()=>({
  openMenu:async(_content,target,options)=>{menuOpened++;menuOptions=options;menuTarget=target;if(menuFails)throw Error();},
  closeMenu:async()=>{menuClosed++;menuOptions.onDidDisappear();}
})}) });
menuPage.aboutToAppear(); await menuPage.openMore();
const first = menuPage.menuContent; assert.equal(menuTarget.id,'accounts-more');
await menuPage.openMore(); assert.equal(menuOpened,1);
first.params.onSort(); await new Promise(resolve=>setImmediate(resolve));
assert.equal(sorts,1);assert.equal(menuClosed,1);assert.equal(first.disposed,1);
await menuPage.openMore();const second=menuPage.menuContent;menuOptions.onDidDisappear();assert.equal(second.disposed,1);assert.equal(menuPage.menuContent,undefined);
menuFails=true;await menuPage.openMore();assert(menuPage.menuError);assert.equal(menuPage.menuContent,undefined);
menuFails=false;await menuPage.openMore();const last=menuPage.menuContent;menuPage.aboutToDisappear();await new Promise(resolve=>setImmediate(resolve));assert.equal(last.disposed,1);
console.log('PASS production anchored menu open/re-entry guard; sort action; dismissal/disposal; open failure and leave-page cleanup.');
const indexPath = 'entry/src/main/ets/pages/Index.ets';
class ClipRect {
  constructor(size) { this.size = size; }
  radius(radius) { this.corner = radius; return this; }
  offset(offset) { this.position = offset; return this; }
}
const { Root } = execute('class Root {' + methods(indexPath, [
  'onBackPress', 'detailAccount', 'openAccountDetail', 'closeAccountDetail', 'finishAccountDetailClose',
  'measureCardReveal', 'startAccountCardReveal', 'alignCardReveal', 'cardRevealClip', 'createCardRevealAnimator',
  'playAccountCardReveal', 'cancelAccountCardReveal',
  'openDetail', 'detailOriginFor', 'currentDetailOrigin', 'detailOriginIs',
  'measureEntryCardReveal', 'startEntryCardReveal', 'entryRevealFor', 'entrySourceCovered',
  'playEntryCardReveal', 'cancelEntryCardReveal', 'finishEntryCardReveal', 'finishEntryDetailClose', 'measureReceiptElementMotion',
  'measureReceiptAccountMotion', 'setEntryCardReveal', 'closeDetail',
]) + '}exports.Root=Root;', { RectShape: ClipRect, CARD_REVEAL_MS: 300, transferPurposeLabel: () => '转账',
  LedgerDataChange: { revision: () => 0 } });
const root = new Root(); let handled = 0;
Object.assign(root, { showAccountSort:true, accountSortBackHandler:()=>{handled++;return true;} });
assert.equal(root.onBackPress(),true);assert.equal(handled,1);assert.equal(root.showAccountSort,true);
root.accountSortBackHandler=()=>false;assert.equal(root.onBackPress(),true);assert.equal(root.showAccountSort,false);
console.log('PASS root system back delegates to account sorting and does not exit the app.');

const account = { id: 'shared-account' };
const rectangles = new Map([
  ['index-routed-page', { windowOffset: { x: 0, y: 24 }, size: { width: 400, height: 800 } }],
  ['account-row-shared-account', { windowOffset: { x: 16, y: 424 }, size: { width: 368, height: 80 } }],
  ['account-detail-summary-card', { windowOffset: { x: 16, y: 104 }, size: { width: 368, height: 210 } }],
]);
const animations = [];
Object.assign(root, {
  workspace: {}, supportPage: '', accountError: '', accountOverview: { accounts: [account] },
  accountTagBackHandler: () => false,
  getUIContext: () => ({
    px2vp: value => value,
    getComponentUtils: () => ({ getRectangleById: id => rectangles.get(id) || { size: { width: 0, height: 0 } } }),
    createAnimator: options => {
      const animation = { options, play() {}, cancel() { this.cancelled = true; } };
      animations.push(animation);
      return animation;
    },
  }),
});
root.openAccountDetail(account);
assert.equal(root.showAccountDetail, true);
assert.equal(root.detailAccountId, account.id);
assert.equal(root.accountRevealProgress, 0);
assert.equal(root.cardRevealClip(root.accountCardReveal, root.accountRevealProgress).size.width, 0, 'show the original row before the first frame');
root.startAccountCardReveal();
assert.equal(root.accountCardReveal.dy, 320, 'align the detail summary with the tapped card before expanding');
animations[0].onFrame(0.5);
const midpoint = root.cardRevealClip(root.accountCardReveal, root.accountRevealProgress);
assert.equal(midpoint.position.y, 200);
assert.equal(midpoint.size.height, 440);
assert.equal(midpoint.corner, 8);
animations[0].onFinish();
assert.equal(root.cardRevealClip(root.accountCardReveal, root.accountRevealProgress), undefined);
assert.equal(root.onBackPress(), true);
assert.equal(root.showAccountDetail, true, 'keep the live page mounted while its bounds shrink');
assert.equal(root.detailAccountId, account.id);
assert.equal(animations[1].options.begin, 1);
assert.equal(animations[1].options.end, 0);
animations[1].onFrame(0.5);
assert.equal(root.cardRevealClip(root.accountCardReveal, root.accountRevealProgress).size.height, midpoint.size.height);
assert.equal(root.onBackPress(), true);
root.openAccountDetail(account);
assert.equal(animations.length, 2, 'ignore repeated back and open while the card is returning');
animations[1].onFinish();
assert.equal(root.showAccountDetail, false);
assert.equal(root.detailAccountId, '');
root.openAccountDetail(account);
root.startAccountCardReveal();
animations[2].onFrame(0.25);
root.closeAccountDetail();
assert.equal(animations[2].cancelled, true);
assert.equal(animations[3].options.begin, 0.25, 'reverse from the current bounds if back interrupts the opening');
animations[3].onFinish();
root.openAccountDetail(account);
root.closeAccountDetail(false);
assert.equal(animations.length, 4, 'archiving skips the return to the removed row');
assert.equal(root.detailAccountId, '');
rectangles.get('account-row-shared-account').size.width = 0;
root.openAccountDetail(account);
assert.equal(root.showAccountDetail, true);
assert.equal(root.cardRevealClip(root.accountCardReveal, root.accountRevealProgress), undefined, 'a missing card layout must not leave the detail clipped');
root.closeAccountDetail();
assert.equal(animations.length, 4);

// Entry detail uses the same clip and timing, with independent animation state.
const entry = { id: 'entry-1', kind: 'transfer', accountId: 'a', accountName: '账户 A', toAccountId: 'b', toAccountName: '账户 B' };
rectangles.set('index-detail-viewport', rectangles.get('index-routed-page'));
rectangles.set(entry.id, { windowOffset: { x: 16, y: 424 }, size: { width: 368, height: 80 } });
Object.assign(root, {
  entryRevealProgress: 1, detailSourceCardId: '', detailRequest: 0,
  detailBackHandler: () => false, subpageOpen: () => false, workspace: { entryDetail: async () => entry },
});
const receiptArea = { width: 368, height: 480, globalPosition: { x: 16, y: 104 } };
rectangles.set('entry-detail-home-receipt-entry-1-icon',
  { windowOffset: { x: 176, y: 132 }, size: { width: 48, height: 48 } });
rectangles.set('ledger-category-disc-entry-1',
  { windowOffset: { x: 28, y: 400 }, size: { width: 48, height: 48 } });
rectangles.set('entry-detail-home-receipt-entry-1-amount',
  { windowOffset: { x: 150, y: 215 }, size: { width: 100, height: 40 } });
rectangles.set('home-receipt-entry-1-amount',
  { windowOffset: { x: 302, y: 410 }, size: { width: 64, height: 20 } });
for (const [id, x, y, width, height] of [
  ['entry-detail-home-receipt-entry-1-title', 179, 192, 42, 22],
  ['ledger-entry-title-entry-1', 92, 398, 36, 18],
  ['entry-detail-home-receipt-entry-1-from-account-icon', 251, 290, 18, 18],
  ['home-receipt-entry-1-from-account-a-icon', 248, 432, 14, 14],
  ['entry-detail-home-receipt-entry-1-from-account-name', 275, 290, 42, 18],
  ['home-receipt-entry-1-from-account-a-name', 265, 432, 32, 12],
  ['entry-detail-home-receipt-entry-1-to-account-name', 275, 318, 42, 18],
  ['home-receipt-entry-1-to-account-b-name', 323, 432, 32, 12],
]) { rectangles.set(id, { windowOffset: { x, y }, size: { width, height } }); }
const sourceElementIds = [...rectangles.keys()].filter(id => id.endsWith('-entry-1') ||
  id.startsWith('home-receipt-entry-1-')).filter(id => id !== entry.id);
for (const id of sourceElementIds) { rectangles.get(id).windowOffset.y += 40; }
const { Receipt } = execute('class Receipt {' + methods('entry/src/main/ets/components/EntryDetailPage.ets', [
  'receiptTranslation', 'receiptScale',
]) + '}exports.Receipt=Receipt;');
const receipt = new Receipt();
await root.openDetail(entry.id, false, 'home-receipt-' + entry.id, { title: '转账' });
assert.equal(root.entryRevealProgress, 0);
assert.equal(root.entrySourceCovered(), false, 'keep the source visible at the first frame');
root.startEntryCardReveal('bill-receipt-', receiptArea);
assert.equal(animations.length, 4, 'an underlying detail layer must not start the reveal');
root.startEntryCardReveal('home-receipt-', receiptArea);
assert.equal(root.entryCardReveal.dy, 320);
assert.equal(animations[4].options.duration, animations[0].options.duration);
const openingMotion = root.entryReceiptMotion;
receipt.receiptCardFraction = 1 - root.entryRevealProgress;
assert.equal(receipt.receiptTranslation(openingMotion.icon).x, -148, 'start at the source icon');
assert.equal(receipt.receiptScale(openingMotion.amount).x, 0.5, 'start the amount at card size');
assert.equal(receipt.receiptTranslation(openingMotion.title).x, -90);
assert.equal(receipt.receiptTranslation(openingMotion.fromAccount.name).x, -15);
assert.equal(receipt.receiptTranslation(openingMotion.toAccount.name).x, 43);

animations[4].onFrame(0.5);
assert.equal(root.cardRevealClip(root.entryCardReveal, root.entryRevealProgress).size.height, midpoint.size.height);
assert.equal(root.onBackPress(), true);
assert.equal(animations[4].cancelled, true);
assert.equal(animations[5].options.begin, 0.5, 'reverse from the current clip');
assert.equal(root.entryReceiptMotion, openingMotion, 'reverse the shared elements from their current positions');
receipt.receiptCardFraction = 1 - root.entryRevealProgress;
assert.equal(receipt.receiptTranslation(openingMotion.icon).x, -74);

assert.equal(root.showDetail, true);
animations[5].onFinish();
assert.equal(root.showDetail, false);

await root.openDetail(entry.id, false, 'home-receipt-' + entry.id, { title: '转账' });
root.startEntryCardReveal('home-receipt-', receiptArea);
animations[6].onFinish();
assert.equal(root.entrySourceCovered(), true);
assert.equal(root.entryReceiptMotion, undefined, 'clear element motion when the receipt reaches its natural layout');

// Simulate the list moving up after opening. Closing must measure its new position.
rectangles.get(entry.id).windowOffset.y = 384;
for (const id of sourceElementIds) { rectangles.get(id).windowOffset.y -= 40; }
root.closeDetail();
assert.equal(root.entryCardReveal.dy, 280, 'return to the latest card position after a list refresh');
assert.equal(root.entryReceiptMotion.icon.x, -148);
assert.equal(root.entryReceiptMotion.icon.y + root.entryCardReveal.dy, 268, 'icon lands at the card icon centre');
assert.equal(root.entryReceiptMotion.amount.x, 134);
assert.equal(root.entryReceiptMotion.amount.y + root.entryCardReveal.dy, 185, 'amount lands at the card amount centre');
assert.equal(root.entryReceiptMotion.amount.scale, 0.5, 'fit the amount without stretching the text');
assert.equal(root.entryReceiptMotion.title.x, -90, 'matching title lands at the card title centre');
assert.equal(root.entryReceiptMotion.fromAccount.icon.scale, 14 / 18);
assert.equal(root.entryReceiptMotion.fromAccount.name.x, -15);
assert.equal(root.entryReceiptMotion.toAccount.icon, undefined, 'missing icon does not prevent the account name moving');
assert.equal(root.entryReceiptMotion.toAccount.name.x, 43, 'incoming account uses its own slot');
animations[7].onFrame(0.5);
assert.equal(root.entrySourceCovered(), false, 'reveal the list while the receipt shrinks');
animations[7].onFinish();
assert.equal(root.entryReceiptMotion, undefined);

await root.openDetail(entry.id, false, 'home-receipt-' + entry.id);
root.startEntryCardReveal('home-receipt-', receiptArea);
animations[8].onFinish();
rectangles.get(entry.id).size.width = 0;
root.closeDetail();
assert.equal(animations.length, 9, 'skip the return if the source card has disappeared');
await root.openDetail(entry.id, false, 'home-receipt-' + entry.id);
assert.equal(root.entryRevealProgress, 1);
assert.equal(root.entryCardReveal, undefined, 'missing source layout must not clip the detail');
root.closeDetail(false);
assert.equal(root.showDetail, false);

rectangles.set('bill-receipt-entry-1', { windowOffset: { x: 16, y: 384 }, size: { width: 368, height: 80 } });
rectangles.set('bill-receipt-entry-1-title', rectangles.get('ledger-entry-title-entry-1'));
rectangles.set('entry-detail-bill-receipt-entry-1-title', rectangles.get('entry-detail-home-receipt-entry-1-title'));
rectangles.set('bill-receipt-entry-1-account-name', rectangles.get('home-receipt-entry-1-from-account-a-name'));
rectangles.set('entry-detail-bill-receipt-entry-1-from-account-name',
  rectangles.get('entry-detail-home-receipt-entry-1-from-account-name'));
await root.openDetail(entry.id, false, 'bill-receipt-' + entry.id, { title: '转账 (备注)', accountName: '账户 A' });
root.startEntryCardReveal('bill-receipt-', receiptArea);
animations[9].onFinish();
root.closeDetail();
assert.equal(root.entryReceiptMotion.title, undefined, 'do not animate a different title into place');
assert.equal(root.entryReceiptMotion.fromAccount.icon, undefined, 'bill rows show the account name only');
assert.equal(root.entryReceiptMotion.fromAccount.name.x, -15);
assert.equal(root.entryReceiptMotion.toAccount, undefined);
animations[10].onFinish();

// Regression: MenuItem.startIcon does not inherit text color for monochrome SVGs.
const menuSource = fs.readFileSync('entry/src/main/ets/components/AccountsPage.ets','utf8');
assert.match(fs.readFileSync(indexPath, 'utf8'), /\.clipShape\(this\.cardRevealClip\(this\.accountCardReveal, this\.accountRevealProgress\)\)/);
const menuBuilder = menuSource.slice(menuSource.indexOf('function accountSortMenuRow('),menuSource.indexOf('@Component'));
assert(!menuBuilder.includes('startIcon:'));
assert(menuBuilder.includes(".fillColor($r('app.color.xq_icon_primary'))"));
assert(menuBuilder.includes(".fontColor($r('app.color.xq_font_primary'))"));
assert(menuBuilder.includes('MenuItem(accountSortMenuRow)'));
assert(menuBuilder.includes('.constraintSize({ minHeight: 48 })'));
assert(menuBuilder.includes('.padding({ left: 12, right: 12, top: 8, bottom: 8 })'));
assert(menuBuilder.includes('.width(200).padding(4)'));
console.log('PASS sort menu adaptive icon color, native custom item, and minimum row size.');
