/**
 * Host verification for the attachment cloud crypto layer: HKDF against RFC 5869 vectors,
 * AES-256-GCM round-trips through node:crypto primitives, tamper rejection, deterministic
 * object keys and recovery key formatting. Device binding uses cryptoFramework with the
 * same contract.
 *
 *   node tools/verify-attachcloud-crypto.mjs
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash, createHmac, createCipheriv, createDecipheriv, randomBytes as nodeRandom } from 'node:crypto';
import { createLoader, ETS_BASE } from './host-loader.mjs';

const load = createLoader();
const { hkdfSha256, deriveAttachmentKey, deriveObjectKey, encryptAttachment, decryptAttachment,
  formatRecoveryKey, parseRecoveryKey, RECOVERY_KEY_BYTES } = load(ETS_BASE + '/data/attachcloud/AttachmentCrypto.ets');
const { unhex, hex, utf8 } = load(ETS_BASE + '/data/attachcloud/CryptoPrimitives.ets');

test('device SHA-256 digests an empty request without passing empty data to native update', async () => {
  const loadDevice = createLoader({
    '@kit.CryptoArchitectureKit': { cryptoFramework: {
      createMd(algorithm) {
        assert.equal(algorithm, 'SHA256');
        const hash = createHash('sha256');
        return {
          async update({ data }) {
            assert.ok(data.byteLength > 0, 'empty input must skip native digest update');
            hash.update(data);
          },
          async digest() { return { data: new Uint8Array(hash.digest()) }; },
        };
      },
    } },
  });
  const { DeviceCryptoPrimitives } = loadDevice(ETS_BASE + '/data/attachcloud/DeviceCryptoPrimitives.ets');
  const device = new DeviceCryptoPrimitives();
  assert.equal(hex(await device.sha256(new Uint8Array(0))),
    'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
  assert.equal(hex(await device.sha256(utf8('abc'))),
    'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
});

/** node:crypto binding of the production primitives contract. */
const nodePrimitives = {
  async sha256(data) { return new Uint8Array(createHash('sha256').update(data).digest()); },
  async hmacSha256(key, data) { return new Uint8Array(createHmac('sha256', key).update(data).digest()); },
  async aesGcmEncrypt(key, nonce, plaintext, aad) {
    const cipher = createCipheriv('aes-256-gcm', key, nonce);
    cipher.setAAD(aad);
    const body = Buffer.concat([cipher.update(plaintext), cipher.final()]);
    return new Uint8Array(Buffer.concat([body, cipher.getAuthTag()]));
  },
  async aesGcmDecrypt(key, nonce, ciphertextAndTag, aad) {
    const tag = ciphertextAndTag.subarray(ciphertextAndTag.length - 16);
    const body = ciphertextAndTag.subarray(0, ciphertextAndTag.length - 16);
    const decipher = createDecipheriv('aes-256-gcm', key, nonce);
    decipher.setAAD(aad);
    decipher.setAuthTag(tag);
    return new Uint8Array(Buffer.concat([decipher.update(body), decipher.final()]));
  },
  async randomBytes(length) { return new Uint8Array(nodeRandom(length)); },
};

test('HKDF-SHA256 matches RFC 5869 test case 1', async () => {
  const okm = await hkdfSha256(nodePrimitives, unhex('0b'.repeat(22)), unhex('000102030405060708090a0b0c'),
    unhex('f0f1f2f3f4f5f6f7f8f9'), 42);
  assert.equal(hex(okm), '3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865');
});

test('HKDF-SHA256 matches RFC 5869 test case 2', async () => {
  const ikm = unhex('000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f');
  const salt = unhex('606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9fa0a1a2a3a4a5a6a7a8a9aaabacadaeaf');
  const info = unhex('b0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff');
  const okm = await hkdfSha256(nodePrimitives, ikm, salt, info, 82);
  assert.equal(hex(okm),
    'b11e398dc80327a1c8e7f78c596a49344f012eda2d4efad8a050cc4c19afa97c59045a99cac7827271cb41c65e590e09da3275600c2f09b8367793a9aca3db71cc30c58179ec3e87c14c01d5c1f3434f1d87');
});

test('empty salt uses 32 zero bytes per RFC 5869', async () => {
  // RFC 5869 test case 3 uses zero-length salt and info.
  const okm = await hkdfSha256(nodePrimitives, unhex('0b'.repeat(22)), new Uint8Array(0), new Uint8Array(0), 42);
  assert.equal(hex(okm), '8da4e775a563c18f715f802a063c5a31b8a11f5c5ee1879ec3454e5f3c738d2d9d201395faa4b61a96c8');
});

test('encrypt/decrypt round-trip restores plaintext', async () => {
  const recoveryKey = await nodePrimitives.randomBytes(RECOVERY_KEY_BYTES);
  const content = unhex('ab'.repeat(32));
  const plaintext = utf8('receipt-image-bytes-🔍');
  const container = await encryptAttachment(nodePrimitives, recoveryKey, content, plaintext);
  assert.equal(container[0], 1, 'format version byte');
  const restored = await decryptAttachment(nodePrimitives, recoveryKey, content, container);
  assert.equal(hex(restored), hex(plaintext));
});

test('wrong content hash or tampered ciphertext is rejected', async () => {
  const recoveryKey = await nodePrimitives.randomBytes(RECOVERY_KEY_BYTES);
  const content = unhex('cd'.repeat(32));
  const container = await encryptAttachment(nodePrimitives, recoveryKey, content, utf8('payload'));
  await assert.rejects(decryptAttachment(nodePrimitives, recoveryKey, unhex('ef'.repeat(32)), container));
  const tampered = new Uint8Array(container);
  tampered[tampered.length - 1] ^= 0xff;
  await assert.rejects(decryptAttachment(nodePrimitives, recoveryKey, content, tampered));
  const wrongKey = await nodePrimitives.randomBytes(RECOVERY_KEY_BYTES);
  await assert.rejects(decryptAttachment(nodePrimitives, wrongKey, content, container));
  const badVersion = new Uint8Array(container);
  badVersion[0] = 9;
  await assert.rejects(decryptAttachment(nodePrimitives, recoveryKey, content, badVersion), /ATTACHMENT_FORMAT/);
});

test('object keys are deterministic, distinct per attachment and safe hex', async () => {
  const recoveryKey = await nodePrimitives.randomBytes(RECOVERY_KEY_BYTES);
  const one = await deriveObjectKey(nodePrimitives, recoveryKey, unhex('aa'.repeat(32)));
  const again = await deriveObjectKey(nodePrimitives, recoveryKey, unhex('aa'.repeat(32)));
  const other = await deriveObjectKey(nodePrimitives, recoveryKey, unhex('bb'.repeat(32)));
  assert.equal(one, again);
  assert.notEqual(one, other);
  assert.match(one, /^[0-9a-f]{64}$/);
  const foreignKey = await nodePrimitives.randomBytes(RECOVERY_KEY_BYTES);
  assert.notEqual(await deriveObjectKey(nodePrimitives, foreignKey, unhex('aa'.repeat(32))), one,
    'another recovery key must not reproduce object locations');
});

test('per-attachment encryption keys differ across attachments', async () => {
  const recoveryKey = await nodePrimitives.randomBytes(RECOVERY_KEY_BYTES);
  const a = await deriveAttachmentKey(nodePrimitives, recoveryKey, unhex('aa'.repeat(32)));
  const b = await deriveAttachmentKey(nodePrimitives, recoveryKey, unhex('bb'.repeat(32)));
  assert.notEqual(hex(a), hex(b));
  assert.equal(a.length, 32);
});

test('recovery key formatting round-trips and rejects malformed input', async () => {
  const key = unhex('0123456789abcdef'.repeat(4));
  const text = formatRecoveryKey(key);
  assert.match(text, /^([0-9a-f]{8}-){7}[0-9a-f]{8}$/);
  assert.equal(hex(parseRecoveryKey(text)), hex(key));
  assert.equal(hex(parseRecoveryKey(text.toUpperCase().replaceAll('-', ' '))), hex(key));
  assert.throws(() => parseRecoveryKey('abcd'), /RECOVERY_KEY_LENGTH|HEX/);
});
