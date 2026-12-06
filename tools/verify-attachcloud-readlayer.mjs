/**
 * Host verification for the unified attachment read layer: local-first resolution, verified
 * cloud fallback, cache sharing, tamper and corruption hard-failures.
 *
 *   node tools/verify-attachcloud-readlayer.mjs
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash, createHmac, randomBytes, createCipheriv, createDecipheriv } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';
import { createLoader, ETS_BASE } from './host-loader.mjs';
import { TYPESCRIPT_PATH, hostI18nText, hostResource } from './host-env.mjs';

const load = createLoader();
const { resolveAttachment, materializeForPreview } = load(ETS_BASE + '/data/attachcloud/AttachmentReadLayer.ets');
const { AttachmentCloudStore, enqueue, markUploading, markUploaded, markRecycled } = load(ETS_BASE + '/data/attachcloud/AttachmentCloudStore.ets');

test('editing a ledger entry accepts retained cloud-only attachments and still verifies new local files', async () => {
  const ts = createRequire(import.meta.url)(TYPESCRIPT_PATH);
  const source = readFileSync(ETS_BASE + '/data/rdb/LedgerWorkspace.ets', 'utf8');
  const tree = ts.createSourceFile('LedgerWorkspace.ts', source, ts.ScriptTarget.Latest, true);
  const workspaceClass = tree.statements.find(node => ts.isClassDeclaration(node) && node.name?.text === 'LedgerWorkspace');
  const names = ['validateAttachmentFiles', 'updateExpense', 'updateIncome', 'updateTransfer', 'saveExpense'];
  const methods = names.map(name => workspaceClass.members.find(node =>
    ts.isMethodDeclaration(node) && node.name.getText(tree) === name).getText(tree));
  const imageHash = 'a'.repeat(64);
  const pdfHash = 'b'.repeat(64);
  const retained = { relativePath: 'images/' + imageHash + '.jpg', mimeType: 'image/jpeg', sha256: imageHash, bytes: 1024 };
  const added = { relativePath: 'documents/' + pdfHash + '.pdf', mimeType: 'application/pdf', sha256: pdfHash, bytes: 4096 };
  const verified = [];
  const commands = [];
  const context = {
    exports: {},
    RdbAttachmentLinks: { async load(_db, id) { return id === 'existing-entry' ? [retained] : []; } },
    LedgerResources: { async validate(path) {
      assert.equal(path, added.relativePath, 'retained original is no longer on disk');
      verified.push(path);
    } },
    BackupFiles: { async info() { return { sha256: added.sha256, bytes: added.bytes }; } },
  };
  vm.runInNewContext(ts.transpileModule(
    'class Workspace { ' + methods.join('\n') + ' } exports.Workspace = Workspace;',
    { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText, context);
  const workspace = new context.exports.Workspace();
  workspace.backup = { resources: { root: '/ledger' } };
  workspace.session = { read: action => action({}) };
  workspace.notifyAttachmentsCommitted = () => {};
  const persist = async (command, revision) => { commands.push({ command, revision }); };
  workspace.updater = { execute: persist };
  workspace.writer = { execute: persist };
  workspace.income = { update: persist };
  workspace.transfer = { update: persist };
  const command = { id: 'existing-entry', attachments: [retained, added] };
  for (const method of ['updateExpense', 'updateIncome', 'updateTransfer']) {
    await workspace[method](command, 2);
  }
  assert.deepEqual(commands, Array(3).fill({ command, revision: 2 }));
  assert.deepEqual(verified, Array(3).fill(added.relativePath));
  await assert.rejects(workspace.saveExpense(command), /retained original is no longer on disk/);
  await assert.rejects(workspace.updateExpense({ ...command, id: 'other-entry' }, 2), /retained original is no longer on disk/);
  await assert.rejects(workspace.updateExpense({ ...command, attachments: [{ ...added, bytes: 1 }] }, 2),
    /ATTACHMENT_RESOURCE_MISMATCH/);
  assert.equal(commands.length, 3);
});

test('detail preview shows a public link before attempting to read a local preview file', async () => {
  const source = readFileSync(ETS_BASE + '/components/EntryDetailPage.ets', 'utf8');
  assert.match(source, /Image\(this\.previewSource\)/);
  const methods = source.match(/  private async openImagePreview\([\s\S]+?(?=  private async materializeAttachment)/)?.[0];
  assert.ok(methods, 'image preview control methods exist on EntryDetailPage');
  const ts = createRequire(import.meta.url)(TYPESCRIPT_PATH);
  const context = { exports: {} };
  const pageSource = `class Page { previewRequest = 0; ${methods} } exports.Page = Page;`;
  vm.runInNewContext(ts.transpileModule(pageSource, { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText, context);
  const page = new context.exports.Page();
  const attachment = { sha256: 'a'.repeat(64), filePath: '/ledger/my-image.jpg' };
  const cdnUrl = 'https://static.example.com/attachments/' + attachment.sha256;
  const cachedPath = '/cache/my-image';
  let fileReads = 0;
  page.publicAttachmentLink = async () => cdnUrl;
  page.materializeAttachment = async () => {
    fileReads++;
    return { filePath: cachedPath };
  };
  page.showAttachmentThumbnail = () => {};
  const opening = page.openImagePreview(attachment);
  assert.equal(page.showAttachmentPreview, true);
  await opening;
  assert.equal(page.previewSource, cdnUrl);
  assert.equal(fileReads, 0);

  await page.imagePreviewFailed();
  assert.equal(page.previewSource, 'file://' + cachedPath);
  assert.equal(page.previewAttachment, attachment);
  assert.equal(fileReads, 1);
  await page.imagePreviewFailed();
  assert.equal(page.previewFailed, true);
  assert.equal(fileReads, 1);

  page.publicAttachmentLink = async () => '';
  await page.openImagePreview(attachment);
  assert.equal(page.previewSource, 'file://' + cachedPath);
  assert.equal(page.previewFailed, false);
  assert.equal(fileReads, 2);

  const closing = page.openImagePreview(attachment);
  page.showAttachmentPreview = false;
  await closing;
  assert.equal(fileReads, 2);
  assert.equal(page.previewSource, '');
});

test('detail thumbnail and prepared attachment share the verified download when the original is gone', async () => {
  const source = readFileSync(ETS_BASE + '/components/EntryDetailPage.ets', 'utf8');
  const methods = source.match(/  private async materializeAttachment\([\s\S]+?(?=  \/\*\* 系统 PDF)/)?.[0];
  assert.ok(methods, 'attachment resolution methods exist on EntryDetailPage');
  const ts = createRequire(import.meta.url)(TYPESCRIPT_PATH);
  const pageSource = `class Page {
    attachmentRequests = new Map();
    attachmentThumbnails = [];
    failedAttachmentPaths = [];
    loadingThumbnailPaths = [];
    getUIContext() { return { getHostContext: () => ({}) }; }
    ${methods}
  }
  exports.Page = Page;`;
  const attachment = { id: 'test-image', relativePath: 'images/test.png', sha256: 'a'.repeat(64),
    bytes: 8, mimeType: 'image/png', filePath: '/ledger/test.png' };
  const cachedPath = '/cache/test-image';
  let reads = 0;
  let finishDownload;
  const downloaded = new Promise(resolve => { finishDownload = resolve; });
  const context = { exports: {}, $r: hostResource, I18nText: hostI18nText,
    AttachmentCloudService: class {
      materialize(_context, sha256, path) {
        assert.equal(sha256, attachment.sha256);
        assert.equal(path, attachment.filePath);
        reads++;
        return downloaded;
      }
    } };
  vm.runInNewContext(ts.transpileModule(pageSource, { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText, context);
  const page = new context.exports.Page();
  const preview = page.prepareAttachment(attachment);
  const thumbnail = page.loadAttachmentThumbnail(attachment);
  assert.equal(page.loadingThumbnailPaths[0], attachment.filePath);
  finishDownload({ path: cachedPath, fromCloud: true });
  assert.equal((await preview).filePath, cachedPath);
  await thumbnail;
  assert.equal(reads, 1);
  assert.equal(page.attachmentThumbnailPath(attachment.filePath), cachedPath);
  assert.equal(page.loadingThumbnailPaths.length, 0);
  assert.equal(page.failedAttachmentPaths.length, 0);
});

test('home and editor thumbnails request the checked cloud file only after a local error while visible', async () => {
  const editor = readFileSync(ETS_BASE + '/components/ExpenseEditor.ets', 'utf8');
  const attachmentSection = editor.match(/private attachmentSection\(\) \{[\s\S]+?(?=  @Builder)/)?.[0];
  assert.ok(attachmentSection, 'editor attachment section exists');
  assert.match(attachmentSection, /LedgerImageThumbnail\(\{ localPath: attachment\.filePath, sha256: attachment\.sha256,/);
  assert.match(attachmentSection, /this\.removeAttachment\(attachment\.sha256\)/);
  const source = readFileSync(ETS_BASE + '/components/LedgerImageThumbnail.ets', 'utf8');
  const methods = source.match(/  private imageFailed\([\s\S]+?(?=  build\()/)?.[0];
  assert.ok(methods, 'thumbnail resolution methods exist');
  const ts = createRequire(import.meta.url)(TYPESCRIPT_PATH);
  const localPath = '/ledger/test.png';
  const cachedPath = '/cache/test-image';
  let reads = 0;
  const context = { exports: {}, AttachmentCloudService: class {
    async materialize(_context, sha256, path) {
      assert.equal(sha256, 'a'.repeat(64));
      assert.equal(path, localPath);
      reads++;
      return { path: cachedPath, fromCloud: true };
    }
  } };
  const tileSource = `class Tile {
    active = true;
    visible = false;
    cachedPath = '';
    getUIContext() { return { getHostContext: () => ({}) }; }
    ${methods}
  }
  exports.Tile = Tile;`;
  vm.runInNewContext(ts.transpileModule(tileSource, { compilerOptions: { target: ts.ScriptTarget.ES2020 } }).outputText, context);
  const tile = new context.exports.Tile();
  tile.localPath = localPath;
  tile.sha256 = 'a'.repeat(64);
  tile.imageFailed();
  assert.equal(reads, 0);
  tile.visible = true;
  await Promise.all([tile.resolveIfVisible(), tile.resolveIfVisible()]);
  assert.equal(reads, 1);
  assert.equal(tile.cachedPath, cachedPath);
});

const nodePrimitives = {
  async sha256(data) { return new Uint8Array(createHash('sha256').update(data).digest()); },
  async hmacSha256(key, data) { return new Uint8Array(createHmac('sha256', key).update(data).digest()); },
  async aesGcmEncrypt(key, nonce, plaintext, aad) {
    const cipher = createCipheriv('aes-256-gcm', key, nonce);
    cipher.setAAD(Buffer.from(aad));
    return new Uint8Array(Buffer.concat([cipher.update(plaintext), cipher.final(), cipher.getAuthTag()]));
  },
  async aesGcmDecrypt(key, nonce, ciphertext, aad) {
    const decipher = createDecipheriv('aes-256-gcm', key, nonce);
    decipher.setAAD(Buffer.from(aad));
    decipher.setAuthTag(Buffer.from(ciphertext.subarray(ciphertext.length - 16)));
    return new Uint8Array(Buffer.concat([decipher.update(ciphertext.subarray(0, ciphertext.length - 16)), decipher.final()]));
  },
  async randomBytes(n) { return new Uint8Array(randomBytes(n)); },
};

const sha256hex = (d) => createHash('sha256').update(d).digest('hex');

function fixture() {
  const files = new Map();
  const objects = new Map();
  const persistence = { async read() { return ''; }, async write() {} };
  const store = new AttachmentCloudStore(persistence);
  return {
    files, objects, store,
    ports: {
      files: {
        async exists(p) { return files.has(p); },
        async read(p) { const d = files.get(p); if (!d) throw new Error('missing'); return d; },
        async write(p, data) { files.set(p, new Uint8Array(data)); },
      },
      cacheDir: '/cache',
      objects: {
        async put(t, k, d) { objects.set(t + '/' + k, new Uint8Array(d)); },
        async get(t, k) { const d = objects.get(t + '/' + k); if (!d) throw new Error('S3_NOT_FOUND'); return d; },
      },
    },
  };
}

async function seedCloud(fx, content) {
  // Content-addressed plaintext: the object key is the content hash, the object is the bytes.
  const plain = new TextEncoder().encode(content);
  const hash = sha256hex(plain);
  fx.objects.set('cfg1/' + hash, plain);
  await fx.store.load();
  await fx.store.update((doc) => enqueue(doc, hash, plain.byteLength, 'cfg1', 'custom', hash, 1));
  await fx.store.update((doc) => markUploading(doc, hash, 2));
  await fx.store.update((doc) => markUploaded(doc, hash, plain.byteLength, hash, 3));
  await fx.store.update((doc) => markRecycled(doc, hash, 4));
  return { hash, plain };
}

test('local original wins and is hash-verified', async () => {
  const fx = fixture();
  const content = new TextEncoder().encode('local bytes');
  const hash = sha256hex(content);
  fx.files.set('ledger/x', content);
  const result = await resolveAttachment(nodePrimitives, fx.ports, fx.store, hash, 'ledger/x');
  assert.equal(result.fromCloud, false);
  assert.deepEqual([...result.bytes], [...content]);
  fx.files.set('ledger/x', new TextEncoder().encode('corrupted!'));
  await assert.rejects(resolveAttachment(nodePrimitives, fx.ports, fx.store, hash, 'ledger/x'), /CLOUD_CORRUPT/);
});

test('missing local file falls back to verified cloud plaintext', async () => {
  const fx = fixture();
  const { hash, plain } = await seedCloud(fx, 'cloud attachment bytes');
  const result = await resolveAttachment(nodePrimitives, fx.ports, fx.store, hash, 'ledger/gone');
  assert.equal(result.fromCloud, true);
  assert.deepEqual([...result.bytes], [...plain]);
});

test('unavailable when neither local nor uploaded', async () => {
  const fx = fixture();
  await fx.store.load();
  await assert.rejects(resolveAttachment(nodePrimitives, fx.ports, fx.store, 'ab'.repeat(32), 'ledger/gone'), /CLOUD_UNAVAILABLE/);
});

test('tampered cloud object rejected through content-hash pinning', async () => {
  const fx = fixture();
  const { hash } = await seedCloud(fx, 'sensitive bytes');
  for (const key of fx.objects.keys()) { fx.objects.get(key)[7] ^= 1; }
  await assert.rejects(resolveAttachment(nodePrimitives, fx.ports, fx.store, hash, 'ledger/gone'));
});

test('preview materialization caches shared copies by content hash', async () => {
  const fx = fixture();
  const { hash, plain } = await seedCloud(fx, 'preview me');
  const first = await materializeForPreview(nodePrimitives, fx.ports, fx.store, hash, 'ledger/gone');
  assert.equal(first.path, '/cache/' + hash);
  assert.equal(first.fromCloud, true);
  // Second call: cache hit without touching objects again
  fx.objects.get = async () => { throw new Error('must not refetch'); };
  const second = await materializeForPreview(nodePrimitives, fx.ports, fx.store, hash, 'ledger/gone');
  assert.equal(second.path, first.path);
  assert.deepEqual([...fx.files.get('/cache/' + hash)], [...plain]);
});

test('preview prefers the original path when the local file exists', async () => {
  const fx = fixture();
  const content = new TextEncoder().encode('here');
  fx.files.set('ledger/here', content);
  const result = await materializeForPreview(nodePrimitives, fx.ports, fx.store, sha256hex(content), 'ledger/here');
  assert.equal(result.path, 'ledger/here');
  assert.equal(result.fromCloud, false);
});
