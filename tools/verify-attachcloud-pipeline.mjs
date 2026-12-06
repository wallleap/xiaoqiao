/**
 * Host verification for the upload pipeline: the upload-verify-recycle contract, failure
 * preservation of originals, tamper rejection, dedupe, restart recovery and download integrity.
 *
 *   node tools/verify-attachcloud-pipeline.mjs
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash, createHmac, randomBytes, createCipheriv, createDecipheriv } from 'node:crypto';
import { createLoader, ETS_BASE } from './host-loader.mjs';

const load = createLoader();
const pipe = load(ETS_BASE + '/data/attachcloud/AttachmentCloudPipeline.ets');
const store = load(ETS_BASE + '/data/attachcloud/AttachmentCloudStore.ets');
const { uploadOne, drainQueue, downloadOne, enqueueWithKeys, scanDedupe } = pipe;
const { deriveObjectKey } = load(ETS_BASE + '/data/attachcloud/AttachmentCrypto.ets');
const { AttachmentCloudStore, findRecord } = store;

const nodePrimitives = {
  async sha256(data) { return new Uint8Array(createHash('sha256').update(data).digest()); },
  async hmacSha256(key, data) { return new Uint8Array(createHmac('sha256', key).update(data).digest()); },
  async aesGcmEncrypt(key, nonce, plaintext, aad) {
    const cipher = createCipheriv('aes-256-gcm', key, nonce);
    cipher.setAAD(Buffer.from(aad));
    const body = Buffer.concat([cipher.update(plaintext), cipher.final()]);
    return new Uint8Array(Buffer.concat([body, cipher.getAuthTag()]));
  },
  async aesGcmDecrypt(key, nonce, ciphertext, aad) {
    const decipher = createDecipheriv('aes-256-gcm', key, nonce);
    decipher.setAAD(Buffer.from(aad));
    decipher.setAuthTag(Buffer.from(ciphertext.subarray(ciphertext.length - 16)));
    return new Uint8Array(Buffer.concat([decipher.update(ciphertext.subarray(0, ciphertext.length - 16)), decipher.final()]));
  },
  async randomBytes(n) { return new Uint8Array(randomBytes(n)); },
};

function sha256hex(data) { return createHash('sha256').update(data).digest('hex'); }
const RECOVERY = new Uint8Array(32).fill(7);

function fixture() {
  const files = new Map();
  const objects = new Map();
  const behavior = { failPut: false };
  const writes = [];
  const persistence = { async read() { return writes[writes.length - 1] ?? ''; }, async write(c) { writes.push(c); } };
  const cloudStore = new AttachmentCloudStore(persistence);
  let now = 1000;
  const ports = {
    files: {
      async readPlaintext(path) { const data = files.get(path); if (!data) throw new Error('CLOUD_FILE_MISSING'); return data; },
      async deletePlaintext(path) { files.delete(path); },
    },
    objects: {
      async put(target, key, data) { if (behavior.failPut) throw new Error('S3_NETWORK'); objects.set(target + '/' + key, new Uint8Array(data)); },
      async get(target, key) { const data = objects.get(target + '/' + key); if (!data) throw new Error('S3_NOT_FOUND'); return data; },
    },
    recoveryKeyBytes: async () => RECOVERY,
    nowMs: () => now++,
  };
  return { files, objects, behavior, cloudStore, ports };
}

async function seedEntry(fx, content, path = 'att/a.bin') {
  const bytes = typeof content === 'string' ? new TextEncoder().encode(content) : content;
  fx.files.set(path, bytes);
  const hash = sha256hex(bytes);
  await fx.cloudStore.load();
  await enqueueWithKeys(nodePrimitives, fx.ports, fx.cloudStore,
    [{ hash, relativePath: path, byteSize: bytes.byteLength }], 'cfg1', 'custom');
  return { hash, path, bytes };
}

test('happy path: upload verifies round-trip then recycles the local original', async () => {
  const fx = fixture();
  const { hash, path, bytes } = await seedEntry(fx, 'receipt image bytes');
  const record = findRecord(fx.cloudStore.current(), hash);
  const state = await uploadOne(nodePrimitives, fx.ports, fx.cloudStore, record, path);
  assert.equal(state, 'uploaded');
  const after = findRecord(fx.cloudStore.current(), hash);
  assert.equal(after.state, 'uploaded');
  assert.equal(after.localRecycled, true);
  assert.equal(fx.files.has(path), false, 'original recycled after verification');
  const objectKey = [...fx.objects.keys()][0].split('/')[1];
  assert.match(objectKey, /^[0-9a-f]{64}$/);
  assert.notEqual(objectKey, hash, 'object key must not leak the plaintext hash');
  const ciphertext = [...fx.objects.values()][0];
  assert.notDeepEqual(ciphertext.slice(0, bytes.byteLength), bytes, 'stored object must be ciphertext');
  const plain = await downloadOne(nodePrimitives, fx.ports, after);
  assert.deepEqual([...plain], [...bytes]);
});

test('object keys are deterministic from recovery key and content hash', async () => {
  const bytes = new Uint8Array(32).fill(0xab);
  const a = await deriveObjectKey(nodePrimitives, RECOVERY, bytes);
  const b = await deriveObjectKey(nodePrimitives, RECOVERY, bytes);
  const c = await deriveObjectKey(nodePrimitives, new Uint8Array(32).fill(9), bytes);
  assert.equal(a, b);
  assert.notEqual(a, c, 'different recovery key must produce different object keys');
});

test('upload failure keeps the original file and records the failure', async () => {
  const fx = fixture();
  const { hash, path } = await seedEntry(fx, 'photo bytes');
  fx.behavior.failPut = true;
  const record = findRecord(fx.cloudStore.current(), hash);
  const state = await uploadOne(nodePrimitives, fx.ports, fx.cloudStore, record, path);
  assert.equal(state, 'failed');
  assert.equal(fx.files.has(path), true, 'original must survive failed uploads');
  assert.equal(findRecord(fx.cloudStore.current(), hash).state, 'failed');
});

test('corrupted local plaintext never reaches the cloud', async () => {
  const fx = fixture();
  const { hash, path } = await seedEntry(fx, 'original bytes');
  fx.files.set(path, new TextEncoder().encode('tampered bytes but same length!'));
  const record = findRecord(fx.cloudStore.current(), hash);
  await uploadOne(nodePrimitives, fx.ports, fx.cloudStore, record, path);
  assert.equal(findRecord(fx.cloudStore.current(), hash).state, 'failed');
  assert.equal(fx.objects.size, 0);
  assert.equal(fx.files.has(path), true);
});

test('verify failure after upload keeps original and marks failure', async () => {
  const fx = fixture();
  const { hash, path } = await seedEntry(fx, 'image payload');
  const realGet = fx.objects.get;
  fx.objects.get = async (t, k) => { const d = await realGet(t, k); d[0] ^= 0xff; return d; };
  const record = findRecord(fx.cloudStore.current(), hash);
  const state = await uploadOne(nodePrimitives, fx.ports, fx.cloudStore, record, path);
  assert.equal(state, 'failed');
  assert.equal(fx.files.has(path), true, 'original preserved when round-trip verification fails');
});

test('queue drain processes serially and drops unreferenced entries without blocking', async () => {
  const fx = fixture();
  await seedEntry(fx, 'one', 'att/1');
  await seedEntry(fx, 'two', 'att/2');
  await enqueueWithKeys(nodePrimitives, fx.ports, fx.cloudStore,
    [{ hash: 'ff'.repeat(32), relativePath: 'att/gone', byteSize: 10 }], 'cfg1', 'custom');
  const result = await drainQueue(nodePrimitives, fx.ports, fx.cloudStore, (hash) => {
    for (const p of ['att/1', 'att/2']) { if (fx.files.get(p) && sha256hex(fx.files.get(p)) === hash) return p; }
    return undefined;
  });
  assert.equal(result.uploaded, 2);
  assert.equal(result.failed, 1);
  assert.equal(findRecord(fx.cloudStore.current(), 'ff'.repeat(32)).lastError, 'CLOUD_UNREFERENCED');
});

test('restart recovery: interrupted upload resumes as pending', async () => {
  const fx = fixture();
  const { hash, path } = await seedEntry(fx, 'data');
  await fx.cloudStore.update((doc) => store.markUploading(doc, hash, 1));
  const result = await drainQueue(nodePrimitives, fx.ports, fx.cloudStore, () => path);
  assert.equal(result.uploaded, 1);
  assert.equal(findRecord(fx.cloudStore.current(), hash).state, 'uploaded');
});

test('scan dedupe collapses repeated content across transactions', () => {
  const entries = scanDedupe([
    { hash: 'aa'.repeat(32), relativePath: 'a', byteSize: 1 },
    { hash: 'aa'.repeat(32), relativePath: 'a', byteSize: 1 },
    { hash: 'bb'.repeat(32), relativePath: 'b', byteSize: 2 },
  ]);
  assert.equal(entries.length, 2);
});

test('download rejects tampered ciphertext via gcm and hash pinning', async () => {
  const fx = fixture();
  const { hash, path } = await seedEntry(fx, 'sensitive receipt');
  const record = findRecord(fx.cloudStore.current(), hash);
  await uploadOne(nodePrimitives, fx.ports, fx.cloudStore, record, path);
  const uploaded = findRecord(fx.cloudStore.current(), hash);
  for (const key of fx.objects.keys()) { fx.objects.get(key)[5] ^= 1; }
  await assert.rejects(downloadOne(nodePrimitives, fx.ports, uploaded), /CLOUD_TAMPERED|invalid/);
});

test('enqueue dedupes already-uploaded and repeated entries', async () => {
  const fx = fixture();
  const { hash, path, bytes } = await seedEntry(fx, 'dup content');
  const before = fx.cloudStore.current().records.length;
  const count = await enqueueWithKeys(nodePrimitives, fx.ports, fx.cloudStore,
    [{ hash, relativePath: path, byteSize: bytes.byteLength }], 'cfg1', 'custom');
  assert.equal(count, 0);
  assert.equal(fx.cloudStore.current().records.length, before);
});
