import { CryptoPrimitives, concatBytes, utf8, hex, unhex } from './CryptoPrimitives';

/**
 * Attachment encryption envelope, format version 1.
 *
 * Container layout: [version:1][nonce:12][ciphertext || gcm-tag:16]
 * AAD binds the version byte and the plaintext content hash, so ciphertext cannot be
 * transplanted onto a different attachment without failing decryption.
 *
 * Keys are derived from the user's offline recovery key with HKDF-SHA256 built on the
 * injected HMAC primitive, so derivation is byte-identical on device and in host suites.
 * Object keys are deterministic HMAC outputs: losing the local state store never orphans
 * remote objects, because the key alone rebuilds every location.
 */

export const ATTACHMENT_FORMAT_VERSION: number = 1;
export const RECOVERY_KEY_BYTES: number = 32;
const NONCE_BYTES: number = 12;
const TAG_BYTES: number = 16;

function infoBytes(label: string, contentSha256: Uint8Array): Uint8Array {
  return concatBytes([utf8(label), contentSha256]);
}

/** RFC 5869 HKDF-SHA256, extract+expand, implemented over the injected HMAC primitive. */
export async function hkdfSha256(primitives: CryptoPrimitives, ikm: Uint8Array, salt: Uint8Array, info: Uint8Array, length: number): Promise<Uint8Array> {
  if (length < 1 || length > 255 * 32) { throw new Error('HKDF_LENGTH'); }
  const effectiveSalt = salt.length === 0 ? new Uint8Array(32) : salt;
  const prk = await primitives.hmacSha256(effectiveSalt, ikm);
  const out = new Uint8Array(length);
  let previous = new Uint8Array(0);
  let offset = 0;
  for (let counter = 1; offset < length; counter++) {
    previous = await primitives.hmacSha256(prk, concatBytes([previous, info, new Uint8Array([counter])]));
    const take = Math.min(32, length - offset);
    out.set(previous.subarray(0, take), offset);
    offset += take;
  }
  return out;
}

export async function deriveAttachmentKey(primitives: CryptoPrimitives, recoveryKey: Uint8Array, contentSha256: Uint8Array): Promise<Uint8Array> {
  return hkdfSha256(primitives, recoveryKey, new Uint8Array(0), infoBytes('xqac/key/v1/', contentSha256), 32);
}

/** Deterministic object key: hex HMAC, safe in every S3-compatible bucket without escaping. */
export async function deriveObjectKey(primitives: CryptoPrimitives, recoveryKey: Uint8Array, contentSha256: Uint8Array): Promise<string> {
  const mac = await primitives.hmacSha256(recoveryKey, infoBytes('xqac/objkey/v1/', contentSha256));
  return hex(mac);
}

export function validateRecoveryKey(key: Uint8Array): void {
  if (key.length !== RECOVERY_KEY_BYTES) { throw new Error('RECOVERY_KEY_LENGTH'); }
}

export function validateContentSha256(contentSha256: Uint8Array): void {
  if (contentSha256.length !== 32) { throw new Error('CONTENT_HASH_LENGTH'); }
}

export function aad(contentSha256: Uint8Array): Uint8Array {
  return concatBytes([new Uint8Array([ATTACHMENT_FORMAT_VERSION]), utf8('xqac/aad/v1/'), contentSha256]);
}

export async function encryptAttachment(primitives: CryptoPrimitives, recoveryKey: Uint8Array, contentSha256: Uint8Array, plaintext: Uint8Array): Promise<Uint8Array> {
  validateRecoveryKey(recoveryKey);
  validateContentSha256(contentSha256);
  const key = await deriveAttachmentKey(primitives, recoveryKey, contentSha256);
  const nonce = await primitives.randomBytes(NONCE_BYTES);
  const ciphertext = await primitives.aesGcmEncrypt(key, nonce, plaintext, aad(contentSha256));
  return concatBytes([new Uint8Array([ATTACHMENT_FORMAT_VERSION]), nonce, ciphertext]);
}

export async function decryptAttachment(primitives: CryptoPrimitives, recoveryKey: Uint8Array, contentSha256: Uint8Array, container: Uint8Array): Promise<Uint8Array> {
  validateRecoveryKey(recoveryKey);
  validateContentSha256(contentSha256);
  if (container.length < 1 + NONCE_BYTES + TAG_BYTES || container[0] !== ATTACHMENT_FORMAT_VERSION) { throw new Error('ATTACHMENT_FORMAT'); }
  const key = await deriveAttachmentKey(primitives, recoveryKey, contentSha256);
  const nonce = container.subarray(1, 1 + NONCE_BYTES);
  const ciphertext = container.subarray(1 + NONCE_BYTES);
  return primitives.aesGcmDecrypt(key, nonce, ciphertext, aad(contentSha256));
}

/** Recovery key display form: 64 lowercase hex characters grouped in eights for offline transcription. */
export function formatRecoveryKey(key: Uint8Array): string {
  validateRecoveryKey(key);
  const raw = hex(key);
  const groups: string[] = [];
  for (let i = 0; i < raw.length; i += 8) { groups.push(raw.substring(i, i + 8)); }
  return groups.join('-');
}

export function parseRecoveryKey(text: string): Uint8Array {
  const compact = text.toLowerCase().replace(/[^0-9a-f]/g, '');
  const key = unhex(compact);
  validateRecoveryKey(key);
  return key;
}
