import { CryptoPrimitives, hex, unhex } from './CryptoPrimitives';
import { encryptAttachment, decryptAttachment, deriveObjectKey } from './AttachmentCrypto';
import { AttachmentCloudStore, AttachmentCloudRecord, pendingRecords, recoverAfterRestart,
  markUploading, markUploaded, markRecycled, markFailed, enqueue, findRecord, UploadState, StorageTargetKind } from './AttachmentCloudStore';

/**
 * Upload pipeline orchestration, pure logic over injected ports so the entire
 * upload-verify-recycle sequence is host-verifiable. The rules that protect user data:
 * the local original is recycled ONLY after the uploaded ciphertext round-trips back
 * through decryption and matches the original bytes exactly.
 */

export interface AttachmentFilePort {
  /** Reads the plaintext original; rejects with 'CLOUD_FILE_MISSING' when absent. */
  readPlaintext(relativePath: string): Promise<Uint8Array>;
  deletePlaintext(relativePath: string): Promise<void>;
}

export interface CloudObjectPort {
  /** Resolved for the record's target; ciphertext only, never plaintext. */
  put(target: string, objectKey: string, ciphertext: Uint8Array): Promise<void>;
  get(target: string, objectKey: string): Promise<Uint8Array>;
}

export interface ScanEntry { hash: string; relativePath: string; byteSize: number; }

export interface PipelinePorts {
  files: AttachmentFilePort;
  objects: CloudObjectPort;
  recoveryKeyBytes(): Promise<Uint8Array>;
  nowMs(): number;
}

export function scanDedupe(entries: ScanEntry[]): ScanEntry[] {
  const seen = new Set<string>();
  const out: ScanEntry[] = [];
  for (const entry of entries) {
    if (!seen.has(entry.hash)) { seen.add(entry.hash); out.push(entry); }
  }
  return out;
}

async function sha256Hex(primitives: CryptoPrimitives, data: Uint8Array): Promise<string> {
  return hex(await primitives.sha256(data));
}

/** One attachment through encrypt → upload → round-trip verify → recycle. Never throws past the store update. */
export async function uploadOne(primitives: CryptoPrimitives, ports: PipelinePorts, store: AttachmentCloudStore,
  record: AttachmentCloudRecord, relativePath: string): Promise<UploadState> {
  const now = ports.nowMs();
  await store.update((doc) => markUploading(doc, record.hash, now));
  try {
    const plaintext = await ports.files.readPlaintext(relativePath);
    if (plaintext.byteLength !== record.plainBytes) { throw new Error('CLOUD_SIZE_MISMATCH'); }
    if (await sha256Hex(primitives, plaintext) !== record.hash) { throw new Error('CLOUD_CORRUPT'); }
    const recoveryKey = await ports.recoveryKeyBytes();
    const ciphertext = await encryptAttachment(primitives, recoveryKey, unhex(record.hash), plaintext);
    const cipherSha256 = await sha256Hex(primitives, ciphertext);
    await ports.objects.put(record.target, record.objectKey, ciphertext);
    // Round-trip verification: only bytes that decrypt back to the exact original earn the upload.
    const fetched = await ports.objects.get(record.target, record.objectKey);
    if (fetched.byteLength !== ciphertext.byteLength || await sha256Hex(primitives, fetched) !== cipherSha256) {
      throw new Error('CLOUD_VERIFY');
    }
    const roundTrip = await decryptAttachment(primitives, recoveryKey, unhex(record.hash), fetched);
    if (roundTrip.byteLength !== plaintext.byteLength || await sha256Hex(primitives, roundTrip) !== record.hash) {
      throw new Error('CLOUD_VERIFY');
    }
    await store.update((doc) => markUploaded(doc, record.hash, ciphertext.byteLength, cipherSha256, ports.nowMs()));
  } catch (error) {
    await store.update((doc) => markFailed(doc, record.hash, (error as Error).message, ports.nowMs()));
    return 'failed';
  }
  try {
    await ports.files.deletePlaintext(relativePath);
    await store.update((doc) => markRecycled(doc, record.hash, ports.nowMs()));
  } catch (error) {
    // Upload already verified; a failed delete only means the copy lingers, never data loss.
    return 'uploaded';
  }
  return 'uploaded';
}

/** Serial queue drain; restarted apps resume through the uploading→pending recovery first. */
export interface DrainResult { uploaded: number; failed: number; }

export async function drainQueue(primitives: CryptoPrimitives, ports: PipelinePorts, store: AttachmentCloudStore,
  pathOf: (hash: string) => string | undefined): Promise<DrainResult> {
  await store.update((doc) => recoverAfterRestart(doc, ports.nowMs()));
  let uploaded = 0, failed = 0;
  for (;;) {
    const next = pendingRecords(store.current())[0];
    if (next === undefined) { break; }
    const path = pathOf(next.hash);
    if (path === undefined) {
      // The ledger no longer references this attachment (deleted or restored away): drop the queue entry.
      await store.update((doc) => markFailed(doc, next.hash, 'CLOUD_UNREFERENCED', ports.nowMs()));
      failed++;
      continue;
    }
    const result = await uploadOne(primitives, ports, store, next, path);
    if (result === 'uploaded') { uploaded++; } else { failed++; }
  }
  return { uploaded: uploaded, failed: failed };
}

export async function enqueueWithKeys(primitives: CryptoPrimitives, ports: PipelinePorts, store: AttachmentCloudStore,
  entries: ScanEntry[], target: string, targetKind: StorageTargetKind): Promise<number> {
  const recoveryKey = await ports.recoveryKeyBytes();
  let count = 0;
  for (const entry of scanDedupe(entries)) {
    if (!/^[0-9a-f]{64}$/.test(entry.hash) || !Number.isSafeInteger(entry.byteSize) || entry.byteSize <= 0) { continue; }
    const existing = findRecord(store.current(), entry.hash);
    if (existing !== undefined && existing.state === 'uploaded') { continue; }
    if (existing !== undefined) { continue; }
    const objectKey = await deriveObjectKey(primitives, recoveryKey, unhex(entry.hash));
    await store.update((doc) => enqueue(doc, entry.hash, entry.byteSize, target, targetKind, objectKey, ports.nowMs()));
    count++;
  }
  return count;
}

/** Download + decrypt + verify for reading a cloud attachment back. Hash mismatch is hard failure. */
export async function downloadOne(primitives: CryptoPrimitives, ports: PipelinePorts,
  record: AttachmentCloudRecord): Promise<Uint8Array> {
  const recoveryKey = await ports.recoveryKeyBytes();
  const ciphertext = await ports.objects.get(record.target, record.objectKey);
  if (record.cipherSha256.length === 64 && await sha256Hex(primitives, ciphertext) !== record.cipherSha256) {
    throw new Error('CLOUD_TAMPERED');
  }
  const plaintext = await decryptAttachment(primitives, recoveryKey, unhex(record.hash), ciphertext);
  if (await sha256Hex(primitives, plaintext) !== record.hash) { throw new Error('CLOUD_TAMPERED'); }
  return plaintext;
}
