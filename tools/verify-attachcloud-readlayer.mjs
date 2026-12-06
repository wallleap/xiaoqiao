/**
 * Host verification for the unified attachment read layer: local-first resolution, verified
 * cloud fallback, cache sharing, tamper and corruption hard-failures.
 *
 *   node tools/verify-attachcloud-readlayer.mjs
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash, createHmac, randomBytes, createCipheriv, createDecipheriv } from 'node:crypto';
import { createLoader, ETS_BASE } from './host-loader.mjs';

const load = createLoader();
const { resolveAttachment, materializeForPreview } = load(ETS_BASE + '/data/attachcloud/AttachmentReadLayer.ets');
const { encryptAttachment, deriveObjectKey } = load(ETS_BASE + '/data/attachcloud/AttachmentCrypto.ets');
const { AttachmentCloudStore, enqueue, markUploading, markUploaded, markRecycled } = load(ETS_BASE + '/data/attachcloud/AttachmentCloudStore.ets');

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

const RECOVERY = new Uint8Array(32).fill(3);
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
      recoveryKeyBytes: async () => RECOVERY,
    },
  };
}

async function seedCloud(fx, content) {
  const plain = new TextEncoder().encode(content);
  const hash = sha256hex(plain);
  const hashBytes = new Uint8Array(Buffer.from(hash, 'hex'));
  const ciphertext = await encryptAttachment(nodePrimitives, RECOVERY, hashBytes, plain);
  const objectKey = await deriveObjectKey(nodePrimitives, RECOVERY, hashBytes);
  fx.objects.set('cfg1/' + objectKey, ciphertext);
  await fx.store.load();
  await fx.store.update((doc) => enqueue(doc, hash, plain.byteLength, 'cfg1', 'custom', objectKey, 1));
  await fx.store.update((doc) => markUploading(doc, hash, 2));
  await fx.store.update((doc) => markUploaded(doc, hash, ciphertext.byteLength, sha256hex(ciphertext), 3));
  await fx.store.update((doc) => markRecycled(doc, hash, 4));
  return { hash, plain, ciphertext };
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

test('tampered ciphertext rejected through hash pinning and gcm', async () => {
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
