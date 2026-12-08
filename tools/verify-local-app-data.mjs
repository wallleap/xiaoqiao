import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';
import { createLoader, ETS_BASE } from './host-loader.mjs';
import { TYPESCRIPT_PATH, hostResource } from './host-env.mjs';

const ts = createRequire(import.meta.url)(TYPESCRIPT_PATH);

function serviceFixture(assetError) {
  const events = [];
  const files = new Map([
    ['/app/cache/attachment_cache', 'directory'],
    ['/app/cache/xiaoqiao-pdf-preview', 'link'],
    ['/app/cache/xiaoqiao-package-working', 'directory'],
    ['/app/files/ledger_assets', 'directory'],
    ['/app/database/ledger.db', 'file']
  ]);
  const remove = (operation, path) => {
    assert.ok(files.delete(path), 'only existing paths should be removed');
    events.push([operation, path]);
  };
  const load = createLoader({
    '@kit.CoreFileKit': { fileIo: {
      access: async path => files.has(path),
      lstat: async path => ({ isDirectory: () => files.get(path) === 'directory', isSymbolicLink: () => files.get(path) === 'link' }),
      rmdir: async path => remove('rmdir', path),
      unlink: async path => remove('unlink', path)
    } },
    '@kit.CryptoArchitectureKit': {},
    '@kit.ArkTS': {},
    '@kit.AssetStoreKit': { asset: {
      Tag: { SYNC_TYPE: 'sync' }, SyncType: { NEVER: 'never' }, ErrorCode: { NOT_FOUND: 24000002 },
      async remove(query) {
        events.push(['remove assets', [...query]]);
        if (assetError !== undefined) { throw assetError; }
      }
    } }
  });
  const service = load(ETS_BASE + '/data/settings/LocalAppData.ets');
  const context = {
    cacheDir: '/app/cache',
    getApplicationContext() {
      return { async clearUpApplicationData() { events.push(['native application reset']); } };
    }
  };
  return { service, context, events, files };
}

test('cache cleanup is confined to rebuildable previews and does not follow symlinks', async () => {
  const { service, context, events, files } = serviceFixture();
  await service.clearPreviewCache(context);
  await service.clearPreviewCache(context);
  assert.deepEqual(events, [
    ['rmdir', '/app/cache/attachment_cache'],
    ['unlink', '/app/cache/xiaoqiao-pdf-preview']
  ]);
  assert.equal(files.size, 3);
  await assert.rejects(service.clearPreviewCache({ cacheDir: '' }), /CACHE_DIRECTORY_UNAVAILABLE/);
});

test('full reset clears only app-local assets before asking HarmonyOS to clear the sandbox', async () => {
  for (const assetError of [undefined, { code: 24000002 }]) {
    const { service, context, events } = serviceFixture(assetError);
    await service.clearLocalAppData(context);
    assert.deepEqual(events, [['remove assets', [['sync', 'never']]], ['native application reset']]);
  }
  const failure = new Error('asset store unavailable');
  const { service, context, events } = serviceFixture(failure);
  await assert.rejects(service.clearLocalAppData(context), failure);
  assert.equal(events.length, 1);
});

test('the settings entry backs up or cancels without resetting, and requires both destructive choices', async () => {
  const source = readFileSync(ETS_BASE + '/components/SettingsPage.ets', 'utf8').replace('export struct', 'class');
  const tree = ts.createSourceFile('SettingsPage.ts', source, ts.ScriptTarget.ES2020, true);
  const component = tree.statements.find(node => ts.isClassDeclaration(node) && node.name?.text === 'SettingsPage');
  const methods = ['requestClearAppData', 'clearAppData'].map(name =>
    component.members.find(node => ts.isMethodDeclaration(node) && node.name.getText(tree) === name).getText(tree));
  const events = [];
  const sandbox = {
    exports: {}, $r: hostResource, Diag: { error() {} },
    clearLocalAppData: async () => { events.push('reset'); }
  };
  vm.runInNewContext(ts.transpileModule(
    'class Page { storageBusy = false; ' + methods.join('\n') + ' } exports.Page = Page;',
    { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText, sandbox);
  for (const [choices, expected] of [
    [[0], ['dialog']], [[1], ['dialog', 'backup']], [[2, 0], ['dialog', 'dialog']],
    [[2, 1], ['dialog', 'dialog', 'reset']]
  ]) {
    const page = new sandbox.exports.Page();
    const indices = choices.slice();
    page.onOpenLocalBackup = () => { events.push('backup'); };
    page.getUIContext = () => ({
      getHostContext: () => ({}),
      getPromptAction: () => ({
        async showDialog() { events.push('dialog'); return { index: indices.shift() }; }
      })
    });
    await page.requestClearAppData();
    assert.deepEqual(events.splice(0), expected);
    assert.equal(page.storageBusy, false);
  }
});

test('storage rows size to their content inside the settings scroll view', () => {
  const source = readFileSync(ETS_BASE + '/components/SettingsPage.ets', 'utf8');
  const row = source.match(/private storageAction\([\s\S]+?(?=  @Builder)/)?.[0];
  const card = source.match(/private storageSection\([\s\S]+?(?=  @Builder)/)?.[0];
  assert.ok(row && card);
  assert.match(row, /Row\(\{ space: 12 \}\)/);
  assert.match(row, /cellFeedbackEdge\(\)/);
  assert.match(row, /height\(52\)\.padding\(0\)\.borderRadius\(20\)\.clip\(true\)/);
  assert.deepEqual([...card.matchAll(/'settings-(?:attachment-cloud|clear-cache|clear-app-data)'/g)].map(match => match[0]),
    ["'settings-attachment-cloud'", "'settings-clear-cache'", "'settings-clear-app-data'"]);
});
